import Foundation

enum MarkState: Equatable, CaseIterable {
    case off, checking, on, problem
}

enum StatusMark {
    static func assetName(for state: MarkState) -> String {
        switch state {
        case .on: return "nimbus-menubar-on"
        case .off: return "nimbus-menubar-off"
        case .problem: return "nimbus-menubar-fail"
        case .checking: return "nimbus-menubar-connecting-static"
        }
    }
}
