import Foundation

struct ThemeColor {
    let light: UInt32
    let dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
}

/// r5 «Инверсия»: graphite and white, no accent colour. Shape and motion carry the state.
enum InkTokens {
    static let page = ThemeColor(light: 0xFFFFFF, dark: 0x0B0B0C)
    static let pop = ThemeColor(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let side = ThemeColor(light: 0xF2F2F3, dark: 0x1C1C1E)
    static let card = ThemeColor(light: 0xF5F5F6, dark: 0x18181A)
    static let card2 = ThemeColor(light: 0xEAEAEC, dark: 0x2A2A2D)
    static let sep = ThemeColor(light: 0xE5E5E7, dark: 0x2A2A2D)
    static let t1 = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let t2 = ThemeColor(light: 0x656569, dark: 0x98989F)
    static let line = ThemeColor(light: 0x76767B, dark: 0x7C7C82)
    static let cardStroke = ThemeColor(light: 0x0A0A0A, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.06)
    static let focusRing = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let tile = ThemeColor(light: 0x1D1D1F, dark: 0x3A3A3C)
    static let tileGlyph = ThemeColor(light: 0xFFFFFF, dark: 0xF5F5F7)
    static let ink = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let onInk = ThemeColor(light: 0xFFFFFF, dark: 0x0A0A0A)
    static let onInk2 = ThemeColor(light: 0xB4B4B9, dark: 0x55555A)
    static let button = ThemeColor(light: 0xE8E8EA, dark: 0x2C2C2E)
    static let term = ThemeColor(light: 0x0A0A0A, dark: 0x000000)
    static let termText = ThemeColor(light: 0xE8E8EA, dark: 0xE8E8EA)
    static let termText2 = ThemeColor(light: 0x9A9AA0, dark: 0x8E8E93)
    static let popCard = ThemeColor(light: 0xF5F5F6, dark: 0x2A2A2D)
    static let popButton = ThemeColor(light: 0xE8E8EA, dark: 0x3A3A3C)
    // switch (v2): explicit colours, never the system white
    static let toggleOnTrack = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let toggleOnKnob = ThemeColor(light: 0xFFFFFF, dark: 0x0A0A0A)
    static let toggleOffFill = ThemeColor(light: 0xFFFFFF, dark: 0x2A2A2D, lightAlpha: 0, darkAlpha: 1)
    static let toggleOffLine = ThemeColor(light: 0x86868B, dark: 0x8E8E93)
}

/// One look; light and dark follow the system. Drops the theme choice older builds stored.
enum LegacyPanelSettings {
    static let keys = ["NimbusPanelTheme", "NimbusAppearance"]

    static func clean(_ defaults: UserDefaults = .standard) {
        for key in keys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }
}
