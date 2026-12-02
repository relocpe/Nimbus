import Foundation

enum MarkState: Equatable, CaseIterable {
    case off, checking, on, problem
}

enum BarTone: String, CaseIterable {
    case light, dark
}

enum MarkFrame: Hashable {
    case off
    case fail
    case connecting(Int)
    case connectingStill
    case on(Int)

    var isTemplate: Bool {
        if case .on = self { return false }
        return true
    }

    func assetName(tone: BarTone) -> String {
        switch self {
        case .off: return "nimbus-menubar-off"
        case .fail: return "nimbus-menubar-fail"
        case .connectingStill: return "nimbus-menubar-connecting-static"
        case .connecting(let index): return String(format: "nimbus-menubar-connecting-%02d", index)
        case .on(let index): return String(format: "nimbus-menubar-on-%@-%02d", tone.rawValue, index)
        }
    }

    static var all: [MarkFrame] {
        [.off, .fail, .connectingStill] + (0..<ConnectingMotion.frameCount).map(MarkFrame.connecting) + (0..<Shimmer.frameCount).map(MarkFrame.on)
    }

    static var allAssetNames: [String] {
        var names: [String] = []
        for frame in all {
            for tone in BarTone.allCases where !names.contains(frame.assetName(tone: tone)) {
                names.append(frame.assetName(tone: tone))
            }
        }
        return names
    }
}

enum ConnectingMotion {
    static let frameCount = 7
    static let interval: TimeInterval = 0.12
    static let limit: TimeInterval = 20
    static let finishWindow: TimeInterval = 0.3

    static var cycle: TimeInterval { interval * Double(frameCount) }

    static func index(at elapsed: TimeInterval) -> Int {
        Int((max(0, elapsed) / interval + 0.000_1).rounded(.down)) % frameCount
    }

    static func finishDelay(elapsed: TimeInterval) -> TimeInterval? {
        guard elapsed >= 0, elapsed < limit else { return nil }
        let cycles = (elapsed / cycle + 0.000_1).rounded(.down) + 1
        let left = cycles * cycle - elapsed
        return left <= finishWindow + 0.000_1 ? left : nil
    }
}

enum Shimmer {
    static let frameCount = 24
    static let cycle: TimeInterval = 3

    static var interval: TimeInterval { cycle / Double(frameCount) }

    static func index(at elapsed: TimeInterval) -> Int {
        Int((max(0, elapsed) / interval + 0.000_1).rounded(.down)) % frameCount
    }
}

struct MarkPauses: Equatable {
    var screenAsleep = false
    var systemAsleep = false
    var sessionInactive = false
    var screenLocked = false
    var lowPower = false
    var reduceMotion = false
    var occluded = false

    var still: Bool {
        screenAsleep || systemAsleep || sessionInactive || screenLocked || lowPower || reduceMotion || occluded
    }
}

struct MarkPlayer {
    private(set) var state: MarkState = .off
    private(set) var pauses = MarkPauses()
    private var checkingStarted: TimeInterval?
    private var onStarted: TimeInterval = 0
    private var finishAt: TimeInterval?

    mutating func set(_ next: MarkState, now: TimeInterval) {
        guard next != state else { return }
        let wasRunning: Bool
        if case .connecting = frame(at: now) { wasRunning = true } else { wasRunning = false }
        let previous = state
        state = next
        finishAt = nil
        switch next {
        case .checking:
            checkingStarted = now
        case .on:
            if previous == .checking, wasRunning, let started = checkingStarted,
               let delay = ConnectingMotion.finishDelay(elapsed: now - started) {
                finishAt = now + delay
                onStarted = now + delay
            } else {
                checkingStarted = nil
                onStarted = now
            }
        case .off, .problem:
            checkingStarted = nil
        }
    }

    mutating func restartChecking(now: TimeInterval) {
        checkingStarted = now
    }

    mutating func setPauses(_ next: MarkPauses, now: TimeInterval) {
        guard next != pauses else { return }
        let resumed = pauses.still && !next.still
        pauses = next
        if next.still { finishAt = nil }
        if resumed, state == .on { onStarted = now }
    }

    func frame(at now: TimeInterval) -> MarkFrame {
        if let finishAt, now < finishAt, let started = checkingStarted, !pauses.still {
            return .connecting(ConnectingMotion.index(at: now - started))
        }
        switch state {
        case .off: return .off
        case .problem: return .fail
        case .checking:
            let elapsed = checkingStarted.map { now - $0 } ?? 0
            guard !pauses.still, elapsed < ConnectingMotion.limit else { return .connectingStill }
            return .connecting(ConnectingMotion.index(at: elapsed))
        case .on:
            guard !pauses.still else { return .on(0) }
            return .on(Shimmer.index(at: now - onStarted))
        }
    }

    func nextTick(at now: TimeInterval) -> TimeInterval? {
        let origin: TimeInterval
        let interval: TimeInterval
        switch frame(at: now) {
        case .connecting:
            guard let started = checkingStarted else { return nil }
            origin = started
            interval = ConnectingMotion.interval
        case .on:
            guard !pauses.still else { return nil }
            origin = onStarted
            interval = Shimmer.interval
        case .off, .fail, .connectingStill:
            return nil
        }
        let elapsed = max(0, now - origin)
        var wait = interval - elapsed.truncatingRemainder(dividingBy: interval)
        if let finishAt, finishAt > now { wait = min(wait, finishAt - now) }
        return max(0.001, wait)
    }
}

struct MarkOverride {
    var state: MarkState?
    var motion: Bool?

    init(environment: [String: String]) {
        switch environment["NIMBUS_SMOKE_MARK"] {
        case "off": state = .off
        case "checking": state = .checking
        case "on": state = .on
        case "problem": state = .problem
        default: state = nil
        }
        switch environment["NIMBUS_SMOKE_MOTION"] {
        case "1": motion = true
        case "0": motion = false
        default: motion = nil
        }
    }
}

enum DotKind: Equatable {
    case background, ink, ring, gap, accent
}

enum DotMark {
    static let columns = 12
    static let rows = 14

    private typealias Polygon = [(Double, Double)]
    private static let leftStem: Polygon = [(6, 4), (10, 4), (10, 32), (6, 32)]
    private static let rightStem: Polygon = [(26, 4), (30, 4), (30, 32), (26, 32)]
    private static let diagonal: Polygon = [(6, 4), (10, 4), (29, 32), (25, 32)]
    private static let segment = (from: 10 + 16 * 0.41, to: 10 + 16 * 0.75)

    private static func inside(_ x: Double, _ y: Double, _ polygon: Polygon) -> Bool {
        var result = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let (xi, yi) = polygon[i], (xj, yj) = polygon[j]
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { result.toggle() }
            j = i
        }
        return result
    }

    static func kind(column: Int, row: Int, state: MarkState) -> DotKind {
        let x = Double(6 + 2 * column + 1), y = Double(4 + 2 * row + 1)
        if inside(x, y, leftStem) || inside(x, y, rightStem) {
            return state == .off ? .ring : .ink
        }
        guard inside(x, y, diagonal) else { return .background }
        switch state {
        case .on: return .ink
        case .off: return (y > 10 && y < 14) || (y > 22 && y < 26) ? .background : .ring
        case .problem: return y > 13 && y < 23 ? .gap : .ink
        case .checking: return x >= segment.from && x <= segment.to ? .accent : .background
        }
    }

    static func cells(for state: MarkState) -> [DotKind] {
        (0..<rows).flatMap { row in (0..<columns).map { kind(column: $0, row: row, state: state) } }
    }
}
