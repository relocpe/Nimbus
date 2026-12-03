import Foundation

struct ThemeColor {
    let light: UInt32
    let dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
}

/// Solid colours from the «Сигнал» spec (signal-spec/tokens.json): contrast doesn't depend on what's behind.
enum SignalTokens {
    static let bg = ThemeColor(light: 0xF5F5F3, dark: 0x121212)
    static let solid = bg
    static let card = ThemeColor(light: 0xEBEBE9, dark: 0x1E1E1E)
    static let cardHover = ThemeColor(light: 0xE3E3E1, dark: 0x262626)
    static let sel = ThemeColor(light: 0xDEDEDB, dark: 0x2C2C2C)
    static let border = ThemeColor(light: 0xDEDEDB, dark: 0x2C2C2C)
    static let divider = ThemeColor(light: 0xE0E0DD, dark: 0x2A2A2A)
    static let t1 = ThemeColor(light: 0x0D0D0D, dark: 0xF2F2F2)
    static let t2 = ThemeColor(light: 0x52524F, dark: 0xADADAD)
    static let t3 = ThemeColor(light: 0x696965, dark: 0x8F8F8F)
    static let control = ThemeColor(light: 0x7A7A76, dark: 0x767676)
    static let accent = ThemeColor(light: 0xD3101E, dark: 0xFF3B2F)
    /// Fill behind text (the red «Подобрать», primary buttons): a deeper red, white text stays ≥ 5.4:1.
    static let accentFill = ThemeColor(light: 0xD3101E, dark: 0xC42B1C)
    static let onAccent = ThemeColor(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let accentSoft = ThemeColor(light: 0xD3101E, dark: 0xFF3B2F, lightAlpha: 0.10, darkAlpha: 0.16)
    static let warn = ThemeColor(light: 0x8A5300, dark: 0xFFB340)
    /// The off mark: t1 at 30 %.
    static let dotOff = ThemeColor(light: 0x0D0D0D, dark: 0xF2F2F2, lightAlpha: 0.30, darkAlpha: 0.30)
    static let scrim = ThemeColor(light: 0xF5F5F3, dark: 0x121212, lightAlpha: 0.55, darkAlpha: 0.55)
}

/// «Сигнал» is the only look; light and dark follow the system. Drops the theme choice older builds stored.
enum LegacyPanelSettings {
    static let keys = ["NimbusPanelTheme", "NimbusAppearance"]

    static func clean(_ defaults: UserDefaults = .standard) {
        for key in keys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }
}
