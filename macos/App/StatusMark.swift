import Foundation

enum MarkState: Equatable, CaseIterable {
    case off, checking, on, problem
}

enum StatusMark {
    static func assetName(for state: MarkState) -> String {
        MarkFrame.still(state).assetName
    }
}

enum MarkFrame: Equatable {
    case still(MarkState)
    case connecting(Int)

    var assetName: String {
        switch self {
        case .still(.on): return "nimbus-menubar-on"
        case .still(.off): return "nimbus-menubar-off"
        case .still(.problem): return "nimbus-menubar-fail"
        case .still(.checking): return "nimbus-connecting-static"
        case .connecting(let index): return String(format: "nimbus-connecting-%02d", index)
        }
    }

    static var allAssetNames: [String] {
        MarkState.allCases.map { MarkFrame.still($0).assetName } + (0..<ConnectingMotion.frameCount).map { MarkFrame.connecting($0).assetName }
    }
}

enum ConnectingMotion {
    static let frameCount = 16
    static let interval: TimeInterval = 0.075
    static let limit: TimeInterval = 20
    static let finishWindow: TimeInterval = 0.3

    static var cycle: TimeInterval { interval * Double(frameCount) }

    static func frame(for state: MarkState, elapsed: TimeInterval, reduceMotion: Bool, paused: Bool = false) -> MarkFrame {
        guard state == .checking, !reduceMotion, !paused, elapsed < limit else { return .still(state) }
        return .connecting(index(at: elapsed))
    }

    static func index(at elapsed: TimeInterval) -> Int {
        Int((max(0, elapsed) / interval).rounded(.down)) % frameCount
    }

    static func animates(_ state: MarkState, elapsed: TimeInterval, reduceMotion: Bool, paused: Bool = false) -> Bool {
        frame(for: state, elapsed: elapsed, reduceMotion: reduceMotion, paused: paused) != .still(state)
    }

    static func finishDelay(elapsed: TimeInterval, reduceMotion: Bool) -> TimeInterval? {
        guard !reduceMotion, elapsed >= 0, elapsed < limit else { return nil }
        let cycles = (elapsed / cycle).rounded(.down) + 1
        let left = cycles * cycle - elapsed
        return left <= finishWindow + 0.000_1 ? left : nil
    }
}
