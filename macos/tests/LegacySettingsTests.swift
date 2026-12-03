import Foundation

var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL (line \(line)): \(message)") }
}

let suite = "nimbus-appearance-tests-\(ProcessInfo.processInfo.processIdentifier)"
let defaults = UserDefaults(suiteName: suite)!

check(LegacyPanelSettings.keys == ["NimbusPanelTheme", "NimbusAppearance"], "keys of the old theme and appearance choices")

LegacyPanelSettings.clean(defaults)
check(defaults.object(forKey: "NimbusPanelTheme") == nil, "nothing stored stays empty")

for value in ["raycast", "minimalGlow", "dark", "something"] as [Any] + [5] {
    defaults.set(value, forKey: "NimbusPanelTheme")
    defaults.set(value, forKey: "NimbusAppearance")
    defaults.set(true, forKey: "NimbusAutoPauseVpn")
    LegacyPanelSettings.clean(defaults)
    check(defaults.object(forKey: "NimbusPanelTheme") == nil, "old theme \(value) removed")
    check(defaults.object(forKey: "NimbusAppearance") == nil, "old appearance \(value) removed")
    check(defaults.bool(forKey: "NimbusAutoPauseVpn"), "other settings untouched")
}

UserDefaults.standard.removePersistentDomain(forName: suite)
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
