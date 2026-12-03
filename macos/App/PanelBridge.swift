import Foundation

/// The pipe to nimbus-panel (panel/src/protocol.rs): one JSON object per line.
/// Foundation only, so the tests build without AppKit. RunePanel.swift does the process side.
enum PanelBridge {
    static let version = 1

    struct Button: Codable, Equatable {
        var id: String
        var title: String
        var glyph: String
        var help: String
        var enabled = true
        var busy = false
    }

    struct Toggle: Codable, Equatable {
        var on: Bool
        var enabled: Bool
        var caption: String
        var hint: String
        var help: String
    }

    struct Service: Codable, Equatable {
        var name: String
        var shape: String
        var value: String
    }

    struct StrategyItem: Codable, Equatable {
        var id: String
        var name: String
    }

    struct Strategy: Codable, Equatable {
        var name: String
        var selected: String
        var items: [StrategyItem]
        var enabled: Bool
    }

    struct Pick: Codable, Equatable {
        var title: String
        var accent: Bool
        var enabled: Bool
        var hint: String
        var help: String
    }

    struct Notice: Codable, Equatable {
        var text: String
        var error: Bool
    }

    struct State: Codable, Equatable {
        var type = "state"
        var platform = "mac"
        var dark: Bool?
        var reduceMotion = false
        var phase: String
        var title: String
        var subtitle: String
        var since: String
        var header: [Button]
        var toggle: Toggle
        var services: [Service]
        var strategy: Strategy
        var pick: Pick
        var actions: [Button]
        var notice: Notice

        enum CodingKeys: String, CodingKey {
            case type, platform, dark, phase, title, subtitle, since, header, toggle, services, strategy, pick, actions, notice
            case reduceMotion = "reduce_motion"
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(type, forKey: .type)
            try c.encode(platform, forKey: .platform)
            try c.encode(dark, forKey: .dark) // null follows the system
            try c.encode(reduceMotion, forKey: .reduceMotion)
            try c.encode(phase, forKey: .phase)
            try c.encode(title, forKey: .title)
            try c.encode(subtitle, forKey: .subtitle)
            try c.encode(since, forKey: .since)
            try c.encode(header, forKey: .header)
            try c.encode(toggle, forKey: .toggle)
            try c.encode(services, forKey: .services)
            try c.encode(strategy, forKey: .strategy)
            try c.encode(pick, forKey: .pick)
            try c.encode(actions, forKey: .actions)
            try c.encode(notice, forKey: .notice)
        }
    }

    enum Health: String { case off, unknown, checking, ok, bad }

    /// What the main page needs from HUDModel, copied out so this file stays testable.
    struct Snapshot {
        var phase = "off"
        var title = ""
        var subtitle = ""
        var running = false
        var busy = false
        var testing = false
        var switchOn = false
        var engineStarted: Date?
        /// EngineClock.words of the uptime; the app formats it.
        var uptimeWords: String?
        var lastProbe: Date?
        var probePlaceholder: String?
        var discord = Health.unknown
        var discordMs: Int?
        var youtube = Health.unknown
        var youtubeMs: Int?
        var strategyName = ""
        var selectedStrategyID = ""
        var strategies: [StrategyItem] = []
        var autoTitle = "Подобрать"
        var findEnabled = true
        var fullTestEnabled = true
        var canUpdateLists = true
        var updatingLists = false
        var notice = ""
        var noticeError = false
        var dark: Bool?
        var reduceMotion = false
    }

    /// «проверено 16 с назад», as SinceText words it.
    static func since(_ s: Snapshot, now: Date) -> String {
        if let p = s.probePlaceholder { return p }
        guard let date = s.lastProbe else { return "" }
        let sec = max(0, Int(now.timeIntervalSince(date)))
        return sec < 60 ? "проверено \(sec) с назад" : "проверено \(sec / 60) мин назад"
    }

    static func service(_ name: String, _ h: Health, _ ms: Int?) -> Service {
        switch h {
        case .ok: return Service(name: name, shape: "ok", value: ms.map { "\($0) мс" } ?? "—")
        case .bad: return Service(name: name, shape: "bad", value: "нет ответа")
        case .off: return Service(name: name, shape: "off", value: "не измеряется")
        case .checking, .unknown: return Service(name: name, shape: "checking", value: "проверка")
        }
    }

    /// The main page, worded exactly as MainPage in NimbusHUD.swift.
    static func state(_ s: Snapshot, now: Date = Date()) -> State {
        var caption = ""
        if s.running {
            caption = s.uptimeWords.map { "Работает " + $0 } ?? "Работает"
        } else if s.phase == "checking" {
            caption = "Запускается…"
        }
        return State(
            dark: s.dark,
            reduceMotion: s.reduceMotion,
            phase: s.phase,
            title: s.title,
            subtitle: s.subtitle,
            since: since(s, now: now),
            header: [
                Button(id: "more", title: "Ещё", glyph: "more", help: "Ещё (⌘E)"),
                Button(id: "settings", title: "Настройки", glyph: "settings", help: "Настройки (⌘,)"),
            ],
            toggle: Toggle(on: s.switchOn, enabled: !s.busy, caption: caption, hint: "⌘↩",
                           help: s.running ? "Выключить (⌘↩)" : "Включить (⌘↩)"),
            services: [service("Discord", s.discord, s.discordMs), service("YouTube", s.youtube, s.youtubeMs)],
            strategy: Strategy(name: s.strategyName, selected: s.selectedStrategyID, items: s.strategies, enabled: !s.busy),
            pick: Pick(title: s.autoTitle, accent: s.phase == "problem", enabled: s.findEnabled, hint: "⌘F",
                       help: "Подобрать стратегию (⌘F)"),
            actions: [
                Button(id: "test", title: "Тест", glyph: "test", help: "Тест стратегий (⌘T)"),
                Button(id: "lists", title: "Списки", glyph: "lists", help: "Списки (⌘L)"),
                Button(id: "diagnostics", title: "Диагностика", glyph: "diagnostics", help: "Диагностика (⌘D)"),
                Button(id: "update", title: "Обновить", glyph: "update", help: "Обновить списки (⌘U)",
                       enabled: s.canUpdateLists, busy: s.updatingLists),
            ],
            notice: Notice(text: s.notice, error: s.noticeError)
        )
    }

    // MARK: lines

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    static func line(_ state: State) -> String {
        guard let data = try? encoder.encode(state), let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    static func line(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// `rect` is the window in points from the top-left of the main display.
    static func show(x: Double, y: Double, width: Double, height: Double, align: String = "top") -> String {
        line(["type": "show", "x": x, "y": y, "width": width, "height": height, "align": align])
    }

    static let hide = #"{"type":"hide"}"#
    static let quit = #"{"type":"quit"}"#

    static func glyphs(scale: Double, items: [String: Data]) -> String {
        line(["type": "glyphs", "scale": scale, "items": items.mapValues { $0.base64EncodedString() }])
    }

    enum Event: Equatable {
        case ready(version: Int)
        case action(id: String, value: String?)
        case shown
        case hidden(reason: String)
    }

    static func event(_ line: String) -> Event? {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return nil }
        switch type {
        case "ready": return .ready(version: obj["version"] as? Int ?? 0)
        case "action":
            guard let id = obj["id"] as? String else { return nil }
            return .action(id: id, value: obj["value"] as? String)
        case "shown": return .shown
        case "hidden": return .hidden(reason: obj["reason"] as? String ?? "")
        default: return nil
        }
    }

    /// Splits a stdout chunk into whole lines, keeping the tail for the next read.
    static func lines(_ buffer: inout Data, appending chunk: Data) -> [String] {
        buffer.append(chunk)
        var out: [String] = []
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let s = String(data: lineData, encoding: .utf8), !s.isEmpty { out.append(s) }
        }
        return out
    }

    /// Where the panel window goes: centred under the status item, `gap` below the menu bar.
    /// Cocoa's bottom-left coordinates in, the panel's top-left points out.
    static func placement(button: (x: Double, y: Double, width: Double, height: Double),
                          screen: (x: Double, y: Double, width: Double, height: Double),
                          mainHeight: Double, size: (width: Double, height: Double),
                          margin: Double, gap: Double = 6) -> (x: Double, y: Double) {
        var x = button.x + button.width / 2 - size.width / 2
        x = min(max(x, screen.x + 8 - margin), screen.x + screen.width - size.width - 8 + margin)
        let topCocoa = button.y - gap + margin
        return (x, mainHeight - topCocoa)
    }
}
