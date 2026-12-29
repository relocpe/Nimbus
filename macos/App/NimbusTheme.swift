import Foundation

struct ThemeColor {
    let light: UInt32
    let dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
    var highContrastLightAlpha: CGFloat? = nil
    var highContrastDarkAlpha: CGFloat? = nil
}

/// v2 refresh («Инверсия»): synced with design/tokens.json. Graphite and white, strictly one ink capsule per screen.
enum InkTokens {
    static let page = ThemeColor(light: 0xFFFFFF, dark: 0x0B0B0D)
    static let pop = ThemeColor(light: 0xFFFFFF, dark: 0x1B1B1E)
    static let side = ThemeColor(light: 0xF3F3F5, dark: 0x161618)
    static let card = ThemeColor(light: 0xF6F6F8, dark: 0x18181B)
    static let card2 = ThemeColor(light: 0xE9E9ED, dark: 0x27272B)
    static let sep = ThemeColor(light: 0xE4E4E8, dark: 0x2A2A2F)
    static let t1 = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let t2 = ThemeColor(light: 0x636368, dark: 0x9A9AA2)
    static let line = ThemeColor(light: 0x74747A, dark: 0x7E7E86)
    static let cardStroke = ThemeColor(
        light: 0x0A0A0A, dark: 0xFFFFFF,
        lightAlpha: 0.06, darkAlpha: 0.07,
        highContrastLightAlpha: 0.32, highContrastDarkAlpha: 0.34
    )
    static let focusRing = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let tile = ThemeColor(light: 0x1D1D1F, dark: 0x3A3A3F)
    static let tileGlyph = ThemeColor(light: 0xFFFFFF, dark: 0xF5F5F7)
    static let ink = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let onInk = ThemeColor(light: 0xFFFFFF, dark: 0x0A0A0A)
    static let onInk2 = ThemeColor(light: 0xB4B4BA, dark: 0x55555C)
    static let button = ThemeColor(light: 0xE8E8EC, dark: 0x2B2B30)
    static let term = ThemeColor(light: 0x0A0A0A, dark: 0x000000)
    static let termText = ThemeColor(light: 0xE8E8EA, dark: 0xE8E8EA)
    static let termText2 = ThemeColor(light: 0x9A9AA0, dark: 0x8E8E93)
    static let popCard = ThemeColor(light: 0xF6F6F8, dark: 0x26262A)
    static let popButton = ThemeColor(light: 0xE8E8EC, dark: 0x38383E)
    // switch (v2): explicit colours, never the system white
    static let toggleOnTrack = ThemeColor(light: 0x0A0A0A, dark: 0xF5F5F7)
    static let toggleOnKnob = ThemeColor(light: 0xFFFFFF, dark: 0x0A0A0A)
    static let toggleOffFill = ThemeColor(light: 0xFFFFFF, dark: 0x27272B, lightAlpha: 0, darkAlpha: 1)
    static let toggleOffLine = ThemeColor(light: 0x86868B, dark: 0x8E8E93)
    static let popoverToggleOnTrack = ThemeColor(light: 0x1D1D1F, dark: 0x3E3E45)
    static let popoverToggleOnKnob = ThemeColor(light: 0xFFFFFF, dark: 0xF5F5F7)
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
