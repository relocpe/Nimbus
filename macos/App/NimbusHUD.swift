import AppKit
import Combine
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

// The Nimbus popover under the menu bar icon and the state it shares with the window.

enum ServiceHealth {
    case off, unknown, checking, ok, bad
}

enum HUDPage: String {
    case main, more, settings, logs, lists, editor, diagnostics, games, telegram, phone

    var depth: Int {
        switch self {
        case .main: return 0
        case .more, .settings: return 1
        case .logs, .lists, .diagnostics, .games, .telegram, .phone: return 2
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
    var detail = ""
    var isError: Bool { score == "ошибка" }
    var scoreTip: String { isError ? (detail.isEmpty ? "Способ не запустился" : detail) : "Успешных проверок из всех" }
}

/// One step of «Не открывается сайт».
struct SiteRow: Identifiable, Equatable {
    let step: SiteStep
    let result: SiteResult
    var id: Int { step.rawValue }
    var title: String { SiteCheck.title(step) }
    var word: String { SiteCheck.word(result) }
}

struct ListInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let badge: String
    let external: Bool
    var lines: Int = 0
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
    /// off · games · wide, same file as the run script reads.
    @Published var gameFilterMode = "off"
    @Published var loginEnabled = false
    @Published var versionTitle = "Версия"
    @Published var appVersion = ""
    @Published var canInstallUpdate = false
    @Published var page: HUDPage = .main {
        didSet { if page != oldValue { forward = page.depth >= oldValue.depth } }
    }
    @Published var forward = true
    @Published var testTitle = "Проверка способов"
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
    var uninstall: () -> Void = {}
    var onShown: () -> Void = {}
    var recheckServices: () -> Void = {}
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
    var selectGameFilter: (String) -> Void = { _ in }
    var toggleGameFilter: () -> Void = {}
    var openWindow: (HUDPage) -> Void = { _ in }
    var openIssue: () -> Void = {}
    var closeWindow: () -> Void = {}
    var checkDns: () -> Void = {}
    var openDnsSettings: () -> Void = {}
    var toggleReportFaults: () -> Void = {}
    var dismissFaultOffer: () -> Void = {}

    @Published var dns: DnsVerdict = .none

    // notice actions
    @Published var noticeDiagnostics = false
    @Published var noticeCopy = false
    @Published var noticeMethods = false
    @Published var noticeActionTitle = ""
    var noticeAction: (() -> Void)? = nil
    var openMethods: () -> Void = {}
    var copyReport: () -> Void = {}
    var showTestError: (TestRow) -> Void = { _ in }
    /// Unsaved list edits: save, drop or stay. True when the editor may close.
    var confirmLeaveEditor: () -> Bool = { true }

    // Telegram
    @Published var telegramOn = false
    @Published var telegramPort = TelegramProxy.defaultPort
    @Published var telegramPortText = String(TelegramProxy.defaultPort)
    @Published var telegramSecret = ""
    @Published var telegram: ServiceHealth = .off
    @Published var telegramMs: Int?
    var toggleTelegram: () -> Void = {}
    var connectTelegram: () -> Void = {}
    var copyTelegramLink: () -> Void = {}
    var commitTelegramPort: () -> Void = {}
    var telegramLink: String { TelegramProxy.link(port: telegramPort, secret: telegramSecret) }
    var telegramText: String {
        guard telegramOn else { return "—" }
        switch telegram {
        case .ok: return telegramMs.map { "\($0) мс" } ?? "—"
        case .bad: return "нет ответа"
        case .off: return "—"
        default: return "—"
        }
    }

    // encrypted DNS
    @Published var encryptedDnsOn = false
    @Published var youtubeDnsPicked = false
    var toggleEncryptedDns: () -> Void = {}
    @Published var lanProxyOn = false
    /// Wi-Fi address of this computer, empty without a network.
    @Published var lanProxyHost = ""
    var lanProxyPort: Int { LanProxy.defaultPort }
    var lanProxyAddress: String { lanProxyHost.isEmpty ? "нет сети" : "\(lanProxyHost):\(lanProxyPort)" }
    var toggleLanProxy: () -> Void = {}
    var copyLanProxy: () -> Void = {}
    /// The DNS check found substituted answers and ours is off: one button turns it on.
    var offerEncryptedDns: Bool { !encryptedDnsOn && (dns == .substituted || siteRows.contains { $0.result == .substituted }) }

    // «Не открывается сайт»
    @Published var siteInput = ""
    @Published var siteTarget = ""
    @Published var siteRows: [SiteRow] = []
    @Published var siteVerdict = ""
    @Published var siteChecking = false
    @Published var siteCanAdd = false
    var checkSite: () -> Void = {}
    var addSiteToList: () -> Void = {}
    var canCheckSite: Bool { !siteChecking && SiteCheck.target(siteInput) != nil }

    /// Strategy choice and the game switch do nothing during a test, so they look it too.
    var canChange: Bool { !busy && !testing }
    /// «Сообщать о сбое»: on a fault the window offers «Сообщить о проблеме». Nothing is sent by itself.
    @Published var reportFaults = false
    @Published var faultOfferDismissed = false
    var showFaultOffer: Bool { reportFaults && phase == .problem && !faultOfferDismissed }

    var hasTestPanel: Bool { testing || !testRows.isEmpty || !testBest.isEmpty }
    var hasVpnWarning: Bool { !vpnWarning.isEmpty }
    var testFraction: Double { StrategyOrdering.progressFraction(testProgress) }
    var findTitle: String {
        if testing && testIsSmart {
            return cancellingTest ? "Остановка…" : "Стоп"
        }
        return "Подобрать"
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

    var applyBestTitle: String { "Применить лучший" }
    var gameFilterOn: Bool { gameFilterMode != "off" }
    var strategyCount: Int { strategies.count }

    /// Sidebar section of the current page.
    var section: HUDPage {
        switch page {
        case .editor: return .lists
        case .logs: return .diagnostics
        default: return page
        }
    }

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

    /// Editorial popover header title: concise state without a reserved subtitle hole.
    var popoverStatusTitle: String {
        switch phase {
        case .off: return "Выключен"
        case .on: return "Работает"
        case .checking:
            if testing && testIsSmart { return "Подбор" }
            return running ? "Проверка" : "Запуск"
        case .problem:
            if discord == .bad && youtube != .bad { return "Discord не отвечает" }
            if youtube == .bad && discord != .bad { return "YouTube не отвечает" }
            return "Нет ответа"
        }
    }

    /// One line, never pre-split: the hero column is 220 pt and every title fits it at 20 pt.
    var heroTitle: String {
        switch phase {
        case .off: return "Обход выключен"
        case .checking:
            if testing { return testIsSmart ? "Подбор способа" : "Проверка способов" }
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
        openWindow(.settings)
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
        case .logs: page = .diagnostics
        case .lists, .diagnostics, .settings, .games, .telegram, .phone: page = .main
        case .more: page = .main
        case .main: break
        }
    }

    func performToggle() {
        guard !busy else { return }
        switchIntent = !running
        toggleService()
    }

    // MARK: keyboard

    /// Layout-independent key codes (ANSI positions) so shortcuts also work on the Russian layout.
    private enum Key {
        static let returnKey: UInt16 = 36, enter: UInt16 = 76, escape: UInt16 = 53, down: UInt16 = 125, up: UInt16 = 126
        static let k: UInt16 = 40, f: UInt16 = 3, t: UInt16 = 17, u: UInt16 = 32, r: UInt16 = 15, l: UInt16 = 37
        static let d: UInt16 = 2, j: UInt16 = 38, c: UInt16 = 8, s: UInt16 = 1, q: UInt16 = 12
        static let e: UInt16 = 14, comma: UInt16 = 43, o: UInt16 = 31
    }

    /// Popover keys. Returns true when the key was consumed.
    func handleKey(_ event: NSEvent, textSelected: Bool, editingText: Bool) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let code = event.keyCode
        if code == Key.escape {
            requestClose()
            return true
        }
        guard flags.contains(.command) else {
            if code == Key.returnKey || code == Key.enter, !editingText, phase == .problem, findEnabled {
                findAndApply()
                return true
            }
            return false
        }
        switch code {
        case Key.returnKey, Key.enter: performToggle()
        case Key.o: openWindow(.main)
        case Key.f: if findEnabled { findAndApply() }
        case Key.u: if canUpdateLists { updateLists() }
        case Key.r: if running && !busy { restartService() }
        case Key.l: openWindow(.lists)
        case Key.d: openDiagnostics()
        case Key.e: openWindow(.more)
        case Key.comma: openWindow(.settings)
        case Key.q: quit()
        default: return false
        }
        return true
    }

    /// Window keys: Esc leaves the editor, ⌘S saves it, ⌘R checks again on Диагностика.
    func handleWindowKey(_ event: NSEvent, textSelected: Bool) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let code = event.keyCode
        if code == Key.escape {
            if page == .editor, !confirmLeaveEditor() { return true }
            if page == .editor || page == .logs {
                withAnimation(Motion.cascade) { goBack() }
                return true
            }
            return false
        }
        guard flags.contains(.command) else { return false }
        switch code {
        case Key.s:
            guard page == .editor, !busy else { return false }
            saveList()
            editorOriginal = editorText
        case Key.r:
            if section == .diagnostics {
                if !diagnosticsRunning { openDiagnostics() }
            } else if running && !busy {
                restartService()
            }
        case Key.f: if findEnabled { findAndApply() }
        case Key.returnKey, Key.enter: performToggle()
        case Key.u: if canUpdateLists { updateLists() }
        case Key.comma:
            if page == .editor, !confirmLeaveEditor() { return true }
            page = .settings
        case Key.c:
            guard !textSelected, section == .diagnostics else { return false }
            copyLogs()
        default: return false
        }
        return true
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
    private var closeWork: DispatchWorkItem?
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
            contentRect: NSRect(x: 0, y: 0, width: NB.popoverWidth + 2 * Self.margin, height: 400),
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
        MotionSettings.startObserving()
        NotificationCenter.default.publisher(for: MotionSettings.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak model] _ in model?.objectWillChange.send() }
            .store(in: &subscriptions)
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
        closeWork?.cancel()
        closeWork = nil
        let wasVisible = panel.isVisible && !closing
        closing = false
        model.panelActive = true
        model.onShown()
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
            panel.setContentSize(NSSize(width: NB.popoverWidth + 2 * Self.margin, height: max(Self.provisionalHeight, panelHeight) + 2 * Self.margin))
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
        let width = NB.popoverWidth + 2 * Self.margin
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
        return NSRect(x: frame.minX + Self.margin, y: frame.maxY - Self.margin - height, width: NB.popoverWidth, height: height)
    }

    func close() {
        guard panel.isVisible, !closing else { return }
        model.panelActive = false
        closing = true
        stopMonitors()
        statusButton?.highlight(false)
        withAnimation(Motion.snappy) {
            model.presented = false
            }
        closeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.closing else { return }
            self.closeWork = nil
            self.closing = false
            self.panel.orderOut(nil)
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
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
        PopoverView(model: model)
            .id(model.openEpoch)
            .frame(width: NB.popoverWidth)
            .background(NB.pop)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NB.cardStroke, lineWidth: 1))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.001))
                    .shadow(color: .black.opacity(0.22), radius: 16, y: 10)
                    .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
            )
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
                }
            )
            .onPreferenceChange(PanelHeightKey.self) { height in
                model.onPanelHeight(height)
            }
            .scaleEffect(model.presented || Motion.reduce ? 1 : 0.96, anchor: .top)
            .opacity(model.presented ? 1 : 0)
            .offset(y: model.presented || Motion.reduce ? 0 : -6)
            .padding(HUDController.margin)
            .frame(width: NB.popoverWidth + 2 * HUDController.margin)
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(\.panelActive, model.panelActive)
            .foregroundStyle(NB.t1)
            .font(NB.body)
    }
}

// MARK: - Popover

/// Editorial popover (300 pt): open grid without nested cards, full-width primary capsule, 1 px hairlines.
struct PopoverView: View {
    @ObservedObject var model: HUDModel
    @State private var openHovered = false
    @State private var moreHovered = false

    var body: some View {
        VStack(spacing: 0) {
            header
                .cascadeIn(0)
            if !model.notice.isEmpty {
                Hairline()
                NoticeBanner(model: model)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .transition(.toast)
            }
            Hairline()
            servicesGrid
                .cascadeIn(1)
            Hairline()
            controlsBlock
                .cascadeIn(2)
            Hairline()
            footer
        }
        .animation(Motion.cascade, value: model.phase)
        .animation(Motion.cascade, value: model.notice)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    headerTitle(22)
                    headerTitle(18)
                    headerTitle(16)
                }
                Spacer(minLength: 8)
                MarkImage(state: model.phase, size: 24)
            }
            primaryAction
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.popoverStatusTitle)
    }

    private func headerTitle(_ size: CGFloat) -> some View {
        Text(model.popoverStatusTitle)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(NB.t1)
            .opacity(model.busy ? 0.65 : 1)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .contentTransition(.opacity)
    }

    @ViewBuilder private var primaryAction: some View {
        if model.phase == .problem {
            HStack(spacing: 8) {
                PopoverCapsuleButton(
                    title: model.autoTitle,
                    primary: true,
                    fullWidth: true,
                    enabled: model.findEnabled
                ) { model.findAndApply() }
                PopoverCapsuleButton(
                    title: "Выключить",
                    primary: false,
                    fullWidth: false,
                    enabled: !model.busy
                ) { model.performToggle() }
            }
        } else if model.testing && model.testIsSmart {
            PopoverCapsuleButton(
                title: model.autoTitle,
                primary: true,
                fullWidth: true,
                enabled: model.findEnabled
            ) { model.findAndApply() }
        } else if model.switchOn {
            PopoverCapsuleButton(
                title: "Выключить",
                primary: false,
                fullWidth: true,
                enabled: !model.busy
            ) { model.performToggle() }
        } else {
            PopoverCapsuleButton(
                title: "Включить",
                primary: true,
                fullWidth: true,
                enabled: !model.busy
            ) { model.performToggle() }
        }
    }

    private var servicesGrid: some View {
        HStack(spacing: 0) {
            PopoverServiceCell(
                name: "Discord",
                symbol: "bubble.left.and.bubble.right.fill",
                health: model.discord,
                ms: model.discordMs,
                clickable: model.running && !model.busy
            ) { model.recheckServices() }
            Rectangle()
                .fill(NB.sep)
                .frame(width: 1)
            PopoverServiceCell(
                name: "YouTube",
                symbol: "play.rectangle.fill",
                health: model.youtube,
                ms: model.youtubeMs,
                clickable: model.running && !model.busy
            ) { model.recheckServices() }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var controlsBlock: some View {
        VStack(spacing: 0) {
            PopoverStrategyRow(model: model)
            Rectangle()
                .fill(NB.sep)
                .frame(height: 1)
                .padding(.horizontal, 16)
            PopoverTelegramRow(model: model)
            if model.canInstallUpdate {
                Rectangle()
                    .fill(NB.sep)
                    .frame(height: 1)
                    .padding(.horizontal, 16)
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(NB.t2)
                        .frame(width: 18)
                    Text(model.versionTitle)
                        .font(NB.rowTitle)
                        .foregroundStyle(NB.t1)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    PillButton(title: "Установить", height: 26, fill: NB.popButton, enabled: !model.busy) {
                        model.installUpdate()
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 38)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { model.openWindow(.main) } label: {
                Text("Открыть")
                    .font(NB.rowTitle)
                    .foregroundStyle(NB.t1)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(openHovered ? NB.card2 : Color.clear))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { openHovered = $0 }
            Spacer()
            Menu {
                Button(model.autoTitle) { model.findAndApply() }
                    .disabled(!model.findEnabled)
                Button(model.updatingLists ? "Обновление списков…" : "Обновить списки") { model.updateLists() }
                    .disabled(!model.canUpdateLists)
                Button("Диагностика") { model.openWindow(.diagnostics) }
                Divider()
                Button("Выйти") { model.quit() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NB.t2)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(moreHovered ? NB.card2 : Color.clear))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { moreHovered = $0 }
            .accessibilityLabel("Ещё")
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
    }
}

/// Full-width or compact capsule action in the editorial popover header.
private struct PopoverCapsuleButton: View {
    let title: String
    let primary: Bool
    var fullWidth = true
    var enabled = true
    let action: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(NB.buttonFont)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: 34)
                .foregroundStyle(primary ? NB.onInk : NB.t1)
                .background(
                    Capsule().fill(
                        primary
                            ? NB.ink.opacity(hovered && enabled ? 0.88 : 1)
                            : (hovered && enabled ? NB.card2 : NB.popButton)
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovered = $0 }
        .focused($focused)
        .overlay(
            Capsule()
                .strokeBorder(NB.focusRing, lineWidth: 2)
                .padding(-3)
                .opacity(focused ? 1 : 0)
        )
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Open service column in the editorial popover: clean glyph + label on top, tabular ms / «нет ответа» / «—» below.
private struct PopoverServiceCell: View {
    let name: String
    let symbol: String
    let health: ServiceHealth
    let ms: Int?
    let clickable: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private var reduce: Bool { Motion.reduce || envReduceMotion }

    private var value: String {
        switch health {
        case .off, .unknown, .checking: return "—"
        case .ok: return ms.map { "\($0) мс" } ?? "—"
        case .bad: return "нет ответа"
        }
    }

    private var isLive: Bool {
        (health == .ok && ms != nil) || health == .bad
    }

    private var valueFont: Font {
        health == .bad
            ? .system(size: 14, weight: .semibold)
            : .system(size: 18, weight: .semibold)
    }

    var body: some View {
        Button { if clickable { action() } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(NB.t2)
                    Text(name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NB.t2)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if health == .checking {
                        ArcSpinner(size: 10)
                    }
                }
                Text(value)
                    .font(valueFont)
                    .monospacedDigit()
                    .foregroundStyle(isLive ? NB.t1 : NB.t2)
                    .lineLimit(1)
                    .contentTransition(reduce ? .opacity : .numericText())
                    .animation(reduce ? Motion.reduced : Motion.selection(0.24), value: value)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(clickable && hovered ? NB.card2.opacity(0.6) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!clickable)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(value)")
    }
}

/// Flat strategy row directly on NB.pop; click opens native NSMenu with all strategies + «Подобрать…».
private struct PopoverStrategyRow: View {
    @ObservedObject var model: HUDModel
    @State private var hovered = false

    var body: some View {
        Button { popMenu() } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(NB.t2)
                    .frame(width: 18)
                Text("Способ")
                    .font(NB.rowTitle)
                    .foregroundStyle(NB.t1)
                    .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text(model.strategyName)
                        .font(.system(size: 12.5))
                        .foregroundStyle(NB.t2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(NB.t2)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovered && model.canChange ? NB.card2 : Color.clear))
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canChange)
        .opacity(model.canChange ? 1 : 0.5)
        .onHover { hovered = $0 }
        .accessibilityLabel("Способ: \(model.strategyName)")
    }

    private func popMenu() {
        let menu = NSMenu()
        for s in model.strategies {
            let id = s.id
            let item = ClosureMenuItem(title: s.name) { model.selectStrategy(id) }
            item.state = s.id == model.selectedStrategyID ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let auto = ClosureMenuItem(title: model.autoTitle + "…") { model.findAndApply() }
        auto.isEnabled = model.findEnabled
        menu.addItem(auto)
        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// Flat Telegram row directly on NB.pop with the calm monochrome PopoverSwitch.
private struct PopoverTelegramRow: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "paperplane")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(NB.t2)
                .frame(width: 18)
            Text("Telegram")
                .font(NB.rowTitle)
                .foregroundStyle(NB.t1)
                .lineLimit(1)
            Spacer(minLength: 8)
            PopoverSwitch(isOn: model.telegramOn, label: "Telegram") { model.toggleTelegram() }
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
    }
}

// MARK: - Shared blocks (popover and window)

/// v2 hero without the inverted card: the pixel N, the status word, uptime under it, the action on the right.
struct StatusBlock: View {
    @ObservedObject var model: HUDModel
    let large: Bool

    private var phase: MarkState { model.phase }

    /// The popover is narrow: on a fault both buttons go on their own row under the status.
    private var faultRow: Bool { !large && phase == .problem }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if large {
                heroRow(32)
            } else {
                // the popover is 320 pt: «Выключен» with «Включить» next to it needs the smaller size
                ViewThatFits(in: .horizontal) {
                    heroRow(26)
                    heroRow(22)
                    heroRow(19)
                }
            }
            if faultRow {
                HStack(spacing: 8) {
                    PillButton(title: "Выключить", height: 32, enabled: !model.busy) { model.performToggle() }
                    InkButton(title: model.autoTitle, height: 32, enabled: model.findEnabled) { model.findAndApply() }
                }
            }
        }
        .padding(.leading, large ? 0 : 4)
        .padding(.top, large ? 0 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(StatusWord.word(phase))
    }

    private func heroRow(_ wordSize: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 12) {
            MarkImage(state: phase, size: large ? 44 : 36)
            VStack(alignment: .leading, spacing: 2) {
                StatusWord(state: phase, size: wordSize, busy: model.busy)
                detail
            }
            Spacer(minLength: 8)
            if !faultRow { actionButton.fixedSize() }
        }
    }

    @ViewBuilder private var detail: some View {
        switch phase {
        case .on:
            UptimeText(started: model.engineStarted, color: NB.t2, size: large ? 15 : 13)
        case .checking:
            Text(model.testing && !model.testProgress.isEmpty ? model.testProgress : " ")
                .font(.system(size: large ? 15 : 13)).foregroundStyle(NB.t2).monospacedDigit().lineLimit(1)
                .contentTransition(Motion.reduce ? .opacity : .numericText(countsDown: false))
                .animation(Motion.selection(0.28), value: model.testProgress)
        case .problem:
            Text(model.problemSince.map { "с " + Self.clock.string(from: $0) } ?? " ")
                .font(.system(size: large ? 15 : 13)).foregroundStyle(NB.t2).monospacedDigit()
        case .off:
            Text(" ").font(.system(size: 13))
        }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    @ViewBuilder private var actionButton: some View {
        let height: CGFloat = large ? 36 : 32
        if phase == .problem {
            HStack(spacing: 6) {
                PillButton(title: "Выключить", height: height, enabled: !model.busy) { model.performToggle() }
                InkButton(title: model.autoTitle, height: height, enabled: model.findEnabled) { model.findAndApply() }
            }
        } else if model.switchOn {
            PillButton(title: "Выключить", height: height, enabled: !model.busy) { model.performToggle() }
        } else {
            InkButton(title: "Включить", height: height, enabled: !model.busy) { model.performToggle() }
        }
    }
}

/// Discord and YouTube tiles with the last probe time.
struct ServicesBlock: View {
    @ObservedObject var model: HUDModel
    var fill: Color = NB.card
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupLabel(title: "Сервисы") {
                SinceText(date: model.lastProbe, placeholder: model.probePlaceholder)
            }
            HStack(spacing: 8) {
                ServiceTile(name: "Discord", symbol: "bubble.left.and.bubble.right.fill", health: model.discord, ms: model.discordMs, fill: fill, large: large)
                ServiceTile(name: "YouTube", symbol: "play.rectangle.fill", health: model.youtube, ms: model.youtubeMs, fill: fill, large: large)
                if large {
                    ServiceTile(name: "Telegram", symbol: "paperplane.fill", health: model.telegramOn ? model.telegram : .off, ms: model.telegramMs, fill: fill, large: large)
                }
            }
        }
    }
}

struct ServiceTile: View {
    let name: String
    let symbol: String
    let health: ServiceHealth
    let ms: Int?
    var fill: Color = NB.card
    var large = false
    private var value: String {
        switch health {
        case .off, .unknown, .checking: return "—"
        case .ok: return ms.map { "\($0) мс" } ?? "—"
        case .bad: return "нет ответа"
        }
    }

    private var valueFont: Font {
        if health == .bad {
            return .system(size: large ? 17 : 15.5, weight: .semibold)
        }
        return NB.rounded(large ? 24 : 22)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 12 : 8) {
            HStack(spacing: 8) {
                Tile(symbol: symbol, size: large ? 24 : 20)
                Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(NB.t2).lineLimit(1)
                Spacer(minLength: 4)
                if health == .checking {
                    ArcSpinner(size: 12)
                } else if health == .bad {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .heavy))
                }
            }
            RollingText(text: value, font: valueFont, color: NB.t1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous)
            ZStack {
                shape.fill(fill)
                if health == .bad {
                    shape.strokeBorder(NB.t1, lineWidth: 1.5)
                } else {
                    shape.strokeBorder(NB.cardStroke, lineWidth: 1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// «Способ»: the original strategy name, a menu of all of them.
struct StrategyRow: View {
    @ObservedObject var model: HUDModel

    // A SwiftUI Menu flattens a custom label to its text and image on macOS, so the row is a plain button that
    // pops an NSMenu under the cursor.
    var body: some View {
        Button { popMenu() } label: {
            InkRow(symbol: "arrow.triangle.branch", title: "Способ") {
                RowValue(text: model.strategyName, chevron: true)
            }
        }
        .buttonStyle(.plain)
        .disabled(model.busy || model.testing)
    }

    private func popMenu() {
        let menu = NSMenu()
        for s in model.strategies {
            let id = s.id
            let item = ClosureMenuItem(title: s.name) { model.selectStrategy(id) }
            item.state = s.id == model.selectedStrategyID ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let auto = ClosureMenuItem(title: model.autoTitle) { model.findAndApply() }
        auto.isEnabled = model.findEnabled
        menu.addItem(auto)
        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

extension NoticeBanner {
    @ViewBuilder var noticeActions: some View {
        if model.noticeDiagnostics {
            PillButton(title: "Открыть диагностику", height: 26) { model.dismissNotice(); model.openWindow(.diagnostics) }
        }
        if model.noticeCopy {
            CopyButton(title: "Скопировать отчёт", height: 26, minWidth: 136) { model.copyReport() }
        }
        if model.noticeMethods {
            PillButton(title: "Открыть Способы", height: 26) { model.dismissNotice(); model.openMethods() }
        }
        if !model.noticeActionTitle.isEmpty, let action = model.noticeAction {
            PillButton(title: model.noticeActionTitle, height: 26) { model.dismissNotice(); action() }
        }
    }
}

/// «Telegram»: the local proxy, on its own, independent of the bypass.
struct TelegramRow: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        InkRow(symbol: "paperplane", title: "Telegram") {
            NimbusSwitch(isOn: model.telegramOn, label: "Telegram") { model.toggleTelegram() }
        }
    }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func fire() { run() }
}

/// Notice line: errors stay until dismissed.
struct NoticeBanner: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: model.noticeError ? "exclamationmark" : "checkmark")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(NB.onInk)
                .frame(width: 18, height: 18)
                .background(Circle().fill(NB.ink))
            VStack(alignment: .leading, spacing: 10) {
                Text(model.notice)
                    .font(NB.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if model.noticeDiagnostics || model.noticeMethods || !model.noticeActionTitle.isEmpty {
                    // one row when it fits, a column in the narrow popover
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { noticeActions }
                        VStack(alignment: .leading, spacing: 6) { noticeActions }
                    }
                }
            }
            Spacer(minLength: 4)
            Button { model.dismissNotice() } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NB.t2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.card2))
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

// MARK: - List editor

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
        textView.textColor = NSColor.nimbus(InkTokens.t1)
        textView.insertionPointColor = NSColor.nimbus(InkTokens.ink)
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
            let t1 = NSColor.nimbus(InkTokens.t1)
            let t2 = NSColor.nimbus(InkTokens.t2)
            let t3 = NSColor.nimbus(InkTokens.line)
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
        let t2 = NSColor.nimbus(InkTokens.t2)
        let t3 = NSColor.nimbus(InkTokens.line)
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

