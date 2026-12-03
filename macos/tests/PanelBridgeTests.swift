import Foundation

// PanelBridge against the shared fixtures in panel/tests/fixtures (the Rust side reads the same files).
// Run from the repo root, or pass the fixtures directory as the first argument.

var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}

let fixtures = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "panel/tests/fixtures"

func json(_ text: String) -> NSDictionary? {
    guard let data = text.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? NSDictionary
}

func fixture(_ name: String) -> NSDictionary? {
    guard let text = try? String(contentsOfFile: fixtures + "/" + name, encoding: .utf8) else {
        print("FAIL: missing fixture \(name) in \(fixtures)")
        failures += 1
        return nil
    }
    return json(text)
}

func sameAsFixture(_ state: PanelBridge.State, _ name: String, line: Int = #line) {
    let encoded = PanelBridge.line(state)
    check(!encoded.contains("\n"), "\(name): one line", line: line)
    guard let got = json(encoded), let want = fixture(name) else {
        check(false, "\(name): not JSON", line: line)
        return
    }
    func canonical(_ value: Any?) -> String {
        guard let value, let data = try? JSONSerialization.data(withJSONObject: [value], options: [.sortedKeys]) else { return "nil" }
        return String(data: data, encoding: .utf8) ?? "?"
    }
    for key in want.allKeys as! [String] where canonical(got[key]) != canonical(want[key]) {
        check(false, "\(name).\(key): got \(canonical(got[key])), expected \(canonical(want[key]))", line: line)
    }
    eq(Set(got.allKeys as! [String]), Set(want.allKeys as! [String]), "\(name): keys", line: line)
}

let now = Date(timeIntervalSince1970: 1_800_000_000)
let strategies = [
    PanelBridge.StrategyItem(id: "general-simple-fake", name: "general (SIMPLE FAKE)"),
    PanelBridge.StrategyItem(id: "general-alt3", name: "general (ALT3)"),
    PanelBridge.StrategyItem(id: "general-fake-tls-auto-alt3", name: "general (FAKE TLS AUTO ALT3)"),
]

var on = PanelBridge.Snapshot()
on.phase = "on"
on.title = "Обход работает"
on.subtitle = "Discord и YouTube открываются"
on.running = true
on.switchOn = true
on.uptimeWords = "2 ч 14 мин"
on.lastProbe = now.addingTimeInterval(-16)
on.discord = .ok
on.discordMs = 42
on.youtube = .ok
on.youtubeMs = 118
on.strategyName = "general (ALT3)"
on.selectedStrategyID = "general-alt3"
on.strategies = strategies
sameAsFixture(PanelBridge.state(on, now: now), "state-mac-on.json")

var off = on
off.phase = "off"
off.title = "Обход выключен"
off.subtitle = "Discord и YouTube могут не открываться"
off.running = false
off.switchOn = false
off.uptimeWords = nil
off.probePlaceholder = ""
off.discord = .off
off.youtube = .off
sameAsFixture(PanelBridge.state(off, now: now), "state-off.json")

// wording
var s = on
eq(PanelBridge.since(s, now: now.addingTimeInterval(130)), "проверено 2 мин назад", "minutes")
s.probePlaceholder = "проверяем"
eq(PanelBridge.since(s, now: now), "проверяем", "placeholder wins")
s.lastProbe = nil
s.probePlaceholder = nil
eq(PanelBridge.since(s, now: now), "", "never probed")
eq(PanelBridge.service("YouTube", .bad, nil), PanelBridge.Service(name: "YouTube", shape: "bad", value: "нет ответа"), "bad")
eq(PanelBridge.service("Discord", .unknown, nil).shape, "checking", "unknown spins")
eq(PanelBridge.service("Discord", .ok, nil).value, "—", "ok without a sample")

var starting = off
starting.phase = "checking"
starting.busy = true
starting.switchOn = true
let st = PanelBridge.state(starting, now: now)
eq(st.toggle.caption, "Запускается…", "starting caption")
eq(st.toggle.enabled, false, "switch locked while busy")
eq(st.strategy.enabled, false, "strategy locked while busy")

var problem = on
problem.phase = "problem"
problem.youtube = .bad
problem.findEnabled = true
problem.updatingLists = true
problem.canUpdateLists = false
problem.notice = "Обновляем списки…"
let pr = PanelBridge.state(problem, now: now)
eq(pr.pick.accent, true, "pick is red on a failure")
let update = pr.actions.first { $0.id == "update" }
eq(update?.busy, true, "update spins")
eq(update?.enabled, false, "update locked")
eq(pr.notice, PanelBridge.Notice(text: "Обновляем списки…", error: false), "notice")
check(PanelBridge.line(pr).contains("\"reduce_motion\":false"), "snake_case key")
check(PanelBridge.line(pr).contains("\"dark\":null"), "dark null follows the system")

// events
eq(PanelBridge.event(#"{"type":"ready","version":1}"#), .ready(version: 1), "ready")
eq(PanelBridge.event(#"{"type":"action","id":"toggle"}"#), .action(id: "toggle", value: nil), "action")
eq(PanelBridge.event(#"{"type":"action","id":"strategy","value":"general-alt3"}"#), .action(id: "strategy", value: "general-alt3"), "strategy")
eq(PanelBridge.event(#"{"type":"hidden","reason":"blur"}"#), .hidden(reason: "blur"), "hidden")
eq(PanelBridge.event(#"{"type":"shown"}"#), .shown, "shown")
eq(PanelBridge.event("garbage"), nil, "garbage")
eq(PanelBridge.event(#"{"type":"action"}"#), nil, "action without id")

var buffer = Data()
eq(PanelBridge.lines(&buffer, appending: Data(#"{"type":"shown"}"#.utf8)), [], "partial line waits")
eq(PanelBridge.lines(&buffer, appending: Data("\n{\"type\":\"hidden\",\"reason\":\"blur\"}\n{\"ty".utf8)),
   [#"{"type":"shown"}"#, #"{"type":"hidden","reason":"blur"}"#], "two lines")
eq(String(data: buffer, encoding: .utf8), #"{"ty"#, "tail kept")

// commands
let show = json(PanelBridge.show(x: 10, y: 31, width: 336, height: 556))
eq(show?["type"] as? String, "show", "show type")
eq(show?["align"] as? String, "top", "show align")
eq(show?["height"] as? Double, 556, "show height")
eq(json(PanelBridge.hide)?["type"] as? String, "hide", "hide")
eq(json(PanelBridge.quit)?["type"] as? String, "quit", "quit")
let glyphs = json(PanelBridge.glyphs(scale: 2, items: ["more": Data([1, 2, 3])]))
eq((glyphs?["items"] as? NSDictionary)?["more"] as? String, "AQID", "glyph base64")

// placement: a 1440×900 display, menu bar 24 pt, status item at x 1300…1324
let place = PanelBridge.placement(button: (1300, 876, 24, 24), screen: (0, 0, 1440, 900), mainHeight: 900,
                                  size: (336, 556), margin: 18)
eq(place.x, 1440 - 336 - 8 + 18, "clamped to the right edge")
eq(place.y, 900 - (876 - 6 + 18), "6 pt under the menu bar, less the shadow margin")
let middle = PanelBridge.placement(button: (700, 876, 24, 24), screen: (0, 0, 1440, 900), mainHeight: 900,
                                   size: (336, 556), margin: 18)
eq(middle.x, 712 - 168, "centred under the item")

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("PanelBridge tests passed")
