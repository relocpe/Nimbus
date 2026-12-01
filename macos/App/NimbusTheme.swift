import Foundation

struct ThemeColor {
    let light: UInt32
    let dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
}

struct ThemePalette {
    var panel: ThemeColor
    var solid: ThemeColor
    var raised: ThemeColor
    var line: ThemeColor
    var line2: ThemeColor
    var edge: ThemeColor
    var hover: ThemeColor
    var sel: ThemeColor
    var kbd: ThemeColor
    var t1: ThemeColor
    var t2: ThemeColor
    var t3: ThemeColor
    var accent: ThemeColor
    var accentSoft: ThemeColor
    var warn: ThemeColor
    var err: ThemeColor
    var switchOff: ThemeColor
    var scrim: ThemeColor
    var radius: CGFloat
}

enum NimbusTheme: String, CaseIterable {
    case raycast, minimalGlow

    static let defaultsKey = "NimbusPanelTheme"

    static var current: NimbusTheme = resolved()

    static func resolved(in defaults: UserDefaults = .standard) -> NimbusTheme {
        defaults.string(forKey: defaultsKey).flatMap(NimbusTheme.init(rawValue:)) ?? .minimalGlow
    }

    static func select(_ theme: NimbusTheme) {
        current = theme
        UserDefaults.standard.set(theme.rawValue, forKey: defaultsKey)
    }

    var title: String {
        switch self {
        case .raycast: return "Raycast"
        case .minimalGlow: return "Minimal Glow"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .raycast:
            return ThemePalette(
                panel: ThemeColor(light: 0xFBFBFC, dark: 0x161618, lightAlpha: 0.95, darkAlpha: 0.86),
                solid: ThemeColor(light: 0xFBFBFC, dark: 0x161618),
                raised: ThemeColor(light: 0xF4F4F6, dark: 0x121214),
                line: ThemeColor(light: 0xE6E6EA, dark: 0x26262B),
                line2: ThemeColor(light: 0xE7E7EC, dark: 0x26262C),
                edge: ThemeColor(light: 0xD4D4DA, dark: 0x2C2C31),
                hover: ThemeColor(light: 0xEDEDF1, dark: 0x232328),
                sel: ThemeColor(light: 0xE4E4E9, dark: 0x2A2A30),
                kbd: ThemeColor(light: 0xF1F1F4, dark: 0x202024),
                t1: ThemeColor(light: 0x1B1B1F, dark: 0xEDEDF0),
                t2: ThemeColor(light: 0x5F5F6A, dark: 0x9A9AA5),
                t3: ThemeColor(light: 0x6A6A74, dark: 0x8A8A95),
                accent: ThemeColor(light: 0x007AFF, dark: 0x0A84FF),
                accentSoft: ThemeColor(light: 0xE6F0FF, dark: 0x17263D),
                warn: ThemeColor(light: 0x8A5300, dark: 0xE2A33E),
                err: ThemeColor(light: 0xC42B1C, dark: 0xFF453A),
                switchOff: ThemeColor(light: 0x8E8E93, dark: 0x65656B),
                scrim: ThemeColor(light: 0xFAFAFB, dark: 0x08090A, lightAlpha: 0.55, darkAlpha: 0.55),
                radius: 12
            )
        case .minimalGlow:
            return ThemePalette(
                panel: ThemeColor(light: 0xFBFBFB, dark: 0x0E0E0F, lightAlpha: 0.97, darkAlpha: 0.94),
                solid: ThemeColor(light: 0xFBFBFB, dark: 0x0E0E0F),
                raised: ThemeColor(light: 0xF1F1F2, dark: 0x171718),
                line: ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.09),
                line2: ThemeColor(light: 0xE4E4E6, dark: 0x262628),
                edge: ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.10),
                hover: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0, lightAlpha: 0.07, darkAlpha: 0.07),
                sel: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0, lightAlpha: 0.12, darkAlpha: 0.12),
                kbd: ThemeColor(light: 0xEDEDEF, dark: 0x1F1F21),
                t1: ThemeColor(light: 0x101012, dark: 0xEDEDEE),
                t2: ThemeColor(light: 0x55555B, dark: 0xA3A3A8),
                t3: ThemeColor(light: 0x62626A, dark: 0x8C8C92),
                accent: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0),
                accentSoft: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0, lightAlpha: 0.12, darkAlpha: 0.16),
                warn: ThemeColor(light: 0x8A5300, dark: 0xE2A33E),
                err: ThemeColor(light: 0xC42B1C, dark: 0xFF453A),
                switchOff: ThemeColor(light: 0x8E8E93, dark: 0x65656B),
                scrim: ThemeColor(light: 0xFBFBFB, dark: 0x0E0E0F, lightAlpha: 0.55, darkAlpha: 0.55),
                radius: 14
            )
        }
    }
}
