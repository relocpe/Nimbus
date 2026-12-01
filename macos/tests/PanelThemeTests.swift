import Foundation

var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}

let defaults = UserDefaults.standard
let key = NimbusTheme.defaultsKey
let previousValue = defaults.object(forKey: key)
let previousTheme = NimbusTheme.current
defer {
    if let previousValue {
        defaults.set(previousValue, forKey: key)
    } else {
        defaults.removeObject(forKey: key)
    }
    NimbusTheme.select(previousTheme)
}

eq(NimbusTheme.defaultsKey, "NimbusPanelTheme", "defaults key")
eq(NimbusTheme.minimalGlow.title, "Minimal Glow", "default title")
check(NimbusTheme.raycast.palette.accent.light != NimbusTheme.minimalGlow.palette.accent.light, "accents differ")
check(NimbusTheme.raycast.palette.radius != NimbusTheme.minimalGlow.palette.radius, "radii differ")

defaults.removeObject(forKey: key)
eq(NimbusTheme.resolved(), .minimalGlow, "missing key uses default")

NimbusTheme.select(.raycast)
eq(defaults.string(forKey: key), NimbusTheme.raycast.rawValue, "raycast written")
eq(NimbusTheme.current, .raycast, "current after raycast")
eq(NimbusTheme.current.palette.accent.light, NimbusTheme.raycast.palette.accent.light, "current tokens after raycast")
eq(NimbusTheme.current.palette.radius, NimbusTheme.raycast.palette.radius, "radius after raycast")

NimbusTheme.select(.minimalGlow)
eq(defaults.string(forKey: key), NimbusTheme.minimalGlow.rawValue, "minimal glow written")
eq(NimbusTheme.current, .minimalGlow, "current after minimal glow")
eq(NimbusTheme.current.palette.accent.light, NimbusTheme.minimalGlow.palette.accent.light, "current tokens after minimal glow")
eq(NimbusTheme.current.palette.radius, NimbusTheme.minimalGlow.palette.radius, "radius after minimal glow")

eq(StatusMark.assetName(for: .on), "nimbus-menubar-on", "on asset")
eq(StatusMark.assetName(for: .off), "nimbus-menubar-off", "off asset")
eq(StatusMark.assetName(for: .problem), "nimbus-menubar-fail", "fail asset")
eq(StatusMark.assetName(for: .checking), "nimbus-menubar-on", "connecting asset")
eq(Set(MarkState.allCases.map(StatusMark.assetName(for:))), ["nimbus-menubar-on", "nimbus-menubar-off", "nimbus-menubar-fail"], "asset set")

func luminance(_ hex: UInt32) -> Double {
    func channel(_ v: UInt32) -> Double {
        let c = Double(v) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel((hex >> 16) & 0xFF) + 0.7152 * channel((hex >> 8) & 0xFF) + 0.0722 * channel(hex & 0xFF)
}
func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    let la = luminance(a), lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}
for theme in NimbusTheme.allCases {
    let p = theme.palette
    for (name, dark) in [("light", false), ("dark", true)] {
        func hex(_ c: ThemeColor) -> UInt32 { dark ? c.dark : c.light }
        for surface in [p.solid, p.raised] {
            for (label, token) in [("t1", p.t1), ("t2", p.t2), ("t3", p.t3), ("warn", p.warn), ("err", p.err)] {
                let ratio = contrast(hex(token), hex(surface))
                check(ratio >= 4.5, "\(theme.rawValue) \(name) \(label) contrast \(ratio)")
            }
        }
        let track = contrast(hex(p.switchOff), hex(p.solid))
        check(track >= 3, "\(theme.rawValue) \(name) switch off contrast \(track)")
    }
}

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
