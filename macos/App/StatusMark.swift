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

enum DotKind: Equatable {
    case background, ink, ring, gap, accent
}

/// The panel N: 12×14 dots, one dot per point of the 1× bar mark on the 36-unit N V3 grid.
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
