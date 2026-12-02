import Foundation

struct ThemeColor {
    let light: UInt32
    let dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
}

enum SignalTokens {
    static let bg = ThemeColor(light: 0xF5F5F3, dark: 0x0B0B0B, lightAlpha: 0.97, darkAlpha: 0.97)
    static let solid = ThemeColor(light: 0xF5F5F3, dark: 0x0B0B0B)
    static let card = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.055, darkAlpha: 0.07)
    static let hover = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.10)
    static let sel = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.11, darkAlpha: 0.14)
    static let t1 = ThemeColor(light: 0x0D0D0D, dark: 0xF4F4F4)
    static let t2 = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.68, darkAlpha: 0.68)
    static let t3 = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.60, darkAlpha: 0.56)
    static let accent = ThemeColor(light: 0xD3101E, dark: 0xFF3B2F)
    static let onAccent = ThemeColor(light: 0xFFFFFF, dark: 0x111111)
    static let accentSoft = ThemeColor(light: 0xD3101E, dark: 0xFF3B2F, lightAlpha: 0.10, darkAlpha: 0.16)
    static let warn = ThemeColor(light: 0x8A5300, dark: 0xFFB340)
    static let dotOff = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.14)
    static let ring = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.58, darkAlpha: 0.62)
    static let line = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.44, darkAlpha: 0.42)
    static let edge = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.18, darkAlpha: 0.14)
    static let track = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.14)
    static let switchOff = ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.56, darkAlpha: 0.62)
    static let scrim = ThemeColor(light: 0xF5F5F3, dark: 0x0B0B0B, lightAlpha: 0.55, darkAlpha: 0.55)
}

enum PanelAppearance: String, CaseIterable {
    case system, light, dark

    static let defaultsKey = "NimbusAppearance"
    static let legacyKey = "NimbusPanelTheme"

    static var current: PanelAppearance = resolved()

    static func resolved(in defaults: UserDefaults = .standard) -> PanelAppearance {
        migrate(defaults)
        return defaults.string(forKey: defaultsKey).flatMap(PanelAppearance.init(rawValue:)) ?? .system
    }

    static func migrate(_ defaults: UserDefaults) {
        guard defaults.object(forKey: legacyKey) != nil else { return }
        if defaults.object(forKey: defaultsKey) == nil {
            defaults.set(PanelAppearance.system.rawValue, forKey: defaultsKey)
        }
        defaults.removeObject(forKey: legacyKey)
    }

    static func select(_ appearance: PanelAppearance, in defaults: UserDefaults = .standard) {
        current = appearance
        defaults.set(appearance.rawValue, forKey: defaultsKey)
    }

    var title: String {
        switch self {
        case .system: return "Как в системе"
        case .light: return "Светлое"
        case .dark: return "Тёмное"
        }
    }
}
