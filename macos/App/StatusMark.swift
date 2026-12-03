import Foundation

enum MarkState: Equatable, CaseIterable {
    case off, checking, on, problem
}

/// One menu bar image. Every frame is a template (black + alpha), so macOS tints it for the bar.
enum MarkFrame: Hashable {
    case off
    case on
    case fail
    case connecting(Int)
    case connectingStill

    var assetName: String {
        switch self {
        case .off: return "nimbus-menubar-off"
        case .on: return "nimbus-menubar-on"
        case .fail: return "nimbus-menubar-fail"
        case .connectingStill: return "nimbus-menubar-connecting-static"
        case .connecting(let index): return String(format: "nimbus-menubar-connecting-%02d", index)
        }
    }

    static var all: [MarkFrame] {
        [.off, .on, .fail, .connectingStill] + (0..<ConnectingMotion.frameCount).map(MarkFrame.connecting)
    }
}

/// «Челнок» while checking: an alpha wave across the dot columns and back, 12 frames × 100 ms.
enum ConnectingMotion {
    static let frameCount = 12
    static let interval: TimeInterval = 0.1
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
            } else {
                checkingStarted = nil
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
        pauses = next
        if next.still { finishAt = nil }
    }

    func frame(at now: TimeInterval) -> MarkFrame {
        if let finishAt, now < finishAt - 0.000_1, let started = checkingStarted, !pauses.still {
            return .connecting(ConnectingMotion.index(at: now - started))
        }
        switch state {
        case .off: return .off
        case .on: return .on
        case .problem: return .fail
        case .checking:
            let elapsed = checkingStarted.map { now - $0 } ?? 0
            guard !pauses.still, elapsed < ConnectingMotion.limit else { return .connectingStill }
            return .connecting(ConnectingMotion.index(at: elapsed))
        }
    }

    /// Seconds to the next frame change, or nil when the icon stands still (no timer at all).
    func nextTick(at now: TimeInterval) -> TimeInterval? {
        guard case .connecting = frame(at: now), let started = checkingStarted else { return nil }
        let elapsed = max(0, now - started)
        var wait = ConnectingMotion.interval - elapsed.truncatingRemainder(dividingBy: ConnectingMotion.interval)
        if let finishAt, finishAt - 0.000_1 > now { wait = min(wait, finishAt - now) }
        if state == .checking { wait = min(wait, max(0, ConnectingMotion.limit - elapsed)) }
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
    /// Start of the red «Челнок» segment along the diagonal (0…1) and its length. The still frame sits at 0.44.
    static let segmentStill = 0.44
    static let segmentLength = 0.23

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

    /// Where the travelling segment starts at `phase` (0…1 of a loop): out along the diagonal and back, eased.
    static func segmentStart(phase: Double) -> Double {
        (1 - segmentLength) * (1 - cos(2 * Double.pi * phase)) / 2
    }

    static func kind(column: Int, row: Int, state: MarkState, segment: Double = segmentStill) -> DotKind {
        let x = Double(6 + 2 * column + 1), y = Double(4 + 2 * row + 1)
        if inside(x, y, leftStem) || inside(x, y, rightStem) {
            return state == .off ? .ring : .ink
        }
        guard inside(x, y, diagonal) else { return .background }
        switch state {
        case .on: return .ink
        case .off: return (y > 10 && y < 14) || (y > 22 && y < 26) ? .background : .ring
        case .problem: return y > 13 && y < 23 ? .gap : .ink
        case .checking:
            let from = 6 + 24 * segment, to = 6 + 24 * (segment + segmentLength)
            return x >= from && x <= to ? .accent : .background
        }
    }

    static func cells(for state: MarkState, segment: Double = segmentStill) -> [DotKind] {
        (0..<rows).flatMap { row in (0..<columns).map { kind(column: $0, row: row, state: state, segment: segment) } }
    }

    /// The panel mark plays the red segment once when the panel opens, then stays still (no running animation
    /// in the panel). Off doesn't play. Checking ends at the still frame; on and problem let it run off the end.
    static let sweepDuration: TimeInterval = 0.9

    static func playsSweep(_ state: MarkState) -> Bool { state != .off }

    /// Segment start `t` seconds into the opening sweep, or nil once it has finished.
    static func sweepStart(at t: TimeInterval, state: MarkState) -> Double? {
        guard playsSweep(state), t >= 0, t < sweepDuration else { return nil }
        let p = t / sweepDuration
        let eased = state == .checking ? 1 - (1 - p) * (1 - p) : (1 - cos(Double.pi * p)) / 2
        let end = state == .checking ? segmentStill : 1.0
        return -segmentLength + (end + segmentLength) * eased
    }

    static func sweepCells(for state: MarkState, start: Double) -> [DotKind] {
        if state == .checking { return cells(for: state, segment: start) }
        let from = 6 + 24 * start, to = 6 + 24 * (start + segmentLength)
        return (0..<rows).flatMap { row in
            (0..<columns).map { column -> DotKind in
                let base = kind(column: column, row: row, state: state)
                let x = Double(6 + 2 * column + 1), y = Double(4 + 2 * row + 1)
                let onDiagonal = inside(x, y, diagonal) && !inside(x, y, leftStem) && !inside(x, y, rightStem)
                return onDiagonal && x >= from && x <= to ? .accent : base
            }
        }
    }
}
