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

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
