import Foundation

var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}

let suite = "nimbus-appearance-tests-\(ProcessInfo.processInfo.processIdentifier)"
let defaults = UserDefaults(suiteName: suite)!
func reset() {
    defaults.removeObject(forKey: PanelAppearance.defaultsKey)
    defaults.removeObject(forKey: PanelAppearance.legacyKey)
}

eq(PanelAppearance.defaultsKey, "NimbusAppearance", "new key")
eq(PanelAppearance.legacyKey, "NimbusPanelTheme", "legacy key")
eq(PanelAppearance.allCases.map(\.title), ["Как в системе", "Светлое", "Тёмное"], "titles in order")

reset()
eq(PanelAppearance.resolved(in: defaults), .system, "nothing stored")
check(defaults.object(forKey: PanelAppearance.defaultsKey) == nil, "nothing written without a legacy value")

for legacy in ["raycast", "minimalGlow", "something"] as [Any] + [5] {
    reset()
    defaults.set(legacy, forKey: PanelAppearance.legacyKey)
    eq(PanelAppearance.resolved(in: defaults), .system, "legacy \(legacy) becomes system")
    check(defaults.object(forKey: PanelAppearance.legacyKey) == nil, "legacy \(legacy) removed")
    eq(defaults.string(forKey: PanelAppearance.defaultsKey), "system", "legacy \(legacy) migrated")
}

reset()
defaults.set("dark", forKey: PanelAppearance.defaultsKey)
defaults.set("raycast", forKey: PanelAppearance.legacyKey)
eq(PanelAppearance.resolved(in: defaults), .dark, "new value wins over a leftover legacy value")
check(defaults.object(forKey: PanelAppearance.legacyKey) == nil, "leftover legacy removed")

reset()
for option in PanelAppearance.allCases {
    PanelAppearance.select(option, in: defaults)
    eq(defaults.string(forKey: PanelAppearance.defaultsKey), option.rawValue, "\(option) written")
    eq(PanelAppearance.current, option, "\(option) current")
    eq(PanelAppearance.resolved(in: defaults), option, "\(option) read back")
}

reset()
defaults.set("sepia", forKey: PanelAppearance.defaultsKey)
eq(PanelAppearance.resolved(in: defaults), .system, "unknown value falls back to system")

func channel(_ v: Double) -> Double {
    let c = v / 255
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
}
func luminance(_ c: [Double]) -> Double { 0.2126 * channel(c[0]) + 0.7152 * channel(c[1]) + 0.0722 * channel(c[2]) }
func contrast(_ a: [Double], _ b: [Double]) -> Double {
    let la = luminance(a), lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}
func rgb(_ hex: UInt32) -> [Double] { [Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)] }
func over(_ token: ThemeColor, _ dark: Bool, _ under: [Double]) -> [Double] {
    let fg = rgb(dark ? token.dark : token.light)
    let a = Double(dark ? token.darkAlpha : token.lightAlpha)
    return zip(fg, under).map { $0 * a + $1 * (1 - a) }
}

let t = SignalTokens.self
for dark in [false, true] {
    let scheme = dark ? "dark" : "light"
    for wallpaper in [[0.0, 0, 0], [255.0, 255, 255]] {
        let bg = over(t.bg, dark, wallpaper)
        let card = over(t.card, dark, bg)
        for (surfaceName, surface) in [("bg", bg), ("card", card)] {
            for (name, token) in [("t1", t.t1), ("t2", t.t2), ("t3", t.t3), ("warn", t.warn)] {
                let ratio = contrast(over(token, dark, surface), surface)
                check(ratio >= 4.5, "\(scheme) \(name) on \(surfaceName) over \(wallpaper[0]): \(ratio)")
            }
            for (name, token) in [("accent", t.accent), ("ring", t.ring), ("line", t.line), ("switch", t.switchOff)] {
                let ratio = contrast(over(token, dark, surface), surface)
                check(ratio >= 3, "\(scheme) \(name) on \(surfaceName) over \(wallpaper[0]): \(ratio)")
            }
        }
        let accentText = contrast(over(t.accent, dark, bg), bg)
        check(accentText >= 4.5, "\(scheme) accent text on bg over \(wallpaper[0]): \(accentText)")
        let chip = contrast(over(t.solid, dark, [0, 0, 0]), over(t.t1, dark, bg))
        check(chip >= 4.5, "\(scheme) selected chip text: \(chip)")
    }
    let onAccent = contrast(rgb(dark ? t.onAccent.dark : t.onAccent.light), rgb(dark ? t.accent.dark : t.accent.light))
    check(onAccent >= 4.5, "\(scheme) text on accent: \(onAccent)")
    let knob = contrast([255, 255, 255], rgb(dark ? t.accent.dark : t.accent.light))
    check(knob >= 3, "\(scheme) switch knob on accent: \(knob)")
}

defaults.removePersistentDomain(forName: suite)
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
