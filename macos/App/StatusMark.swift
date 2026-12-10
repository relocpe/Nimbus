import Foundation

enum MarkState: Equatable, CaseIterable {
    case off, checking, on, problem
}

/// One menu bar image of the pixel N (tools/mark_icons.py). Colour images, one set per menu bar appearance.
enum MarkFrame: Hashable {
    case off
    case on
    case fail
    case connecting(Int)
    case connectingStill
    case transition(MarkTransition, Int)

    var assetName: String {
        switch self {
        case .off: return "nimbus-menubar-off"
        case .on: return "nimbus-menubar-on"
        case .fail: return "nimbus-menubar-fail"
        case .connectingStill: return "nimbus-menubar-connecting-static"
        case .connecting(let i): return String(format: "nimbus-menubar-connecting-%02d", i)
        case .transition(let kind, let i): return "nimbus-menubar-" + kind.rawValue + String(format: "-%02d", i)
        }
    }

    /// The dark menu bar variant.
    var darkAssetName: String { assetName.replacingOccurrences(of: "nimbus-menubar-", with: "nimbus-menubar-dark-") }

    static var all: [MarkFrame] {
        var frames: [MarkFrame] = [.off, .on, .fail, .connectingStill]
        frames += (0..<ConnectingMotion.frameCount).map(MarkFrame.connecting)
        for kind in MarkTransition.allCases {
            frames += (0..<kind.frames).map { MarkFrame.transition(kind, $0) }
        }
        return frames
    }
}

/// Launch: the steps of the diagonal light up top to bottom and go out in the same order.
/// 20 frames at 12 fps, 1.67 s a cycle; 12 cycles make the 20 s limit.
enum ConnectingMotion {
    static let frameCount = 20
    static let interval: TimeInterval = 1.0 / 12
    static let limit: TimeInterval = 20

    static var cycle: TimeInterval { interval * Double(frameCount) }

    static func index(at elapsed: TimeInterval) -> Int {
        Int((max(0, elapsed) / interval + 0.000_1).rounded(.down)) % frameCount
    }
}

/// One-shot moves between states, whole frames at 12 fps.
enum MarkTransition: String, CaseIterable, Hashable {
    /// off → on: one stroke along the N, left stem up, diagonal down, right stem up.
    case switchOn = "switch-on"
    /// on → off: erased in the same direction.
    case switchOff = "switch-off"
    /// off → launch: stems turn red, the steps show top to bottom.
    case enter
    /// launch → on: the gaps fill top to bottom.
    case connect
    /// → fail: the gap opens from the middle.
    case fault

    var frames: Int {
        switch self {
        case .switchOn: return 7
        case .switchOff: return 4
        case .enter: return 5
        case .connect: return 6
        case .fault: return 4
        }
    }

    static let interval: TimeInterval = 1.0 / 12

    var duration: TimeInterval { Double(frames) * Self.interval }

    static func between(_ from: MarkState, _ to: MarkState) -> MarkTransition? {
        switch (from, to) {
        case (.off, .on): return .switchOn
        case (.on, .off): return .switchOff
        case (.off, .checking): return .enter
        case (.checking, .on): return .connect
        case (.checking, .problem), (.on, .problem): return .fault
        default: return nil
        }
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

/// Which frame the menu bar shows. Pure: the caller passes the clock and runs a timer only while
/// `nextTick` returns a value, so a still icon costs nothing.
struct MarkPlayer {
    private(set) var state: MarkState = .off
    private(set) var pauses = MarkPauses()
    private var checkingStarted: TimeInterval?
    private var transition: (kind: MarkTransition, started: TimeInterval)?

    mutating func set(_ next: MarkState, now: TimeInterval) {
        guard next != state else { return }
        let previous = state
        state = next
        transition = nil
        if !pauses.still, let kind = MarkTransition.between(previous, next) {
            transition = (kind, now)
        }
        switch next {
        case .checking:
            // after the entry move the loop starts where it ends
            checkingStarted = now + (transition?.kind.duration ?? 0)
        case .off, .on, .problem:
            checkingStarted = nil
        }
    }

    mutating func restartChecking(now: TimeInterval) {
        guard state == .checking else { return }
        transition = nil
        checkingStarted = now
    }

    mutating func setPauses(_ next: MarkPauses, now: TimeInterval) {
        guard next != pauses else { return }
        pauses = next
        if next.still { transition = nil }
    }

    private func activeTransition(at now: TimeInterval) -> (kind: MarkTransition, index: Int)? {
        guard let transition, !pauses.still else { return nil }
        let t = now - transition.started
        guard t >= 0, t < transition.kind.duration - 0.000_1 else { return nil }
        let index = min(transition.kind.frames - 1, Int((t / MarkTransition.interval + 0.000_1).rounded(.down)))
        return (transition.kind, index)
    }

    func frame(at now: TimeInterval) -> MarkFrame {
        if let active = activeTransition(at: now) {
            return .transition(active.kind, active.index)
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
        if let transition, let active = activeTransition(at: now) {
            let next = transition.started + Double(active.index + 1) * MarkTransition.interval
            return max(0.001, next - now)
        }
        guard case .connecting = frame(at: now), let started = checkingStarted else { return nil }
        let elapsed = max(0, now - started)
        let wait = ConnectingMotion.interval - elapsed.truncatingRemainder(dividingBy: ConnectingMotion.interval)
        return max(0.001, min(wait, max(0, ConnectingMotion.limit - elapsed)))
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
