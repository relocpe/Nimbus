import AppKit
import Combine
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

// The Nimbus panel: near-black hairline panel under the menu-bar icon,
// dense 32 pt rows, one accent, ⌘K command bar, spring motion.

enum ServiceHealth {
    case off, unknown, checking, ok, bad
}

enum HUDPage: String {
    case main, more, settings, logs, lists, editor, diagnostics

    var depth: Int {
        switch self {
        case .main: return 0
        case .more, .settings: return 1
        case .logs, .lists, .diagnostics: return 2
        case .editor: return 3
        }
    }
}

struct UserEntry: Identifiable, Equatable {
    let file: String
    let value: String
    var id: String { file + "\t" + value }
    var badge: String {
        switch file {
        case UserListIO.bypassDomains, UserListIO.bypassIpset: return "обход"
        default: return "исключение"
        }
    }
    var isBypass: Bool { badge == "обход" }
}

struct TestRow: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let score: String
    let isBest: Bool
}

struct ListInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let badge: String
    let external: Bool
    var lines: Int = 0
}

struct PaletteItem: Identifiable {
    let id: String
    let group: String
    let icon: String
    let title: String
    let keys: [String]
    var checked = false
    var enabled = true
    let run: () -> Void
}

struct EditorCaret: Equatable {
    var line = 1
    var column = 1
}

final class HUDModel: ObservableObject {
    /// Writes only real changes. Every @Published write re-renders the panel, even with the same value,
    /// and the once-a-second refresh used to restart the body mid-animation.
    func update<T: Equatable>(_ key: ReferenceWritableKeyPath<HUDModel, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    @Published var running = false
    @Published var busy = false
    @Published var testing = false
    @Published var cancellingTest = false
    @Published var updating = false
    @Published var strategyName = "—"
    @Published var selectedStrategyID = ""
    @Published var strategies: [Strategy] = []
    @Published var ipsetMode = "none"
    @Published var loginEnabled = false
    @Published var versionTitle = "Версия"
    @Published var appVersion = ""
    @Published var canInstallUpdate = false
    @Published var page: HUDPage = .main {
        didSet { if page != oldValue { forward = page.depth >= oldValue.depth } }
    }
    @Published var forward = true
    @Published var testTitle = "Тест стратегий"
    @Published var testEnabled = true
    @Published var testProgress = ""
    @Published var testRows: [TestRow] = []
    @Published var testBest = ""
    @Published var applyBestEnabled = false
    @Published var discord: ServiceHealth = .unknown
    @Published var youtube: ServiceHealth = .unknown
    @Published var discordMs: Int?
    @Published var youtubeMs: Int?
    @Published var lastProbe: Date?
    @Published var problemSince: Date?
    @Published var engineStarted: Date?
    @Published var networkInterface = ""
    @Published var networkAddress = ""
    @Published var logs = ""
    @Published var logLines: [LogLine] = []
    @Published var logSource = "all"
    @Published var logQuery = ""
    @Published var lists: [ListInfo] = []
    @Published var editorName = ""
    @Published var editorTitle = ""
    @Published var editorText = ""
    @Published var editorOriginal = ""
    @Published var editorCaret = EditorCaret()
    @Published var notice = ""
    @Published var noticeError = false
    /// Only for clients that take over every connection (WARP); any other VPN is a plain note.
    @Published var vpnWarning = ""
    @Published var vpnNote = ""
    @Published var autoPauseVpn = false
    /// "Не трогать адреса": IPs and networks Nimbus never touches, applied to the pf anchor within a couple of seconds.
    @Published var leaveAlone = "" {
        didSet { if leaveAlone != oldValue { leaveAloneChanged(leaveAlone) } }
    }
    @Published var listInput = ""
    @Published var extraHost = ""
    @Published var userEntries: [UserEntry] = []
    @Published var diagnostics: [DiagnosticItem] = []
    @Published var diagnosticText = ""
    @Published var diagnosticsRunning = false
    @Published var diagnosticsElapsed: Double = 0
    @Published var updatingLists = false
    @Published var testIsSmart = false
    @Published var switchIntent: Bool?
    /// True after «Авто» or a test result picked the strategy. A manual choice clears it.
    /// Where Esc returns from Settings: the gear opens it from the main page, the row from «Ещё».
    var settingsReturn: HUDPage = .main
    @Published var paletteOpen = false
    @Published var paletteQuery = ""
    @Published var paletteIndex = 0
    @Published var presented = true
    @Published var openEpoch = 0
    /// True while the panel is shown and not closing; ambient animations run only then.
    @Published var panelActive = false {
        didSet { if panelActive != oldValue { panelActiveChanged(panelActive) } }
    }
    var panelActiveChanged: (Bool) -> Void = { _ in }
    /// Height of the visible panel as SwiftUI laid it out; the window follows it (HUDController).
    var onPanelHeight: (CGFloat) -> Void = { _ in }

    var toggleService: () -> Void = {}
    var selectStrategy: (String) -> Void = { _ in }
    var selectIPSet: (String) -> Void = { _ in }
    var toggleLogin: () -> Void = {}
    var testStrategies: () -> Void = {}
    var applyBest: () -> Void = {}
    var applyTestRow: (String) -> Void = { _ in }
    var openLists: () -> Void = {}
    var openList: (String) -> Void = { _ in }
    var saveList: () -> Void = {}
    var openLogs: () -> Void = {}
    var copyLogs: () -> Void = {}
    var restartService: () -> Void = {}
    var openGitHub: () -> Void = {}
    var installUpdate: () -> Void = {}
    var quit: () -> Void = {}
    var onShown: () -> Void = {}
    var dismissNotice: () -> Void = {}
    var findAndApply: () -> Void = {}
    var updateLists: () -> Void = {}
    var openDiagnostics: () -> Void = {}
    var copyDiagnostics: () -> Void = {}
    var toggleAutoPause: () -> Void = {}
    var leaveAloneChanged: (String) -> Void = { _ in }
    var commitLeaveAlone: () -> Void = {}
    var addBypass: () -> Void = {}
    var addExclude: () -> Void = {}
    var removeUserEntry: (UserEntry) -> Void = { _ in }
    var importListFile: (Bool) -> Void = { _ in }
    var importEditorFile: () -> Void = {}
    var requestClose: () -> Void = {}

    var hasTestPanel: Bool { testing || !testRows.isEmpty || !testBest.isEmpty }
    var hasVpnWarning: Bool { !vpnWarning.isEmpty }
    var testFraction: Double { StrategyOrdering.progressFraction(testProgress) }
    var findTitle: String {
        if testing && testIsSmart {
            return cancellingTest ? "Остановка…" : "Остановить подбор"
        }
        return "Найти и применить"
    }
    var findEnabled: Bool {
        if testing && testIsSmart { return !cancellingTest }
        return !testing && !busy
    }
    var fullTestEnabled: Bool { testing ? (testEnabled && !testIsSmart) : testEnabled }
    var canUpdateLists: Bool { !busy && !testing && !updatingLists }
    var canSubmitList: Bool { !busy && !listInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var editorDirty: Bool { editorText != editorOriginal }
    var editorIsUserList: Bool { editorName.hasSuffix("-user.txt") }
    var switchOn: Bool { switchIntent ?? running }

    var applyBestTitle: String { "Применить лучшую" }

    /// off · checking (starting, testing, probing) · on · problem (a probe failed).
    var phase: MarkState {
        if !running { return busy || switchIntent == true ? .checking : .off }
        if busy || testing { return .checking }
        if discord == .bad || youtube == .bad { return .problem }
        if discord == .checking || youtube == .checking { return .checking }
        return .on
    }

    var failingServices: [String] {
        var out: [String] = []
        if discord == .bad { out.append("Discord") }
        if youtube == .bad { out.append("YouTube") }
        return out
    }

    /// One line, never pre-split: the hero column is 220 pt and every title fits it at 20 pt.
    var heroTitle: String {
        switch phase {
        case .off: return "Обход выключен"
        case .checking:
            if testing { return testIsSmart ? "Подбор стратегии" : "Тест стратегий" }
            return running ? "Проверка сервисов" : "Обход запускается"
        case .on: return "Обход работает"
        case .problem:
            let bad = failingServices
            return bad.count == 1 ? bad[0] + " не отвечает" : "Сервисы не отвечают"
        }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    var heroSubtitle: String {
        switch phase {
        case .off: return "Discord и YouTube могут не открываться"
        case .checking:
            if testing, !testProgress.isEmpty { return testProgress }
            return "Проверяем Discord и YouTube"
        case .on: return "Discord и YouTube открываются"
        case .problem:
            var parts: [String] = []
            if let problemSince { parts.append("С " + Self.clock.string(from: problemSince)) }
            if discord == .ok { parts.append("Discord работает") }
            if youtube == .ok { parts.append("YouTube работает") }
            return parts.isEmpty ? "Discord и YouTube не отвечают" : parts.joined(separator: " · ")
        }
    }

    /// Header status: hidden when off, «ждём первую проверку» before the first probe, «проверяем» during one.
    var probePlaceholder: String? {
        if phase == .off { return "" }
        if !running || lastProbe == nil { return "ждём первую проверку" }
        if discord == .checking || youtube == .checking { return "проверяем" }
        return nil
    }

    var autoTitle: String { testing && testIsSmart ? "Стоп" : "Подобрать" }


    func openSettings() {
        settingsReturn = page == .more ? .more : .main
        page = .settings
    }

    var visibleLogLines: [LogLine] {
        let q = logQuery.trimmingCharacters(in: .whitespaces).lowercased()
        return logLines.filter { line in
            (logSource == "all" || line.source == logSource) && LogParser.matches(line, query: q)
        }
    }

    /// Opens «Ещё» and starts the strategy test only after the page push has finished.
    func openMoreThenTest() {
        guard fullTestEnabled || testing else { return }
        if page == .more {
            testStrategies()
            return
        }
        withAnimation(Motion.smooth) { page = .more }
        let start = testStrategies
        let delay = Motion.reduce ? 0.14 : 0.34
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            start()
        }
    }

    func goBack() {
        switch page {
        case .editor: page = .lists
        case .logs, .lists, .diagnostics: page = .more
        case .settings: page = settingsReturn == .settings ? .main : settingsReturn
        case .more: page = .main
        case .main: break
        }
    }

    func performToggle() {
        guard !busy else { return }
        switchIntent = !running
        toggleService()
    }

    // MARK: command bar

    func paletteItems() -> [PaletteItem] {
        var items: [PaletteItem] = [
            PaletteItem(id: "toggle", group: "Nimbus", icon: "power", title: running ? "Выключить обход" : "Включить обход", keys: ["⌘", "⏎"], enabled: !busy) { [weak self] in self?.performToggle() },
            PaletteItem(id: "find", group: "Nimbus", icon: "bolt", title: testing && testIsSmart ? findTitle : "Подобрать стратегию", keys: ["⌘", "F"], enabled: findEnabled) { [weak self] in self?.findAndApply() },
            PaletteItem(id: "test", group: "Nimbus", icon: "flask", title: testing && !testIsSmart ? testTitle : "Тест стратегий", keys: ["⌘", "T"], enabled: fullTestEnabled) { [weak self] in
                self?.openMoreThenTest()
            },
            PaletteItem(id: "lists-update", group: "Nimbus", icon: "arrow.triangle.2.circlepath", title: updatingLists ? "Обновление списков…" : "Обновить списки", keys: ["⌘", "U"], enabled: canUpdateLists) { [weak self] in self?.updateLists() },
        ]
        if running {
            items.append(PaletteItem(id: "restart", group: "Nimbus", icon: "arrow.clockwise", title: "Перезапустить", keys: ["⌘", "R"], enabled: !busy) { [weak self] in self?.restartService() })
        }
        items += [
            PaletteItem(id: "go-more", group: "Перейти", icon: "ellipsis", title: "Ещё", keys: ["⌘", "E"]) { [weak self] in self?.page = .more },
            PaletteItem(id: "go-settings", group: "Перейти", icon: "gearshape", title: "Настройки", keys: ["⌘", ","]) { [weak self] in self?.openSettings() },
            PaletteItem(id: "go-lists", group: "Перейти", icon: "list.bullet", title: "Списки", keys: ["⌘", "L"]) { [weak self] in self?.openLists() },
            PaletteItem(id: "go-diag", group: "Перейти", icon: "waveform.path.ecg", title: "Диагностика", keys: ["⌘", "D"]) { [weak self] in self?.openDiagnostics() },
            PaletteItem(id: "go-logs", group: "Перейти", icon: "terminal", title: "Логи", keys: ["⌘", "J"]) { [weak self] in self?.openLogs() },
        ]
        for strategy in strategies {
            let id = strategy.id
            items.append(PaletteItem(id: "s:" + id, group: "Стратегия", icon: "arrow.turn.up.right", title: strategy.name, keys: [], checked: id == selectedStrategyID, enabled: !busy) { [weak self] in self?.selectStrategy(id) })
        }
        for preset in SegmentOption.presets {
            let id = preset.id, title = preset.title
            items.append(PaletteItem(id: "p:" + id, group: "Адреса обхода", icon: "square.stack.3d.up", title: "Адреса обхода: \(title)", keys: [], checked: ipsetMode == id, enabled: !busy) { [weak self] in self?.selectIPSet(id) })
        }
        items += [
            PaletteItem(id: "autopause", group: "Параметры", icon: "pause", title: "Автопауза при VPN", keys: [], checked: autoPauseVpn) { [weak self] in self?.toggleAutoPause() },
            PaletteItem(id: "login", group: "Параметры", icon: "rectangle.portrait.and.arrow.right", title: "Открывать при входе", keys: [], checked: loginEnabled) { [weak self] in self?.toggleLogin() },
            PaletteItem(id: "github", group: "Параметры", icon: "arrow.up.right", title: "GitHub", keys: []) { [weak self] in self?.openGitHub() },
            PaletteItem(id: "quit", group: "Параметры", icon: "xmark", title: "Выйти из Nimbus", keys: ["⌘", "Q"]) { [weak self] in self?.quit() },
        ]
        return items
    }

    /// Enabled items matching the query; with an empty query the long tail (presets, settings) is hidden.
    var filteredPalette: [PaletteItem] {
        let q = paletteQuery.trimmingCharacters(in: .whitespaces).lowercased()
        let all = paletteItems().filter(\.enabled)
        if q.isEmpty {
            return all.filter { $0.group != "Адреса обхода" && ($0.group != "Параметры" || $0.id == "quit") }
        }
        return all.filter { $0.title.lowercased().contains(q) || $0.group.lowercased().contains(q) }
    }

    func openPalette() {
        paletteQuery = ""
        paletteIndex = 0
        withAnimation(Motion.smooth) { paletteOpen = true }
    }

    func closePalette() {
        withAnimation(Motion.snappy) { paletteOpen = false }
    }

    func runPalette(_ index: Int? = nil) {
        let items = filteredPalette
        let i = index ?? paletteIndex
        guard items.indices.contains(i) else { return }
        let item = items[i]
        closePalette()
        withAnimation(Motion.smooth) { item.run() }
    }

    // MARK: keyboard

    /// Layout-independent key codes (ANSI positions) so shortcuts also work on the Russian layout.
    private enum Key {
        static let returnKey: UInt16 = 36, enter: UInt16 = 76, escape: UInt16 = 53, down: UInt16 = 125, up: UInt16 = 126
        static let k: UInt16 = 40, f: UInt16 = 3, t: UInt16 = 17, u: UInt16 = 32, r: UInt16 = 15, l: UInt16 = 37
        static let d: UInt16 = 2, j: UInt16 = 38, c: UInt16 = 8, s: UInt16 = 1, q: UInt16 = 12
        static let e: UInt16 = 14, comma: UInt16 = 43
    }

    /// Returns true when the key was consumed by the panel.
    func handleKey(_ event: NSEvent, textSelected: Bool, editingText: Bool) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        let code = event.keyCode
        if paletteOpen {
            let count = filteredPalette.count
            switch code {
            case Key.escape:
                closePalette()
                return true
            case Key.down:
                if count > 0 { paletteIndex = min(count - 1, paletteIndex + 1) }
                return true
            case Key.up:
                paletteIndex = max(0, paletteIndex - 1)
                return true
            case Key.returnKey, Key.enter:
                runPalette()
                return true
            default:
                break
            }
            if cmd && code == Key.k {
                closePalette()
                return true
            }
            return false
        }
        if code == Key.escape {
            if page == .main {
                requestClose()
            } else {
                withAnimation(Motion.smooth) { goBack() }
            }
            return true
        }
        if cmd {
            switch code {
            case Key.k: openPalette()
            case Key.returnKey, Key.enter: performToggle()
            case Key.f: if findEnabled { findAndApply() }
            case Key.t:
                if fullTestEnabled { openMoreThenTest() }
            case Key.u: if canUpdateLists { updateLists() }
            case Key.r:
                if page == .diagnostics {
                    if !diagnosticsRunning { openDiagnostics() }
                } else if running && !busy {
                    restartService()
                }
            case Key.l: openLists()
            case Key.d: openDiagnostics()
            case Key.j: openLogs()
            case Key.q: quit()
            case Key.e: page = .more
            case Key.comma: openSettings()
            case Key.s:
                guard page == .editor else { return false }
                if !busy {
                    saveList()
                    editorOriginal = editorText
                }
            case Key.c:
                guard !textSelected else { return false }
                if page == .logs {
                    copyLogs()
                } else if page == .diagnostics {
                    copyDiagnostics()
                } else {
                    return false
                }
            default:
                return false
            }
            return true
        }
        if code == Key.returnKey || code == Key.enter, page == .main, !editingText, phase == .problem, findEnabled {
            findAndApply()
            return true
        }
        return false
    }
}

final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class HUDController {
    /// Transparent margin around the panel so the SwiftUI shadow is not clipped.
    static let margin: CGFloat = 18

    private let model: HUDModel
    private let panel: HUDPanel
    private let hosting: NSHostingController<NimbusHUDView>
    private var monitor: Any?
    private var localMonitor: Any?
    private var keyMonitor: Any?
    private var menuObservers: [NSObjectProtocol] = []
    private var menuTracking = false
    private var closing = false
    private var subscriptions = Set<AnyCancellable>()
    private weak var statusButton: NSStatusBarButton?
    /// Screen rect of the status item; set by show(relativeTo:) or show(below:) for the screenshot renderer.
    private var anchorRect: NSRect?
    private weak var anchorScreen: NSScreen?
    /// Last panel height reported by SwiftUI (without the shadow margin).
    private(set) var panelHeight: CGFloat = 0
    private var shrinkWork: DispatchWorkItem?
    /// Used before SwiftUI has reported a height.
    static let provisionalHeight: CGFloat = NB.maxPanelHeight

    init(model: HUDModel) {
        self.model = model
        hosting = NSHostingController(rootView: NimbusHUDView(model: model))
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel = HUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: NB.width + 2 * Self.margin, height: 400),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.contentViewController = hosting
        model.requestClose = { [weak self] in self?.close() }
        model.onPanelHeight = { [weak self] height in
            guard let self, height > 1, abs(height - self.panelHeight) > 0.5 else { return }
            self.panelHeight = height
            // reported during a SwiftUI layout pass: resize the window right after it
            DispatchQueue.main.async { self.relayout() }
        }
    }

    /// The window that hosts the panel (for the screenshot renderer).
    var window: NSPanel { panel }

    var isVisible: Bool { panel.isVisible && !closing }

    func toggle(relativeTo button: NSStatusBarButton) {
        if isVisible {
            close()
        } else {
            show(relativeTo: button)
        }
    }

    func show(relativeTo button: NSStatusBarButton) {
        statusButton = button
        if let buttonWindow = button.window {
            anchorRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            anchorScreen = buttonWindow.screen
        }
        present()
        button.highlight(true)
        startMonitors()
    }

    /// Shows the panel under a given screen rect, as if a status item were there (screenshot renderer).
    func show(below rect: NSRect, on screen: NSScreen?) {
        anchorRect = rect
        anchorScreen = screen
        present()
    }

    private func present() {
        let wasVisible = panel.isVisible && !closing
        closing = false
        model.panelActive = true
        model.onShown()
        model.paletteOpen = false
        if !wasVisible {
            // blur-in: content starts slightly small, transparent and blurred, then springs to rest
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                model.presented = false
                model.openEpoch += 1
            }
        }
        // measure the content in a tall window first so nothing is laid out squeezed
        if !wasVisible {
            panel.setContentSize(NSSize(width: NB.width + 2 * Self.margin, height: max(Self.provisionalHeight, panelHeight) + 2 * Self.margin))
            hosting.view.layoutSubtreeIfNeeded()
        }
        relayout(animated: false)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            withAnimation(Motion.panel) { self.model.presented = true }
        }
    }

    func relayout() {
        relayout(animated: true)
    }

    func relayout(animated: Bool) {
        if let button = statusButton, let buttonWindow = button.window {
            anchorRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            anchorScreen = buttonWindow.screen
        }
        guard let anchor = anchorRect else { return }
        let screen = anchorScreen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: anchor.minY)
        let width = NB.width + 2 * Self.margin
        // the panel starts 6 pt under the menu bar; the window adds the transparent shadow margin
        let panelTop = min(anchor.minY, visible.maxY) - 6
        let maxPanelHeight = max(panelTop - visible.minY - 8, 120)
        let wanted = panelHeight > 1 ? min(panelHeight, maxPanelHeight) : min(Self.provisionalHeight, maxPanelHeight)
        var x = anchor.midX - width / 2
        x = min(max(x, visible.minX + 8 - Self.margin), visible.maxX - width + Self.margin - 8)
        let top = panelTop + Self.margin
        let target = NSRect(x: x, y: top - wanted - 2 * Self.margin, width: width, height: wanted + 2 * Self.margin)

        let current = panel.frame
        if panel.isVisible, animated, shrinkWork == nil, abs(current.minX - target.minX) < 0.5,
           abs(current.maxY - target.maxY) < 0.5, abs(current.height - target.height) < 0.5 {
            // already the right size: don't touch the window mid-animation
            return
        }
        shrinkWork?.cancel()
        shrinkWork = nil
        // while visible, let the next Core Animation commit draw the resized window instead of
        // forcing a synchronous redraw in the middle of a SwiftUI transition
        let display = !panel.isVisible || !animated
        if !panel.isVisible || !animated || target.height >= current.height - 0.5 {
            // growing (or first show): resize at once; the panel is top-aligned, so the extra room is transparent
            panel.setFrame(target, display: display)
        } else {
            // shrinking: keep the window until the page transition has played, then cut the empty space
            panel.setFrame(NSRect(x: target.minX, y: top - current.height, width: width, height: current.height), display: false)
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.shrinkWork = nil
                guard self.panel.isVisible else { return }
                self.panel.setFrame(target, display: false)
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (Motion.reduce ? 0.05 : 0.36), execute: work)
        }
    }

    /// The drawn panel inside the window (excludes the shadow margin and any transparent space below).
    private var panelRect: NSRect {
        let frame = panel.frame
        let height = panelHeight > 1 ? min(panelHeight, frame.height - 2 * Self.margin) : frame.height - 2 * Self.margin
        return NSRect(x: frame.minX + Self.margin, y: frame.maxY - Self.margin - height, width: NB.width, height: height)
    }

    func close() {
        guard panel.isVisible, !closing else { return }
        model.panelActive = false
        closing = true
        stopMonitors()
        statusButton?.highlight(false)
        withAnimation(Motion.snappy) {
            model.presented = false
            model.paletteOpen = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Motion.reduce ? 0.12 : 0.2)) { [weak self] in
            guard let self, self.closing else { return }
            self.closing = false
            self.panel.orderOut(nil)
            if !self.model.testing {
                self.model.page = .main
            }
        }
    }

    private func startMonitors() {
        stopMonitors()
        let center = NotificationCenter.default
        menuObservers = [
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                self?.menuTracking = true
            },
            center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                self?.menuTracking = false
            },
        ]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.closeIfOutside(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.closeIfOutside(event)
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.panel.isVisible, event.window === self.panel else { return event }
            let textView = self.panel.firstResponder as? NSTextView
            let selected = (textView?.selectedRange().length ?? 0) > 0
            let editing = textView?.isEditable ?? false
            return self.model.handleKey(event, textSelected: selected, editingText: editing) ? nil : event
        }
    }

    private func stopMonitors() {
        for m in [monitor, localMonitor, keyMonitor] {
            if let m { NSEvent.removeMonitor(m) }
        }
        monitor = nil
        localMonitor = nil
        keyMonitor = nil
        for observer in menuObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        menuObservers = []
        menuTracking = false
    }

    private func closeIfOutside(_ event: NSEvent) {
        guard panel.isVisible, !closing else { return }
        if event.window === panel { return }
        if let button = statusButton, event.window === button.window { return }
        if menuTracking { return }
        if event.window?.level == .popUpMenu { return }
        if let window = event.window, NSApp.windows.contains(where: { $0 === window }) { return }
        let loc = NSEvent.mouseLocation
        if panelRect.contains(loc) { return }
        if let button = statusButton, let window = button.window {
            let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
            if rect.contains(loc) { return }
        }
        close()
    }
}

// MARK: - Root

struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct NimbusHUDView: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        panel
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
                }
            )
            .onPreferenceChange(PanelHeightKey.self) { height in
                model.onPanelHeight(height)
            }
            .scaleEffect(model.presented ? 1 : 0.96, anchor: .top)
            .opacity(model.presented ? 1 : 0)
            .offset(y: model.presented || Motion.reduce ? 0 : -6)
            .padding(HUDController.margin)
            .frame(width: NB.width + 2 * HUDController.margin)
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(\.panelActive, model.panelActive)
    }

    private var panel: some View {
        VStack(spacing: 0) {
            if !model.notice.isEmpty {
                NoticeBanner(model: model)
                    .transition(.textSwap)
            }
            ZStack(alignment: .top) {
                pageContent
                    .id(model.page)
                    .transition(.page(forward: model.forward))
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .id(model.openEpoch)
            .animation(Motion.smooth, value: model.page)
        }
        .frame(width: NB.width)
        .frame(height: model.page == .main ? nil : NB.pageHeight)
        .fixedSize(horizontal: false, vertical: model.page == .main)
        .overlay {
            if model.paletteOpen {
                NB.scrim
                    .contentShape(Rectangle())
                    .onTapGesture { model.closePalette() }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.paletteOpen {
                CommandBar(model: model)
                    .padding(.trailing, 8)
                    .padding(.bottom, NB.footerHeight + 8)
                    .transition(.paletteMorph)
            }
        }
        .animation(Motion.smooth, value: model.paletteOpen)
        .animation(Motion.snappy, value: model.notice)
        .background(
            ZStack {
                PanelMaterial()
                NB.panel
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: NB.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NB.radius, style: .continuous).strokeBorder(NB.edge, lineWidth: 1))
        .background(ShapeShadow(cornerRadius: NB.radius, layers: [
            .init(opacity: 0.28, radius: 16, y: 10),
            .init(opacity: 0.12, radius: 3, y: 1),
        ]))
        .foregroundStyle(NB.t1)
        .font(NB.body)
    }

    @ViewBuilder
    private var pageContent: some View {
        switch model.page {
        case .main:
            MainPage(model: model)
        case .more:
            MorePage(model: model)
        case .settings: SettingsPage(model: model)
        case .logs: LogsPage(model: model)
        case .lists: ListsPage(model: model)
        case .editor: EditorPage(model: model)
        case .diagnostics: DiagnosticsPage(model: model)
        }
    }
}

extension AnyTransition {
    static var paletteMorph: AnyTransition {
        if Motion.reduce { return .opacity }
        return .modifier(active: PaletteMorph(progress: 0), identity: PaletteMorph(progress: 1))
    }
}

private struct PaletteMorph: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(0.97 + 0.03 * progress, anchor: .bottomTrailing)
            .offset(y: 6 * (1 - progress))
            .opacity(progress)
    }
}

// MARK: - Shared chrome

struct PanelFooter<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 10) {
                HStack(spacing: 8) { leading() }
                    .font(NB.small)
                    .foregroundStyle(NB.t2)
                    .lineLimit(1)
                    .layoutPriority(-1)
                Spacer(minLength: 8)
                HStack(spacing: 12) { trailing() }
                    .fixedSize()
            }
            .frame(height: NB.footerHeight - 1.5)
        }
        .padding(.horizontal, 16)
    }
}

struct FooterAction: View {
    let title: String
    var keys: [String] = []
    var primary = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(primary ? NB.keyHint : NB.small)
                    .foregroundStyle(primary ? NB.t1 : NB.t2)
                    .lineLimit(1)
                    .fixedSize()
                if !keys.isEmpty { Keycap(keys: keys) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

struct FooterSeparator: View {
    var body: some View {
        DottedRule(vertical: true).frame(height: 16)
    }
}

struct ActionsFooterButton: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        FooterAction(title: "Действия", keys: ["⌘", "K"]) { model.openPalette() }
    }
}

struct SubHeader<Trailing: View>: View {
    @ObservedObject var model: HUDModel
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(Motion.smooth) { model.goBack() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(NB.t1)
                        .frame(width: 16, height: 16)
                    Text(title)
                        .font(NB.title)
                        .foregroundStyle(NB.t1)
                        .lineLimit(1)
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Назад (esc)")
            Spacer(minLength: 6)
            trailing()
        }
        .frame(height: 24)
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }
}

extension SubHeader where Trailing == EmptyView {
    init(model: HUDModel, title: String) {
        self.init(model: model, title: title) { EmptyView() }
    }
}

struct NoticeBanner: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                RowIcon(name: model.noticeError ? "exclamationmark.triangle" : "checkmark", color: model.noticeError ? NB.err : NB.t1)
                Text(model.notice)
                    .font(NB.small)
                    .foregroundStyle(NB.t1)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 4)
                Button(action: model.dismissNotice) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(NB.t3)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(model.noticeError ? NB.accentSoft : NB.card)
            Hairline()
        }
    }
}

/// 32 pt bordered input with leading icon (search / filter / domain field).
struct PanelInput<Trailing: View>: View {
    let placeholder: String
    @Binding var text: String
    var icon: String? = "magnifyingglass"
    var onSubmit: () -> Void = {}
    /// A pasted block of lines becomes one line of entries ("a.com, b.com"); the add buttons split it again.
    var pasteAsList = false
    @ViewBuilder let trailing: () -> Trailing

    @ViewBuilder private var field: some View {
        let base = TextField("", text: $text, prompt: Text(placeholder).foregroundColor(NB.t3))
            .textFieldStyle(.plain)
            .font(NB.body)
            .foregroundStyle(NB.t1)
            .onSubmit(onSubmit)
        if pasteAsList {
            base.onPasteCommand(of: [UTType.plainText]) { _ in Self.pasteList() }
        } else {
            base
        }
    }

    private static func pasteList() {
        guard let pasted = NSPasteboard.general.string(forType: .string),
              let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        let multiline = pasted.rangeOfCharacter(from: .newlines) != nil
        let insert = multiline ? ListImport.tokens(pasted).joined(separator: ", ") : pasted
        editor.insertText(insert, replacementRange: editor.selectedRange())
    }

    var body: some View {
        HStack(spacing: 8) {
            if let icon {
                RowIcon(name: icon, color: NB.t3)
            }
            field
            trailing()
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .overlay(RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous).strokeBorder(NB.border, lineWidth: 1))
    }
}

extension PanelInput where Trailing == EmptyView {
    init(placeholder: String, text: Binding<String>, icon: String? = "magnifyingglass", onSubmit: @escaping () -> Void = {}, pasteAsList: Bool = false) {
        self.init(placeholder: placeholder, text: text, icon: icon, onSubmit: onSubmit, pasteAsList: pasteAsList) { EmptyView() }
    }
}

struct Tag: View {
    let text: String
    var accent = false

    var body: some View {
        Text(text)
            .font(NB.keyHint)
            .foregroundStyle(accent ? NB.t1 : NB.t2)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .background(accent ? NB.accentSoft : NB.sel, in: Capsule())
    }
}

struct PanelButton: View {
    let title: String
    var primary = false
    var height: CGFloat = 28
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(NB.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(primary ? NB.onAccent : NB.t1)
                .padding(.horizontal, 10)
                .frame(height: height)
                .background {
                    let shape = RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous)
                    if primary {
                        shape.fill(NB.accentFill)
                    } else {
                        shape.fill(NB.panel).overlay(shape.strokeBorder(NB.border, lineWidth: 1))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

struct SegmentOption: Identifiable {
    let id: String
    let title: String

    static let presets = [
        SegmentOption(id: "loaded", title: "Стандартные"),
        SegmentOption(id: "any", title: "Все"),
        SegmentOption(id: "none", title: "Только списки"),
    ]
}

/// Plain clickable row: icon, title, trailing accessory.
struct ActionRow<Trailing: View>: View {
    let icon: String
    let title: String
    var iconColor: Color = NB.t2
    var titleColor: Color = NB.t1
    var enabled = true
    var selected = false
    let action: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        Button(action: action) {
            RowIcon(name: icon, color: iconColor)
            Text(title).foregroundStyle(titleColor).lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 8) { trailing() }
        }
        .buttonStyle(RowButtonStyle(selected: selected))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

extension ActionRow where Trailing == EmptyView {
    init(icon: String, title: String, iconColor: Color = NB.t2, titleColor: Color = NB.t1, enabled: Bool = true, selected: Bool = false, action: @escaping () -> Void) {
        self.init(icon: icon, title: title, iconColor: iconColor, titleColor: titleColor, enabled: enabled, selected: selected, action: action) { EmptyView() }
    }
}

struct MetaText: View {
    let text: String
    var body: some View {
        Text(text).font(NB.caption).foregroundStyle(NB.t3).monospacedDigit().lineLimit(1)
    }
}

// MARK: - Главная

struct RunningText: View {
    let started: Date?
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        if panelActive, let started {
            TimelineView(.periodic(from: started, by: 60)) { context in
                text(now: context.date)
            }
        } else {
            text(now: Date())
        }
    }

    private func text(now: Date) -> some View {
        Text(started.map { "Работает " + EngineClock.words(now.timeIntervalSince($0)) } ?? "Работает")
            .font(NB.caption)
            .foregroundStyle(NB.t2)
            .monospacedDigit()
            .lineLimit(1)
    }
}

struct SinceText: View {
    let date: Date?
    let placeholder: String?
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        if panelActive && placeholder == nil && date != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                text(now: context.date)
            }
        } else {
            text(now: Date())
        }
    }

    private func text(now: Date) -> some View {
        Text(label(now: now))
            .font(NB.caption)
            .foregroundStyle(NB.t3)
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func label(now: Date) -> String {
        if let placeholder { return placeholder }
        guard let date else { return "" }
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "проверено \(s) с назад" }
        return "проверено \(s / 60) мин назад"
    }
}

struct MainPage: View {
    @ObservedObject var model: HUDModel
    @State private var contentHeight: CGFloat = 0

    /// Header 16 + 24 + 12 sits above the scrolling part; the rest hugs its content up to the 520 pt cap.
    private static let headerBlock: CGFloat = 16 + 24 + 12

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, NB.padding)
                .padding(.top, NB.padding)
                .padding(.bottom, model.canInstallUpdate || model.updating ? 8 : 12)
                .reveal(0)
            if model.canInstallUpdate || model.updating {
                Button(action: model.installUpdate) {
                    HStack(spacing: 8) {
                        Text(model.updating ? "Установка…" : model.versionTitle)
                            .font(NB.label)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        if model.updating {
                            ArcSpinner()
                        } else {
                            Tag(text: "Установить", accent: true)
                        }
                    }
                    .foregroundStyle(NB.t1)
                    .padding(.horizontal, NB.cardPadding)
                    .frame(height: 36)
                    .frame(maxWidth: .infinity)
                    .background(NB.card, in: RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!model.canInstallUpdate || model.updating)
                .padding(.horizontal, NB.padding)
                .padding(.bottom, 12)
            }
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    hero.reveal(1)
                    toggle.padding(.top, 16).reveal(2)
                    services.padding(.top, 8).reveal(3)
                    strategy.padding(.top, 8).reveal(4)
                }
                .frame(width: NB.column)
                .padding(.horizontal, NB.padding)
                .padding(.bottom, NB.padding)
                .background(GeometryReader { geo in
                    Color.clear.preference(key: MainContentHeightKey.self, value: geo.size.height)
                })
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(contentHeight > NB.maxPanelHeight - Self.headerBlock ? .automatic : .never)
            .frame(height: contentHeight > 0 ? min(contentHeight, NB.maxPanelHeight - Self.headerBlock) : nil)
            .onPreferenceChange(MainContentHeightKey.self) { contentHeight = $0 }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            CapLabel("Nimbus")
            Spacer(minLength: 8)
            SinceText(date: model.lastProbe, placeholder: model.probePlaceholder)
                .padding(.trailing, 4)
            HeaderIcon(symbol: "ellipsis", help: "Ещё (⌘E)", label: "Ещё") {
                withAnimation(Motion.smooth) { model.page = .more }
            }
        }
        .frame(height: 24)
    }

    private var heroKey: String { model.heroTitle + "|" + model.heroSubtitle }

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            DotMarkView(state: model.phase, openEpoch: model.openEpoch)
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.heroTitle)
                        .font(NB.display)
                        .foregroundStyle(NB.t1)
                        .lineLimit(1)
                        .frame(height: 26, alignment: .leading)
                        .help(model.heroTitle)
                    Text(model.heroSubtitle)
                        .font(NB.body)
                        .foregroundStyle(NB.t2)
                        .lineLimit(2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(model.heroSubtitle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(heroKey)
                .transition(.textSwap)
            }
            .animation(Motion.snappy, value: heroKey)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var toggle: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Обход").font(NB.title).foregroundStyle(NB.t1).lineLimit(1).frame(height: 20)
                if model.running {
                    RunningText(started: model.engineStarted)
                } else if model.phase == .checking {
                    Text("Запускается…").font(NB.caption).foregroundStyle(NB.t2).lineLimit(1)
                }
            }
            .frame(minWidth: 120, alignment: .leading)
            Spacer(minLength: 0)
            KeyHint(text: "⌘↩")
            NimbusSwitch(isOn: model.switchOn, enabled: !model.busy, action: model.performToggle)
                .help(model.running ? "Выключить (⌘↩)" : "Включить (⌘↩)")
        }
        .padding(.horizontal, NB.cardPadding)
        .frame(height: 56)
        .background(NB.card, in: RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
    }

    private var services: some View {
        VStack(spacing: 0) {
            ServiceRow(name: "Discord", health: model.discord, ms: model.discordMs)
            NB.divider.frame(height: 1).padding(.leading, 26).padding(.trailing, -NB.cardPadding)
            ServiceRow(name: "YouTube", health: model.youtube, ms: model.youtubeMs)
        }
        .padding(.horizontal, NB.cardPadding)
        .background(NB.card, in: RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
    }

    private var strategy: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text("Стратегия").font(NB.caption).foregroundStyle(NB.t2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(NB.t2)
                    .frame(width: 12, height: 12)
                Spacer(minLength: 8)
            }
            .frame(height: 28)
            Text(model.strategyName)
                .font(NB.title)
                .foregroundStyle(NB.t1)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 240, alignment: .leading)
                .frame(height: 20)
                .help(model.strategyName)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, NB.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NB.card, in: RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
        // the whole card except the button opens the strategy menu
        .overlay { StrategyMenu(model: model).help("Выбрать стратегию") }
        .overlay(alignment: .topTrailing) {
            PickButton(title: model.autoTitle, hint: "⌘F", accent: model.phase == .problem, enabled: model.findEnabled, action: model.findAndApply)
                .help("Подобрать стратегию (⌘F)")
                .padding(.top, 12)
                .padding(.trailing, NB.cardPadding)
        }
    }
}

struct MainContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 24×24 header button with a 16 pt symbol, no frame.
struct HeaderIcon: View {
    let symbol: String
    let help: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(NB.t2)
                .frame(width: 16, height: 16)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// One 40 pt row of the services card: glyph box 16, gap 10, name, value on the right.
struct ServiceRow: View {
    let name: String
    let health: ServiceHealth
    let ms: Int?

    private var value: String {
        switch health {
        case .ok: return ms.map { "\($0) мс" } ?? "—"
        case .bad: return "нет ответа"
        case .off: return "не измеряется"
        case .checking, .unknown: return "проверка"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            StateShape(health: health)
            Text(name).font(NB.body).foregroundStyle(NB.t1).lineLimit(1)
            Spacer(minLength: 8)
            valueText
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .contentTransition(Motion.reduce ? .opacity : .numericText())
                .animation(Motion.smooth, value: value)
        }
        .frame(height: 40)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var valueText: some View {
        switch health {
        case .ok: Text(value).font(NB.bodyStrong).foregroundStyle(NB.t1)
        case .bad: Text(value).font(NB.label).foregroundStyle(NB.warn)
        case .off: Text(value).font(NB.body).foregroundStyle(NB.t3)
        case .checking, .unknown: Text(value).font(NB.body).foregroundStyle(NB.t2)
        }
    }
}

/// Action button, 130×36: 16 pt icon, 8 gap, 13/500 label; card fill, radius 8.
struct ActionTile: View {
    let icon: String
    let title: String
    var help = ""
    var busy = false
    var enabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Group {
                    if busy {
                        ArcSpinner()
                    } else {
                        Image(systemName: icon).font(.system(size: 14, weight: .regular))
                    }
                }
                .frame(width: 16, height: 16)
                Text(title).font(NB.label).lineLimit(1).fixedSize()
            }
            .foregroundStyle(NB.t1)
            .padding(.horizontal, 10)
            .frame(width: 130, height: 36)
            .background(hovering ? NB.hover : NB.card, in: RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(!enabled)
        .opacity(enabled || busy ? 1 : 0.45)
        .help(help)
    }
}

// MARK: - Ещё

struct MorePage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 0) {
            SubHeader(model: model, title: "Ещё")
            PageScroll {
                VStack(spacing: 0) {
                    MoreRow(icon: "flask", title: "Тест стратегий", detail: "Сравнить по задержке",
                            enabled: model.fullTestEnabled, action: model.testStrategies)
                        .reveal(0)
                    if model.hasTestPanel {
                        TestPanel(model: model)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    } else if !model.testing {
                        CapsuleField(placeholder: "Доп. домен для проверки", text: $model.extraHost)
                            .padding(.bottom, 8)
                    }
                    Hairline()
                    MoreRow(icon: "list.bullet", title: "Списки", detail: "Какие сайты идут через обход", action: model.openLists)
                        .reveal(1)
                    Hairline()
                    MoreRow(icon: "waveform.path.ecg", title: "Диагностика", detail: "Проверить сеть и службы", action: model.openDiagnostics)
                        .reveal(2)
                    Hairline()
                    VStack(spacing: 0) {
                        ActionRow(icon: "arrow.triangle.2.circlepath", title: model.updatingLists ? "Обновление списков…" : "Обновить списки",
                                  enabled: model.canUpdateLists, action: model.updateLists) {
                            if model.updatingLists { ArcSpinner() }
                        }
                        if model.running {
                            ActionRow(icon: "power", title: "Перезапустить", enabled: !model.busy, action: model.restartService)
                        }
                        ActionRow(icon: "terminal", title: "Логи", action: model.openLogs)
                        ActionRow(icon: "gearshape", title: "Настройки", action: { model.openSettings() })
                    }
                    .padding(.vertical, 6)
                    .reveal(3)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .animation(Motion.smooth, value: model.hasTestPanel)
            }
        }
    }
}

struct MoreRow: View {
    let icon: String
    let title: String
    let detail: String
    var enabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(NB.t1)
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NB.label).foregroundStyle(NB.t1).lineLimit(1)
                    Text(detail).font(NB.caption).foregroundStyle(NB.t2).lineLimit(1)
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? NB.hover : Color.clear))
            .padding(.horizontal, -10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.08), value: hovering)
    }
}

struct StrategyMenu: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        Menu {
            ForEach(model.strategies, id: \.id) { strategy in
                Button {
                    model.selectStrategy(strategy.id)
                } label: {
                    if strategy.id == model.selectedStrategyID {
                        Label(strategy.name, systemImage: "checkmark")
                    } else {
                        Text(strategy.name)
                    }
                }
            }
        } label: { Color.clear }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .opacity(0.02)
        .disabled(model.busy)
    }
}

/// One service: the name, the latest sample, and a thin bar. 300 ms fills the track.
struct SettingsPage: View {
    @ObservedObject var model: HUDModel

    private var vpnLine: String {
        if model.hasVpnWarning { return model.vpnWarning }
        return model.vpnNote.isEmpty ? "VPN не обнаружен" : model.vpnNote
    }

    var body: some View {
        VStack(spacing: 0) {
            SubHeader(model: model, title: "Настройки") {
                if !model.appVersion.isEmpty {
                    Text(model.appVersion)
                        .font(NB.caption)
                        .foregroundStyle(NB.t3)
                        .lineLimit(1)
                }
            }
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    CapLabel("Обход").padding(.top, 4).reveal(0)
                    VStack(spacing: 0) {
                        SettingsRow(stacked: true) {
                            Text("Адреса обхода")
                            ChipPicker(options: SegmentOption.presets, selection: model.ipsetMode, enabled: !model.busy, select: model.selectIPSet)
                            if model.ipsetMode == "any" {
                                Text("Банки и Госуслуги могут не открыться")
                                    .font(NB.caption)
                                    .foregroundStyle(NB.t2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Hairline()
                        SettingsRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Автопауза при VPN")
                                Text(vpnLine)
                                    .font(NB.caption)
                                    .foregroundStyle(model.hasVpnWarning ? NB.warn : NB.t2)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .help(vpnLine)
                            Spacer(minLength: 8)
                            NimbusSwitch(isOn: model.autoPauseVpn, action: model.toggleAutoPause)
                        }
                        Hairline()
                        SettingsRow {
                            Text("Не трогать").fixedSize()
                            CapsuleField(placeholder: "IP или сеть через запятую", text: $model.leaveAlone, onSubmit: model.commitLeaveAlone)
                                .help("Например 203.0.113.7, 203.0.113.0/24")
                        }
                    }
                    .reveal(1)
                    CapLabel("Приложение").padding(.top, 4).reveal(2)
                    VStack(spacing: 0) {
                        SettingsRow {
                            Text("Открывать при входе")
                            Spacer(minLength: 8)
                            NimbusSwitch(isOn: model.loginEnabled, action: model.toggleLogin)
                        }
                        if model.canInstallUpdate || model.updating {
                            Hairline()
                            Button(action: model.installUpdate) {
                                SettingsRow {
                                    Text(model.updating ? "Установка…" : model.versionTitle).lineLimit(1).truncationMode(.tail)
                                    Spacer(minLength: 8)
                                    if model.updating { ArcSpinner() } else { Tag(text: "Установить", accent: true) }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!model.canInstallUpdate || model.updating)
                        }
                        Hairline()
                        SettingsRow {
                            Button(action: model.openGitHub) {
                                HStack(spacing: 8) {
                                    Text("GitHub")
                                    Spacer(minLength: 8)
                                    Image(systemName: "arrow.up.right").font(NB.keyHint)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Spacer().frame(width: 16)
                            Button(action: model.quit) {
                                HStack(spacing: 6) {
                                    Text("Выйти").foregroundStyle(NB.t2)
                                    KeyHint(text: "⌘Q")
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Выйти из Nimbus (⌘Q)")
                        }
                    }
                    .reveal(3)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
        }
    }
}

struct SettingsRow<Content: View>: View {
    var stacked = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 8) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 12) { content() }
            }
        }
        .font(NB.body)
        .foregroundStyle(NB.t1)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
    }
}

struct CapsuleField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundColor(NB.t3))
            .textFieldStyle(.plain)
            .font(NB.caption)
            .foregroundStyle(NB.t1)
            .onSubmit(onSubmit)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .overlay(RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous).strokeBorder(NB.border, lineWidth: 1))
    }
}

struct TestPanel: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.testProgress.isEmpty {
                HStack(spacing: 8) {
                    if model.testing { ArcSpinner() }
                    Text(model.testProgress)
                        .font(NB.caption)
                        .foregroundStyle(NB.t2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
            }
            if model.testing {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(NB.line2)
                        Capsule().fill(NB.accent)
                            .frame(width: max(4, geo.size.width * model.testFraction))
                    }
                }
                .frame(height: 2)
                .animation(Motion.smooth, value: model.testFraction)
            }
            if !model.testRows.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.testRows.enumerated()), id: \.element.id) { index, row in
                            Button {
                                model.applyTestRow(row.name)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(row.name)
                                        .font(NB.caption)
                                        .foregroundStyle(row.isBest ? NB.t1 : NB.t2)
                                        .lineLimit(1)
                                    Spacer(minLength: 6)
                                    RollingText(text: row.score, font: row.isBest ? NB.caption.weight(.semibold) : NB.caption, color: row.isBest ? NB.t1 : NB.t2)
                                    if row.isBest {
                                        Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(NB.accent)
                                    }
                                }
                                .frame(height: 22)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(model.testing || model.busy)
                            .reveal(index)
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
            if !model.testBest.isEmpty {
                Text(model.testBest)
                    .font(NB.keyHint)
                    .foregroundStyle(NB.t1)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.applyBestEnabled {
                PanelButton(title: model.applyBestTitle, primary: true, height: 28, enabled: !model.busy, action: model.applyBest)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NB.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Логи

struct LogsPage: View {
    @ObservedObject var model: HUDModel
    @FocusState private var filterFocused: Bool

    var body: some View {
        let lines = model.visibleLogLines
        VStack(spacing: 0) {
            SubHeader(model: model, title: "Логи") {
                ChipPicker(options: [
                    SegmentOption(id: "all", title: "Все"),
                    SegmentOption(id: "nimbus", title: "Nimbus"),
                    SegmentOption(id: "engine", title: "Движок"),
                ], selection: model.logSource, compact: true) { model.logSource = $0 }
            }
            PanelInput(placeholder: "Фильтр", text: $model.logQuery, icon: "line.3.horizontal.decrease")
            .help("level:wrn+ оставит только предупреждения и ошибки")
            .focused($filterFocused)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .reveal(0)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if lines.isEmpty {
                            Text(model.logLines.isEmpty ? "Лог пуст" : "Нет совпадений")
                                .font(NB.small)
                                .foregroundStyle(NB.t3)
                                .padding(.horizontal, 16)
                                .frame(height: 24)
                        }
                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            LogRow(line: line, query: model.logQuery)
                                .id(line.id)
                                .reveal(max(0, index - max(0, lines.count - 18)))
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.top, 2)
                    .padding(.bottom, 10)
                    .textSelection(.enabled)
                }
                .frame(maxHeight: .infinity)
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: lines.count) { _, _ in
                    withAnimation(Motion.smooth) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            PanelFooter {
                Text("\(LogParser.groupThousands(lines.count)) строк").monospacedDigit()
            } trailing: {
                FooterAction(title: "Копировать", primary: true, action: model.copyLogs)
                    .help("Копировать (⌘C)")
                FooterSeparator()
                ActionsFooterButton(model: model)
            }
        }
        .background {
            // "/" focuses the filter
            Button("") { filterFocused = true }
                .keyboardShortcut("/", modifiers: [])
                .disabled(filterFocused)
                .opacity(0)
        }
    }
}

struct LogRow: View {
    let line: LogLine
    var query = ""

    private var levelColor: Color {
        switch line.level {
        case "WRN": return NB.warn
        case "ERR": return NB.err
        default: return NB.t3
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(line.time).foregroundStyle(NB.t3).frame(width: 58, alignment: .leading)
            Text(line.level).foregroundStyle(levelColor).frame(width: 22, alignment: .leading)
            Text(line.source).foregroundStyle(NB.t2).frame(width: 44, alignment: .leading)
            Text(line.text)
                .foregroundStyle(line.level == "INF" ? NB.t1 : levelColor)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .font(NB.mono(11))
        .frame(height: 19)
        .padding(.horizontal, 16)
        .help(line.text)
    }
}

// MARK: - Списки

struct ListsPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 0) {
            SubHeader(model: model, title: "Списки")
            PageScroll {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        PanelInput(placeholder: "домен или IP", text: $model.listInput, icon: nil, onSubmit: {
                            if model.canSubmitList { model.addBypass() }
                        }, pasteAsList: true)
                        PanelButton(title: "Обход", primary: true, height: 32, enabled: model.canSubmitList, action: model.addBypass)
                        PanelButton(title: "Исключить", height: 32, enabled: model.canSubmitList, action: model.addExclude)
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .reveal(0)

                    Menu {
                        Button("В обход") { model.importListFile(false) }
                        Button("В исключения") { model.importListFile(true) }
                    } label: {
                        Text("Выбрать файл…").font(NB.small).foregroundStyle(NB.t2)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(model.busy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 8)
                    .reveal(0)

                    if !model.userEntries.isEmpty {
                        SectionLabel(title: "Мои домены", trailing: "\(model.userEntries.count)").reveal(1)
                        ForEach(Array(model.userEntries.enumerated()), id: \.element.id) { index, entry in
                            RowChrome {
                                Text(entry.value).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 8)
                                Tag(text: entry.badge, accent: entry.isBypass)
                                Button {
                                    withAnimation(Motion.smooth) { model.removeUserEntry(entry) }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(NB.t3)
                                        .frame(width: 16, height: 16)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(model.busy)
                                .help("Удалить")
                            }
                            .transition(.textSwap)
                            .reveal(2 + index)
                        }
                    }

                    SectionLabel(title: "Списки").reveal(2 + model.userEntries.count)
                    ForEach(Array(model.lists.enumerated()), id: \.element.id) { index, item in
                        Button {
                            model.openList(item.id)
                        } label: {
                            RowIcon(name: item.external ? "arrow.up.right.square" : "doc")
                            Text(item.title).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            if !item.badge.isEmpty { MetaText(text: item.badge) }
                            RollingText(text: LogParser.groupThousands(item.lines), color: NB.t2)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(NB.t3)
                        }
                        .buttonStyle(RowButtonStyle())
                        .help(item.detail)
                        .reveal(3 + model.userEntries.count + index)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .animation(Motion.smooth, value: model.userEntries)
            }
            PanelFooter {
                Text("\(LogParser.groupThousands(model.lists.reduce(0) { $0 + $1.lines })) записей").monospacedDigit()
            } trailing: {
                ActionsFooterButton(model: model)
            }
        }
    }
}

// MARK: - Редактор

struct EditorPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 0) {
            SubHeader(model: model, title: model.editorName.isEmpty ? model.editorTitle : model.editorName) {
                if model.editorDirty {
                    HStack(spacing: 6) {
                        Circle().fill(NB.accent).frame(width: 6, height: 6)
                        Text("изменён").font(NB.small).foregroundStyle(NB.t2)
                    }
                    .transition(.textSwap)
                }
            }
            .animation(Motion.snappy, value: model.editorDirty)
            LineNumberedEditor(text: $model.editorText, caret: $model.editorCaret)
                .frame(maxHeight: .infinity)
                .reveal(0)
            PanelFooter {
                if model.editorIsUserList {
                    FooterAction(title: "Выбрать файл…", enabled: !model.busy) { model.importEditorFile() }
                } else {
                    Text("Строка \(model.editorCaret.line), столбец \(model.editorCaret.column)").monospacedDigit()
                }
            } trailing: {
                FooterAction(title: "Отмена") {
                    model.editorText = model.editorOriginal
                    withAnimation(Motion.smooth) { model.goBack() }
                }
                FooterSeparator()
                FooterAction(title: "Сохранить", primary: true, enabled: !model.busy && model.editorDirty) {
                    model.saveList()
                    model.editorOriginal = model.editorText
                }
            }
        }
    }
}

/// NSTextView with a gutter: mono 12, dimmed comments and TLDs, current line highlight, caret reporting.
struct LineNumberedEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var caret: EditorCaret

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = NSColor.nimbus(light: NSColor(hex: 0x0D0D0D), dark: NSColor(hex: 0xF4F4F4))
        textView.insertionPointColor = NSColor.nimbus(light: NSColor(hex: 0xD3101E), dark: NSColor(hex: 0xFF3B2F))
        textView.textContainerInset = NSSize(width: 4, height: 8)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 20
        paragraph.maximumLineHeight = 20
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes[.paragraphStyle] = paragraph
        textView.string = text
        let ruler = LineNumberRuler(textView: textView)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        context.coordinator.restyle(textView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
            context.coordinator.restyle(textView)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LineNumberedEditor

        init(_ parent: LineNumberedEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            restyle(textView)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let location = textView.selectedRange().location
            let prefix = (textView.string as NSString).substring(to: min(location, (textView.string as NSString).length))
            let lines = prefix.components(separatedBy: "\n")
            let caret = EditorCaret(line: lines.count, column: (lines.last?.count ?? 0) + 1)
            if caret != parent.caret {
                DispatchQueue.main.async { self.parent.caret = caret }
            }
            textView.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }

        /// Comments go tertiary, the trailing TLD secondary, everything else primary.
        func restyle(_ textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let string = storage.string as NSString
            let t1 = NSColor.nimbus(light: NSColor(hex: 0x0D0D0D), dark: NSColor(hex: 0xF4F4F4))
            let t2 = NSColor.nimbus(light: NSColor(hex: 0x4E4E4D), dark: NSColor(hex: 0xAFAFAF))
            let t3 = NSColor.nimbus(light: NSColor(hex: 0x626261), dark: NSColor(hex: 0x949494))
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: t1, range: NSRange(location: 0, length: string.length))
            string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byLines, .substringNotRequired]) { _, range, _, _ in
                let line = string.substring(with: range)
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#") {
                    storage.addAttribute(.foregroundColor, value: t3, range: range)
                } else if let dot = line.range(of: ".", options: .backwards) {
                    let tld = NSRange(dot, in: line)
                    if tld.location != NSNotFound, line[dot.upperBound...].allSatisfy(\.isLetter), !line[dot.upperBound...].isEmpty {
                        storage.addAttribute(.foregroundColor, value: t2, range: NSRange(location: range.location + tld.location, length: range.length - tld.location))
                    }
                }
            }
            storage.endEditing()
            textView.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }
    }
}

final class LineNumberRuler: NSRulerView {
    private weak var textView: NSTextView?

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSView.boundsDidChangeNotification, object: textView.enclosingScrollView?.contentView)
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func refresh() { needsDisplay = true }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        let string = textView.string as NSString
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let t2 = NSColor.nimbus(light: NSColor(hex: 0x4E4E4D), dark: NSColor(hex: 0xAFAFAF))
        let t3 = NSColor.nimbus(light: NSColor(hex: 0x626261), dark: NSColor(hex: 0x949494))
        let caretLocation = textView.selectedRange().location
        let visible = textView.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let chars = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var lineNumber = 1
        if chars.location > 0 {
            lineNumber += string.substring(to: chars.location).filter { $0 == "\n" }.count
        }
        var index = chars.location
        let inset = textView.textContainerInset.height
        let relative = convert(NSPoint.zero, from: textView)
        while index <= NSMaxRange(chars) {
            let lineRange = string.lineRange(for: NSRange(location: min(index, max(0, string.length - 1)), length: 0))
            let glyphRange = layout.glyphRange(forCharacterRange: NSRange(location: lineRange.location, length: 0), actualCharacterRange: nil)
            var lineRect = layout.lineFragmentRect(forGlyphAt: min(glyphRange.location, max(0, layout.numberOfGlyphs - 1)), effectiveRange: nil)
            if string.length == 0 { lineRect = NSRect(x: 0, y: 0, width: 0, height: 20) }
            let current = caretLocation >= lineRange.location && (caretLocation < NSMaxRange(lineRange) || NSMaxRange(lineRange) == string.length)
            let label = "\(lineNumber)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: current ? t2 : t3]
            let size = label.size(withAttributes: attrs)
            let y = relative.y + lineRect.minY + inset + (lineRect.height - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - 12 - size.width, y: y), withAttributes: attrs)
            lineNumber += 1
            let next = NSMaxRange(lineRange)
            if next <= index || next > string.length || lineRange.length == 0 { break }
            index = next
            if index == string.length { break }
        }
    }
}

// MARK: - Диагностика

struct DiagnosticsPage: View {
    @ObservedObject var model: HUDModel

    private var okCount: Int { model.diagnostics.filter { !$0.isFail && !$0.isWarn }.count }
    private var warnCount: Int { model.diagnostics.filter(\.isWarn).count }
    private var failCount: Int { model.diagnostics.filter(\.isFail).count }
    private static let skeletonWidths: [CGFloat] = [96, 84, 52, 70, 76, 60]

    var body: some View {
        VStack(spacing: 0) {
            SubHeader(model: model, title: "Диагностика") {
                HStack(spacing: 8) {
                    if !model.diagnosticsRunning, model.diagnosticsElapsed > 0 {
                        Text(String(format: "%.1f с", model.diagnosticsElapsed).replacingOccurrences(of: ".", with: ","))
                            .font(NB.caption)
                            .foregroundStyle(NB.t3)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    PanelButton(title: "Повторить", height: 24, enabled: !model.diagnosticsRunning, action: model.openDiagnostics)
                }
            }
            PageScroll {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        counter(okCount, "в норме", NB.t1)
                        counter(warnCount, "внимание", NB.warn)
                        counter(failCount, "ошибка", NB.err)
                        Spacer(minLength: 8)
                        if model.diagnosticsRunning {
                            ArcSpinner()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    .reveal(0)

                    if model.diagnosticsRunning && model.diagnostics.isEmpty {
                        ForEach(0..<6, id: \.self) { i in
                            SkeletonRow(width: Self.skeletonWidths[i]).reveal(1 + i)
                        }
                    } else {
                        VStack(spacing: 2) {
                            ForEach(Array(model.diagnostics.enumerated()), id: \.element.id) { index, item in
                                DiagnosticRow(item: item, index: index, epoch: model.openEpoch)
                            }
                        }
                    }
                    if !model.diagnosticText.isEmpty && model.diagnostics.isEmpty && !model.diagnosticsRunning {
                        Text(model.diagnosticText)
                            .font(NB.small)
                            .foregroundStyle(NB.t2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.bottom, 8)
                .animation(Motion.smooth, value: model.diagnosticsRunning)
            }
            PanelFooter {
                Text(SystemInfo.summary)
            } trailing: {
                FooterAction(title: "Скопировать отчёт", primary: true, enabled: !model.diagnosticText.isEmpty, action: model.copyDiagnostics)
                    .help("Скопировать отчёт (⌘C)")
            }
        }
    }

    private func counter(_ value: Int, _ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            RollingText(text: model.diagnosticsRunning && model.diagnostics.isEmpty ? "–" : "\(value)", font: NB.caption, color: NB.t1)
            Text(title).font(NB.small).foregroundStyle(NB.t2).lineLimit(1)
        }
        .fixedSize()
    }
}

struct SkeletonRow: View {
    let width: CGFloat
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        if panelActive && !Motion.reduce {
            PulsingSkeletonRow(width: width)
        } else {
            SkeletonRowContent(width: width)
        }
    }
}

private struct PulsingSkeletonRow: View {
    let width: CGFloat
    @State private var dim = false

    var body: some View {
        SkeletonRowContent(width: width, dim: dim)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

private struct SkeletonRowContent: View {
    let width: CGFloat
    var dim = false

    var body: some View {
        HStack(spacing: 10) {
            ArcSpinner()
            RoundedRectangle(cornerRadius: 3).fill(NB.line2).frame(width: width, height: 8)
            Spacer()
            RoundedRectangle(cornerRadius: 3).fill(NB.line).frame(width: 64, height: 8)
        }
        .opacity(dim ? 0.55 : 1)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .padding(.horizontal, 6)
    }
}

/// Each check starts as a spinner and resolves into its icon, one after another.
struct DiagnosticRow: View {
    let item: DiagnosticItem
    let index: Int
    let epoch: Int
    @State private var resolved = false

    private var color: Color { item.isFail ? NB.err : item.isWarn ? NB.warn : NB.t1 }
    private var icon: String { item.isFail ? "xmark.circle" : item.isWarn ? "exclamationmark.triangle" : "checkmark" }

    /// Short healthy values stay on the name line. Failures, warnings, and long text wrap underneath.
    private var parts: (inline: String, body: String) {
        let pieces = item.detail.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        let first = pieces.first ?? ""
        let last = pieces.last ?? first
        let shortOk = !item.isFail && !item.isWarn && pieces.count == 1 && first.count <= 16
        if shortOk { return (first, "") }
        return ("", last)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                ZStack {
                    if resolved {
                        RowIcon(name: icon, color: color)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    } else {
                        ArcSpinner().transition(.opacity)
                    }
                }
                .frame(width: 16, height: 16)
                Text(item.name).font(NB.body).lineLimit(1)
                Spacer(minLength: 8)
                if !parts.inline.isEmpty {
                    Text(parts.inline)
                        .font(NB.small)
                        .foregroundStyle(NB.t2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            if !parts.body.isEmpty {
                Text(parts.body)
                    .font(NB.small)
                    .foregroundStyle(NB.t2)
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.leading, 26)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(item.isFail || item.isWarn ? NB.card : Color.clear)
        )
        .padding(.horizontal, 6)
        .reveal(index + 1)
        .help(item.detail)
        .onAppear {
            guard !resolved else { return }
            if Motion.reduce {
                resolved = true
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 + Double(index) * 0.12) {
                withAnimation(Motion.snappy) { resolved = true }
            }
        }
    }
}

// MARK: - ⌘K

struct CommandBar: View {
    @ObservedObject var model: HUDModel
    @FocusState private var focused: Bool

    /// Rows are 30 pt, group headers 26 pt; capped so the bar never covers the whole panel.
    static func listHeight(_ items: [PaletteItem]) -> CGFloat {
        guard !items.isEmpty else { return 40 }
        var groups = 0
        var last = ""
        for item in items where item.group != last {
            groups += 1
            last = item.group
        }
        return min(300, CGFloat(items.count) * 30 + CGFloat(groups) * 26 + 10)
    }

    var body: some View {
        let items = model.filteredPalette
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if items.isEmpty {
                            Text("Ничего не найдено")
                                .font(NB.small)
                                .foregroundStyle(NB.t3)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                        }
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            if index == 0 || items[index - 1].group != item.group {
                                Text(item.group)
                                    .font(NB.keyHint)
                                    .foregroundStyle(NB.t3)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 5)
                                    .frame(height: 26, alignment: .bottom)
                            }
                            PaletteRow(item: item, query: model.paletteQuery, selected: index == model.paletteIndex)
                                .id(item.id)
                                .onTapGesture { model.runPalette(index) }
                                .onHover { if $0 { model.paletteIndex = index } }
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                }
                .frame(height: Self.listHeight(items))
                .onChange(of: model.paletteIndex) { _, newValue in
                    guard items.indices.contains(newValue) else { return }
                    proxy.scrollTo(items[newValue].id)
                }
            }
            Hairline()
            HStack(spacing: 8) {
                RowIcon(name: "magnifyingglass", color: NB.t3)
                TextField("", text: $model.paletteQuery, prompt: Text("Поиск действий…").foregroundColor(NB.t3))
                    .textFieldStyle(.plain)
                    .font(NB.body)
                    .focused($focused)
                    .onChange(of: model.paletteQuery) { _, _ in model.paletteIndex = 0 }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
        }
        .frame(width: 300)
        .background(NB.solid)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NB.edge, lineWidth: 1))
        .background(ShapeShadow(cornerRadius: 16, layers: [.init(opacity: 0.35, radius: 18, y: 12)]))
        .animation(Motion.snappy, value: model.paletteQuery)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

struct PaletteRow: View {
    let item: PaletteItem
    let query: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(name: item.icon, color: selected ? NB.t1 : NB.t2)
            highlighted
                .lineLimit(1)
            Spacer(minLength: 8)
            if item.checked {
                RowIcon(name: "checkmark", color: NB.t1)
            } else if !item.keys.isEmpty {
                Keycap(keys: item.keys)
            }
        }
        .font(NB.body)
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? NB.sel : Color.clear)
        )
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.08), value: selected)
    }

    /// Matched part of the title in primary semibold, the rest secondary.
    private var highlighted: Text {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let range = item.title.range(of: q, options: .caseInsensitive) else {
            return Text(item.title).foregroundColor(q.isEmpty ? NB.t1 : NB.t2)
        }
        return Text(item.title[..<range.lowerBound]).foregroundColor(NB.t2)
            + Text(item.title[range]).foregroundColor(NB.t1).fontWeight(.semibold)
            + Text(item.title[range.upperBound...]).foregroundColor(NB.t2)
    }
}
