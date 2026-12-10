import Foundation

enum MarkState: Equatable, CaseIterable {
    case off, checking, on, problem
}

/// Still poses of the pixel N.
enum MarkPose: String, CaseIterable, Hashable {
    case off, on, check, fault

    init(_ state: MarkState) {
        switch state {
        case .off: self = .off
        case .on: self = .on
        case .checking: self = .check
        case .problem: self = .fault
        }
    }
}

/// Frame sequences from the motion build (icon-build/n-pixel), 12 fps, the last frame is the target pose.
enum MarkSequence: String, CaseIterable, Hashable {
    /// off → on: one stroke, left stem up, diagonal down, right stem up. 583 ms.
    case switchOn = "switch-on"
    /// on → off: erased in the same order.
    case switchOff = "switch-off"
    /// off → checking: stems turn red, the thin steps show top to bottom.
    case offToChecking = "off-to-checking"
    /// The launch loop: the steps light up top to bottom and go out the same way. 1.67 s.
    case checkingLoop = "checking-loop"
    /// checking → on: the gaps fill top to bottom, starts from the `check` pose.
    case checkingToOn = "checking-to-on"
    /// → fault: stems go grey at once, the gap grows from the middle.
    case toFault = "to-fault"
    case faultToOff = "fault-to-off"
    case faultToChecking = "fault-to-checking"
    /// A click: the mark one pixel lower for two frames.
    case clickOff = "click-off"
    case clickOn = "click-on"
    case clickFault = "click-fault"

    var frames: Int {
        switch self {
        case .switchOn: return 7
        case .switchOff: return 4
        case .offToChecking: return 5
        case .checkingLoop: return 20
        case .checkingToOn: return 6
        case .toFault: return 4
        case .faultToOff: return 3
        case .faultToChecking: return 5
        case .clickOff, .clickOn, .clickFault: return 2
        }
    }

    var duration: TimeInterval { Double(frames) * MarkMotion.interval }
}

/// One menu bar image (tools/mark_icons.py). Colour images, one set per menu bar appearance.
enum MarkFrame: Hashable {
    case pose(MarkPose)
    case sequence(MarkSequence, Int)

    var assetName: String {
        switch self {
        case .pose(let pose): return "nimbus-menubar-" + pose.rawValue
        case .sequence(let seq, let i): return "nimbus-menubar-" + seq.rawValue + String(format: "-%02d", i)
        }
    }

    /// The dark menu bar variant.
    var darkAssetName: String { assetName.replacingOccurrences(of: "nimbus-menubar-", with: "nimbus-menubar-dark-") }

    static var all: [MarkFrame] {
        var frames = MarkPose.allCases.map(MarkFrame.pose)
        for seq in MarkSequence.allCases {
            frames += (0..<seq.frames).map { MarkFrame.sequence(seq, $0) }
        }
        return frames
    }
}

enum MarkMotion {
    static let fps = 12.0
    static let interval: TimeInterval = 1.0 / 12
    /// Checking loops for 20 s (12 cycles), then plays on to frame 9 (every step lit = pose `check`) and stops.
    static let checkLimit: TimeInterval = 20
    static let holdFrame = 9

    enum Step: Equatable {
        /// A pose; in the middle of a plan it stands for one frame.
        case pose(MarkPose)
        case sequence(MarkSequence)
    }

    /// What plays on a state change (motion README §8, NIcon.plan). Reduce Motion: the new pose at once.
    static func plan(from: MarkState, to: MarkState, reduce: Bool) -> [Step] {
        if reduce { return [.pose(MarkPose(to))] }
        switch (from, to) {
        case (.off, .on): return [.sequence(.switchOn), .pose(.on)]
        case (.on, .off): return [.sequence(.switchOff), .pose(.off)]
        case (.off, .checking): return [.sequence(.offToChecking), .sequence(.checkingLoop)]
        case (.checking, .on): return [.pose(.check), .sequence(.checkingToOn), .pose(.on)]
        case (.checking, .off): return [.pose(.on), .sequence(.switchOff), .pose(.off)]
        case (.on, .problem), (.checking, .problem): return [.sequence(.toFault), .pose(.fault)]
        case (.problem, .off): return [.sequence(.faultToOff), .pose(.off)]
        case (.problem, .checking): return [.sequence(.faultToChecking), .sequence(.checkingLoop)]
        case (.on, .checking): return [.pose(.on), .sequence(.offToChecking), .sequence(.checkingLoop)]
        default: return [.pose(MarkPose(to))]
        }
    }

    static func click(_ state: MarkState) -> MarkSequence? {
        switch state {
        case .off: return .clickOff
        case .on: return .clickOn
        case .problem: return .clickFault
        case .checking: return nil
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
    private var steps: [MarkMotion.Step] = [.pose(.off)]
    private var started: TimeInterval = 0
    /// Start of the current check, for the 20 s limit across pauses.
    private var checkingSince: TimeInterval?

    private var still: Bool { pauses.still }

    mutating func set(_ next: MarkState, now: TimeInterval) {
        guard next != state else { return }
        let previous = state
        state = next
        steps = MarkMotion.plan(from: previous, to: next, reduce: still)
        started = now
        checkingSince = next == .checking ? now : nil
    }

    /// A new 20 s limit for the loop. For explicit user actions only.
    mutating func restartChecking(now: TimeInterval) {
        guard state == .checking, !still else { return }
        steps = [.sequence(.checkingLoop)]
        started = now
        checkingSince = now
    }

    /// Click on the item: the mark drops one pixel for two frames. Nothing while checking or with Reduce Motion.
    mutating func click(now: TimeInterval) {
        guard !still, let seq = MarkMotion.click(state) else { return }
        steps = [.sequence(seq), .pose(MarkPose(state))]
        started = now
    }

    mutating func setPauses(_ next: MarkPauses, now: TimeInterval) {
        guard next != pauses else { return }
        pauses = next
        if next.still {
            steps = [.pose(MarkPose(state))]
            started = now
        } else if state == .checking, let since = checkingSince, now - since < MarkMotion.checkLimit {
            // back within the limit: the loop goes on in step with the clock
            steps = [.sequence(.checkingLoop)]
            started = since
        }
    }

    private struct Position {
        let frame: MarkFrame
        /// Absolute time of the next frame change, nil when the frame stays.
        let change: TimeInterval?
    }

    private func position(at now: TimeInterval) -> Position {
        let interval = MarkMotion.interval
        var t0 = started
        for (i, step) in steps.enumerated() {
            let last = i == steps.count - 1
            switch step {
            case .pose(let pose):
                if last { return Position(frame: .pose(pose), change: nil) }
                if now < t0 + interval - 0.000_1 { return Position(frame: .pose(pose), change: t0 + interval) }
                t0 += interval
            case .sequence(.checkingLoop):
                let n = Int((max(0, now - t0) / interval + 0.000_1).rounded(.down))
                let limit = Int((MarkMotion.checkLimit / interval).rounded())
                let freeze = limit + (MarkMotion.holdFrame - limit % 20 + 20) % 20
                if n >= freeze { return Position(frame: .pose(.check), change: nil) }
                return Position(frame: .sequence(.checkingLoop, n % 20), change: t0 + Double(n + 1) * interval)
            case .sequence(let seq):
                let n = Int((max(0, now - t0) / interval + 0.000_1).rounded(.down))
                if n < seq.frames {
                    if last && n == seq.frames - 1 { return Position(frame: .sequence(seq, n), change: nil) }
                    return Position(frame: .sequence(seq, n), change: t0 + Double(n + 1) * interval)
                }
                if last { return Position(frame: .sequence(seq, seq.frames - 1), change: nil) }
                t0 += seq.duration
            }
        }
        return Position(frame: .pose(MarkPose(state)), change: nil)
    }

    func frame(at now: TimeInterval) -> MarkFrame {
        position(at: now).frame
    }

    /// Seconds to the next frame change, or nil when the icon stands still (no timer at all).
    func nextTick(at now: TimeInterval) -> TimeInterval? {
        position(at: now).change.map { max(0.001, $0 - now) }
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
