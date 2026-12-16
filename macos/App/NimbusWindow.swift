import AppKit
import SwiftUI

// The Nimbus window: 880×600, sidebar 196 with section tiles, the page on the right.

final class NimbusWindowController: NSObject, NSWindowDelegate {
    private let model: HUDModel
    private var window: NSWindow?
    private var keyMonitor: Any?

    init(model: HUDModel) {
        self.model = model
    }

    var isVisible: Bool { window?.isVisible ?? false }
    /// The window (for the screenshot renderer).
    var nsWindow: NSWindow? { window }

    func show(_ page: HUDPage? = nil, activate: Bool = true) {
        if let page {
            withAnimation(Motion.cascade) { model.page = page }
        }
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        if activate { NSApp.activate(ignoringOtherApps: true) }
        startKeys()
    }

    func close() {
        window?.performClose(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: NB.windowSize),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Nimbus"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.setContentSize(NB.windowSize)
        window.contentViewController = NSHostingController(rootView: NimbusWindowView(model: model))
        window.setContentSize(NB.windowSize)
        window.delegate = self
        window.setFrameAutosaveName("NimbusWindow")
        return window
    }

    private func startKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            let textView = window.firstResponder as? NSTextView
            let selected = (textView?.selectedRange().length ?? 0) > 0
            return self.model.handleWindowKey(event, textSelected: selected) ? nil : event
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if model.page == .editor && model.editorDirty {
            model.editorText = model.editorOriginal
        }
    }
}

struct SidebarItem: Identifiable, Equatable {
    let page: HUDPage
    let title: String
    let symbol: String
    var id: String { page.rawValue }

    static let overview = SidebarItem(page: .main, title: "Обзор", symbol: "square.grid.2x2.fill")
    static let lists = SidebarItem(page: .lists, title: "Списки", symbol: "list.bullet")
    static let methods = SidebarItem(page: .more, title: "Способы", symbol: "arrow.triangle.branch")
    static let games = SidebarItem(page: .games, title: "Игры", symbol: "gamecontroller.fill")
    static let diagnostics = SidebarItem(page: .diagnostics, title: "Диагностика", symbol: "waveform.path.ecg")
    static let settings = SidebarItem(page: .settings, title: "Настройки", symbol: "gearshape.fill")

    static let groups: [(title: String?, items: [SidebarItem])] = [
        (nil, [.overview]),
        ("Обход", [.lists, .methods, .games]),
        ("Система", [.diagnostics, .settings]),
    ]

    static func of(_ page: HUDPage) -> SidebarItem {
        switch page {
        case .main: return .overview
        case .lists, .editor: return .lists
        case .more: return .methods
        case .games: return .games
        case .diagnostics, .logs: return .diagnostics
        case .settings: return .settings
        }
    }
}

/// Moves a tile between the sidebar and the page header; nothing under Reduce Motion.
private struct Flight: ViewModifier {
    let id: String
    let ns: Namespace.ID
    let source: Bool

    func body(content: Content) -> some View {
        if Motion.reduce {
            content
        } else {
            content.matchedGeometryEffect(id: id, in: ns, properties: .position, isSource: source)
        }
    }
}

struct NimbusWindowView: View {
    @ObservedObject var model: HUDModel
    @Namespace private var ns
    @State private var landing: CGFloat = 1

    private var current: SidebarItem { SidebarItem.of(model.page) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            NB.sep.frame(width: 1)
            page
        }
        .frame(width: NB.windowSize.width, height: NB.windowSize.height)
        .background(NB.page)
        .foregroundStyle(NB.t1)
        .font(NB.body)
        .environment(\.panelActive, true)
        .ignoresSafeArea()
    }

    // MARK: sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 52)
            ForEach(Array(SidebarItem.groups.enumerated()), id: \.offset) { _, group in
                if let title = group.title {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NB.t2)
                        .padding(.horizontal, 14)
                        .padding(.top, 18)
                        .padding(.bottom, 6)
                }
                ForEach(group.items) { item in
                    sidebarRow(item)
                }
            }
            Spacer()
            miniStatus
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .frame(width: NB.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(NB.side)
    }

    private func sidebarRow(_ item: SidebarItem) -> some View {
        let selected = current == item
        return Button {
            select(item)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if selected {
                        Image(systemName: item.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NB.onInk)
                    } else {
                        Tile(symbol: item.symbol, size: 20)
                            .modifier(Flight(id: "tile-" + item.id, ns: ns, source: true))
                    }
                }
                .frame(width: 20, height: 20)
                Text(item.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? NB.onInk : NB.t1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background {
                if selected {
                    Capsule().fill(NB.ink).matchedGeometryEffect(id: "selection", in: ns)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ item: SidebarItem) {
        guard item != current else {
            if model.page == .editor || model.page == .logs { withAnimation(Motion.cascade) { model.goBack() } }
            return
        }
        landing = Motion.reduce ? 1 : 0.46
        withAnimation(Motion.reduce ? Motion.reduced : Motion.selection()) {
            model.page = item.page
        }
        withAnimation(Motion.flight) { landing = Motion.reduce ? 1 : 1.10 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(Motion.pop) { landing = 1 }
        }
        switch item.page {
        case .lists: model.openLists()
        case .diagnostics:
            if model.diagnostics.isEmpty && !model.diagnosticsRunning { model.openDiagnostics() }
        default: break
        }
    }

    private var miniStatus: some View {
        HStack(spacing: 10) {
            MarkImage(state: model.phase, size: 18)
            StatusWord(state: model.phase, size: 13)
            Spacer()
            Button { model.performToggle() } label: {
                Image(systemName: model.switchOn ? "stop.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(NB.onInk)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(NB.ink))
            }
            .buttonStyle(PressStyle())
            .disabled(model.busy)
            .accessibilityLabel(model.switchOn ? "Выключить" : "Включить")
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.page))
    }

    // MARK: page

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 32)
                .padding(.top, 40)
                .padding(.bottom, 20)
            ZStack(alignment: .top) {
                content
                    .id(model.page)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if !model.notice.isEmpty {
                NoticeBanner(model: model)
                    .frame(maxWidth: 460)
                    .padding(.bottom, 20)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                    .transition(.toast)
            }
        }
        .animation(Motion.cascade, value: model.notice)
        .overlay(alignment: .bottomTrailing) {
            if model.showFaultOffer {
                FaultOffer(model: model)
                    .padding(.bottom, 20)
                    .padding(.trailing, 24)
                    .transition(.toast)
            }
        }
        .animation(Motion.cascade, value: model.showFaultOffer)
    }

    private var header: some View {
        HStack(spacing: 14) {
            if model.page == .editor || model.page == .logs {
                Button { withAnimation(Motion.cascade) { model.goBack() } } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(NB.button))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Назад")
            } else {
                Tile(symbol: current.symbol, size: 44)
                    .scaleEffect(landing)
                    .modifier(Flight(id: "tile-" + current.id, ns: ns, source: false))
                    .id(current.id)
            }
            ZStack(alignment: .leading) {
                Text(title)
                    .font(NB.rounded(30))
                    .lineLimit(1)
                    .id(title)
                    .transition(.blurTitle)
            }
            .animation(Motion.rm(.timingCurve(0.22, 1, 0.36, 1, duration: 0.6)), value: title)
            Spacer()
            headerTrailing
        }
        .frame(height: 44)
    }

    private var title: String {
        switch model.page {
        case .editor: return model.editorTitle
        case .logs: return "Журнал"
        default: return current.title
        }
    }

    @ViewBuilder private var headerTrailing: some View {
        switch model.page {
        case .more:
            InkButton(title: model.autoTitle, symbol: "sparkles", height: 36, enabled: model.findEnabled) { model.findAndApply() }
        case .diagnostics:
            if model.diagnosticsRunning {
                Caption(text: String(format: "%.1f с", model.diagnosticsElapsed))
            }
        case .editor:
            if model.editorDirty { InkBadge(text: "изменён") }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .main: OverviewPage(model: model)
        case .lists: ListsPage(model: model)
        case .editor: EditorPage(model: model)
        case .more: MethodsPage(model: model)
        case .diagnostics, .logs: DiagnosticsPage(model: model)
        case .settings: SettingsPage(model: model)
        case .games: GamesPage(model: model)
        }
    }
}

/// Scrolling page body with the window's margins.
struct PageBody<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) { content() }
                .padding(.horizontal, 32)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

// MARK: - Обзор

struct OverviewPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        PageBody {
            StatusBlock(model: model, large: true)
                .cascadeIn(0)
            ServicesBlock(model: model, large: true)
                .cascadeIn(2)
            if model.dns == .substituted {
                DnsRemarkRow(model: model).cascadeIn(2)
            }
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel("Обход")
                Card {
                    StrategyRow(model: model)
                    RowDivider()
                    InkRow(symbol: "gamecontroller", title: "Обход для игр") {
                        NimbusSwitch(isOn: model.gameFilterOn, enabled: !model.busy && !model.testing) { model.toggleGameFilter() }
                    }
                    if model.hasVpnWarning {
                        RowDivider()
                        InkRow(symbol: "exclamationmark.triangle", title: model.vpnWarning)
                    }
                }
            }
            .cascadeIn(3)
        }
        .animation(Motion.cascade, value: model.phase)
    }
}

// MARK: - Списки

struct ListsPage: View {
    @ObservedObject var model: HUDModel
    @State private var builtIn = false

    private var tabs: [SegmentOption] {
        [SegmentOption(id: "own", title: "Свои · \(model.userEntries.count)"), SegmentOption(id: "builtin", title: "Встроенные")]
    }

    var body: some View {
        PageBody {
            InkSegmented(options: tabs, selection: builtIn ? "builtin" : "own") { builtIn = $0 == "builtin" }
                .cascadeIn(0)
            if builtIn {
                builtInLists
            } else {
                ownLists
            }
        }
    }

    @ViewBuilder private var ownLists: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                InkField(placeholder: "Домен, IP или подсеть", text: $model.listInput, symbol: "plus", pasteAsList: true, onSubmit: model.addBypass)
                InkButton(title: "Обход", height: 36, enabled: model.canSubmitList) { model.addBypass() }
                PillButton(title: "Исключить", height: 36, enabled: model.canSubmitList) { model.addExclude() }
            }
            Menu {
                Button("Как обход") { model.importListFile(false) }
                Button("Как исключения") { model.importListFile(true) }
            } label: {
                Text("Выбрать файл…").font(NB.rowTitle).underline()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(model.busy)
        }
        .cascadeIn(1)
        VStack(alignment: .leading, spacing: 8) {
            GroupLabel(title: "Мои домены и адреса") { Caption(text: "\(model.userEntries.count)") }
            Card {
                if model.userEntries.isEmpty {
                    Text("Пока пусто. Добавьте домен или IP выше.")
                        .font(NB.body).foregroundStyle(NB.t2)
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                ForEach(Array(model.userEntries.enumerated()), id: \.element.id) { i, entry in
                    if i > 0 { RowDivider(inset: 12) }
                    HStack(spacing: 10) {
                        Text(entry.value).font(NB.mono(12.5)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        Spacer(minLength: 8)
                        InkBadge(text: entry.badge, filled: entry.isBypass)
                        Button { model.removeUserEntry(entry) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NB.t2)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                        .accessibilityLabel("Убрать \(entry.value)")
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                }
            }
        }
        .cascadeIn(2)
    }

    @ViewBuilder private var builtInLists: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupLabel(title: "Встроенные списки") {
                Button(model.updatingLists ? "Обновление…" : "Обновить") { model.updateLists() }
                    .buttonStyle(.plain)
                    .font(NB.rowTitle)
                    .disabled(!model.canUpdateLists)
            }
            Card {
                ForEach(Array(model.lists.enumerated()), id: \.element.id) { i, list in
                    if i > 0 { RowDivider() }
                    Button { model.openList(list.id) } label: {
                        InkRow(symbol: list.external ? "arrow.up.right.square" : "doc.text", title: list.title) {
                            RowValue(text: list.lines > 0 ? "\(list.lines)" : list.detail, chevron: true)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .cascadeIn(1)
    }
}

struct EditorPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 14) {
            LineNumberedEditor(text: $model.editorText, caret: $model.editorCaret)
                .clipShape(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).strokeBorder(NB.sep, lineWidth: 1))
                .frame(maxHeight: .infinity)
                .cascadeIn(0)
            HStack(spacing: 10) {
                Caption(text: "Строка \(model.editorCaret.line), столбец \(model.editorCaret.column)")
                Spacer()
                if model.editorIsUserList {
                    PillButton(title: "Выбрать файл…", enabled: !model.busy) { model.importEditorFile() }
                }
                PillButton(title: "Отмена") {
                    model.editorText = model.editorOriginal
                    withAnimation(Motion.cascade) { model.goBack() }
                }
                InkButton(title: "Сохранить", enabled: !model.busy && model.editorDirty) {
                    model.saveList()
                    model.editorOriginal = model.editorText
                }
            }
            .cascadeIn(1)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 24)
    }
}

// MARK: - Способы

struct MethodsPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        PageBody {
            current.cascadeIn(0)
            Card {
                InkRow(symbol: "globe", title: "Ещё сайт для проверки") {
                    InkField(placeholder: "example.com", text: $model.extraHost, height: 30)
                        .frame(maxWidth: 240)
                }
            }
            .cascadeIn(1)
            if model.hasTestPanel {
                results.cascadeIn(1)
            }
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel(title: "Все способы") { Caption(text: "\(model.strategyCount)") }
                Card {
                    ForEach(Array(model.strategies.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { RowDivider(inset: 12) }
                        Button { model.selectStrategy(s.id) } label: {
                            HStack {
                                Text(s.name).font(NB.rowTitle).lineLimit(1)
                                Spacer()
                                CheckCircle(on: s.id == model.selectedStrategyID)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy || model.testing)
                    }
                }
            }
            .cascadeIn(2)
        }
    }

    /// The current method, on a plain card.
    private var current: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Сейчас").font(.system(size: 13)).foregroundStyle(NB.t2)
            Text(model.strategyName)
                .font(NB.rounded(24))
                .foregroundStyle(NB.t1)
                .lineLimit(1)
                .id(model.strategyName)
                .transition(.blurTitle)
            if model.testing {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NB.line.opacity(0.3))
                            Capsule().fill(NB.ink).frame(width: max(6, geo.size.width * model.testFraction))
                                .animation(Motion.easeOut(0.4), value: model.testFraction)
                        }
                    }
                    .frame(height: 4)
                    Text(model.testProgress.isEmpty ? " " : model.testProgress)
                        .font(.system(size: 13)).foregroundStyle(NB.t2).monospacedDigit()
                }
            }
            PillButton(title: model.testing && !model.testIsSmart ? model.testTitle : "Проверить все", enabled: model.fullTestEnabled) {
                model.testStrategies()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.card))
        .animation(Motion.cascade, value: model.strategyName)
        .animation(Motion.cascade, value: model.testing)
    }

    private var miniStatus: some View {
        HStack(spacing: 10) {
            StatusWord(state: model.phase, size: 13)
            Spacer()
            Button { model.performToggle() } label: {
                Image(systemName: model.switchOn ? "stop.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(NB.onInk)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(NB.ink))
            }
            .buttonStyle(PressStyle())
            .disabled(model.busy)
            .accessibilityLabel(model.switchOn ? "Выключить" : "Включить")
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.page))
    }

    // MARK: page

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 32)
                .padding(.top, 40)
                .padding(.bottom, 20)
            ZStack(alignment: .top) {
                content
                    .id(model.page)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if !model.notice.isEmpty {
                NoticeBanner(model: model)
                    .frame(maxWidth: 460)
                    .padding(.bottom, 20)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                    .transition(.toast)
            }
        }
        .animation(Motion.cascade, value: model.notice)
        .overlay(alignment: .bottomTrailing) {
            if model.showFaultOffer {
                FaultOffer(model: model)
                    .padding(.bottom, 20)
                    .padding(.trailing, 24)
                    .transition(.toast)
            }
        }
        .animation(Motion.cascade, value: model.showFaultOffer)
    }

    private var header: some View {
        HStack(spacing: 14) {
            if model.page == .editor || model.page == .logs {
                Button { withAnimation(Motion.cascade) { model.goBack() } } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(NB.button))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Назад")
            } else {
                Tile(symbol: current.symbol, size: 44)
                    .scaleEffect(landing)
                    .modifier(Flight(id: "tile-" + current.id, ns: ns, source: false))
                    .id(current.id)
            }
            ZStack(alignment: .leading) {
                Text(title)
                    .font(NB.rounded(30))
                    .lineLimit(1)
                    .id(title)
                    .transition(.blurTitle)
            }
            .animation(Motion.rm(.timingCurve(0.22, 1, 0.36, 1, duration: 0.6)), value: title)
            Spacer()
            headerTrailing
        }
        .frame(height: 44)
    }

    private var title: String {
        switch model.page {
        case .editor: return model.editorTitle
        case .logs: return "Журнал"
        default: return current.title
        }
    }

    @ViewBuilder private var headerTrailing: some View {
        switch model.page {
        case .more:
            InkButton(title: model.autoTitle, symbol: "sparkles", height: 36, enabled: model.findEnabled) { model.findAndApply() }
        case .diagnostics:
            if model.diagnosticsRunning {
                Caption(text: String(format: "%.1f с", model.diagnosticsElapsed))
            }
        case .editor:
            if model.editorDirty { InkBadge(text: "изменён") }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .main: OverviewPage(model: model)
        case .lists: ListsPage(model: model)
        case .editor: EditorPage(model: model)
        case .more: MethodsPage(model: model)
        case .diagnostics, .logs: DiagnosticsPage(model: model)
        case .settings: SettingsPage(model: model)
        }
    }
}

/// Scrolling page body with the window's margins.
struct PageBody<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) { content() }
                .padding(.horizontal, 32)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

// MARK: - Обзор

struct OverviewPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        PageBody {
            StatusBlock(model: model, large: true)
                .cascadeIn(0)
            ServicesBlock(model: model, large: true)
                .cascadeIn(2)
            if model.dns == .substituted {
                DnsRemarkRow(model: model).cascadeIn(2)
            }
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel("Обход")
                Card {
                    StrategyRow(model: model)
                    RowDivider()
                    InkRow(symbol: "gamecontroller", title: "Обход для игр") {
                        NimbusSwitch(isOn: model.gameFilterOn, enabled: !model.busy && !model.testing) { model.toggleGameFilter() }
                    }
                    if model.hasVpnWarning {
                        RowDivider()
                        InkRow(symbol: "exclamationmark.triangle", title: model.vpnWarning)
                    }
                }
            }
            .cascadeIn(3)
        }
        .animation(Motion.cascade, value: model.phase)
    }
}

// MARK: - Списки

struct ListsPage: View {
    @ObservedObject var model: HUDModel
    @State private var builtIn = false

    private var tabs: [SegmentOption] {
        [SegmentOption(id: "own", title: "Свои · \(model.userEntries.count)"), SegmentOption(id: "builtin", title: "Встроенные")]
    }

    var body: some View {
        PageBody {
            InkSegmented(options: tabs, selection: builtIn ? "builtin" : "own") { builtIn = $0 == "builtin" }
                .cascadeIn(0)
            if builtIn {
                builtInLists
            } else {
                ownLists
            }
        }
    }

    @ViewBuilder private var ownLists: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                InkField(placeholder: "Домен, IP или подсеть", text: $model.listInput, symbol: "plus", pasteAsList: true, onSubmit: model.addBypass)
                InkButton(title: "Обход", height: 36, enabled: model.canSubmitList) { model.addBypass() }
                PillButton(title: "Исключить", height: 36, enabled: model.canSubmitList) { model.addExclude() }
            }
            Menu {
                Button("Как обход") { model.importListFile(false) }
                Button("Как исключения") { model.importListFile(true) }
            } label: {
                Text("Выбрать файл…").font(NB.rowTitle).underline()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(model.busy)
        }
        .cascadeIn(1)
        VStack(alignment: .leading, spacing: 8) {
            GroupLabel(title: "Мои домены и адреса") { Caption(text: "\(model.userEntries.count)") }
            Card {
                if model.userEntries.isEmpty {
                    Text("Пока пусто. Добавьте домен или IP выше.")
                        .font(NB.body).foregroundStyle(NB.t2)
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                ForEach(Array(model.userEntries.enumerated()), id: \.element.id) { i, entry in
                    if i > 0 { RowDivider(inset: 12) }
                    HStack(spacing: 10) {
                        Text(entry.value).font(NB.mono(12.5)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        Spacer(minLength: 8)
                        InkBadge(text: entry.badge, filled: entry.isBypass)
                        Button { model.removeUserEntry(entry) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NB.t2)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                        .accessibilityLabel("Убрать \(entry.value)")
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                }
            }
        }
        .cascadeIn(2)
    }

    @ViewBuilder private var builtInLists: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupLabel(title: "Встроенные списки") {
                Button(model.updatingLists ? "Обновление…" : "Обновить") { model.updateLists() }
                    .buttonStyle(.plain)
                    .font(NB.rowTitle)
                    .disabled(!model.canUpdateLists)
            }
            Card {
                ForEach(Array(model.lists.enumerated()), id: \.element.id) { i, list in
                    if i > 0 { RowDivider() }
                    Button { model.openList(list.id) } label: {
                        InkRow(symbol: list.external ? "arrow.up.right.square" : "doc.text", title: list.title) {
                            RowValue(text: list.lines > 0 ? "\(list.lines)" : list.detail, chevron: true)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .cascadeIn(1)
    }
}

struct EditorPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 14) {
            LineNumberedEditor(text: $model.editorText, caret: $model.editorCaret)
                .clipShape(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).strokeBorder(NB.sep, lineWidth: 1))
                .frame(maxHeight: .infinity)
                .cascadeIn(0)
            HStack(spacing: 10) {
                Caption(text: "Строка \(model.editorCaret.line), столбец \(model.editorCaret.column)")
                Spacer()
                if model.editorIsUserList {
                    PillButton(title: "Выбрать файл…", enabled: !model.busy) { model.importEditorFile() }
                }
                PillButton(title: "Отмена") {
                    model.editorText = model.editorOriginal
                    withAnimation(Motion.cascade) { model.goBack() }
                }
                InkButton(title: "Сохранить", enabled: !model.busy && model.editorDirty) {
                    model.saveList()
                    model.editorOriginal = model.editorText
                }
            }
            .cascadeIn(1)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 24)
    }
}

// MARK: - Способы

struct MethodsPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        PageBody {
            current.cascadeIn(0)
            Card {
                InkRow(symbol: "globe", title: "Ещё сайт для проверки") {
                    InkField(placeholder: "example.com", text: $model.extraHost, height: 30)
                        .frame(maxWidth: 240)
                }
            }
            .cascadeIn(1)
            if model.hasTestPanel {
                results.cascadeIn(1)
            }
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel(title: "Все способы") { Caption(text: "\(model.strategyCount)") }
                Card {
                    ForEach(Array(model.strategies.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { RowDivider(inset: 12) }
                        Button { model.selectStrategy(s.id) } label: {
                            HStack {
                                Text(s.name).font(NB.rowTitle).lineLimit(1)
                                Spacer()
                                CheckCircle(on: s.id == model.selectedStrategyID)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy || model.testing)
                    }
                }
            }
            .cascadeIn(2)
        }
    }

    /// Ink block with the current method.
    private var current: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Сейчас").font(NB.secondary).foregroundStyle(NB.onInk2)
            Text(model.strategyName)
                .font(NB.rounded(24))
                .foregroundStyle(NB.onInk)
                .lineLimit(1)
                .id(model.strategyName)
                .transition(.blurTitle)
            if model.testing {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NB.onInk.opacity(0.2))
                            Capsule().fill(NB.onInk).frame(width: max(6, geo.size.width * model.testFraction))
                                .animation(Motion.easeOut(0.4), value: model.testFraction)
                        }
                    }
                    .frame(height: 4)
                    Text(model.testProgress.isEmpty ? " " : model.testProgress)
                        .font(NB.secondary).foregroundStyle(NB.onInk2).monospacedDigit()
                }
            }
            InkButton(title: model.testing && !model.testIsSmart ? model.testTitle : "Проверить все", inverted: true, enabled: model.fullTestEnabled) {
                model.testStrategies()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(NB.ink))
        .animation(Motion.cascade, value: model.strategyName)
        .animation(Motion.cascade, value: model.testing)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupLabel(title: "Результаты проверки") {
                if model.applyBestEnabled {
                    InkButton(title: model.applyBestTitle, height: 26) { model.applyBest() }
                }
            }
            Card {
                ForEach(Array(model.testRows.enumerated()), id: \.element.id) { i, row in
                    if i > 0 { RowDivider(inset: 12) }
                    Button { model.applyTestRow(row.name) } label: {
                        HStack {
                            Text(row.name).font(NB.rowTitle).lineLimit(1)
                            if row.isBest { InkBadge(text: "лучший", filled: true) }
                            Spacer()
                            Text(row.score).font(NB.body).foregroundStyle(NB.t2).monospacedDigit()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busy || model.testing)
                }
                if model.testRows.isEmpty {
                    Text(model.testing ? "Проверяем…" : model.testBest)
                        .font(NB.body).foregroundStyle(NB.t2)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
    }
}

// MARK: - Диагностика

struct DiagnosticsPage: View {
    @ObservedObject var model: HUDModel

    private var journal: [LogLine] { Array(model.logLines.suffix(model.page == .logs ? 400 : 14)) }

    var body: some View {
        PageBody {
            if model.page != .logs {
                VStack(alignment: .leading, spacing: 8) {
                    GroupLabel("Проверка")
                    Card {
                        if model.diagnostics.isEmpty {
                            HStack(spacing: 10) {
                                if model.diagnosticsRunning { ArcSpinner() }
                                Text(model.diagnosticsRunning ? "Проверяем систему…" : "Проверка ещё не запускалась")
                                    .font(NB.body).foregroundStyle(NB.t2)
                            }
                            .frame(maxWidth: .infinity, minHeight: 56)
                        }
                        DnsDiagnosticRow(model: model)
                        ForEach(Array(model.diagnostics.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { RowDivider(inset: 12) }
                            DiagnosticRow(item: item)
                                .cascadeIn(i)
                        }
                    }
                }
                .cascadeIn(0)
            }
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel(title: "Журнал") {
                    if model.page != .logs {
                        Button("Весь журнал") { model.openLogs() }
                            .buttonStyle(.plain).font(NB.rowTitle)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    if journal.isEmpty {
                        Text("Пусто").font(NB.mono(11.5)).foregroundStyle(NB.termText2)
                    }
                    ForEach(Array(journal.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(line.time).foregroundStyle(NB.termText2)
                            Text(line.text).foregroundStyle(NB.termText).lineLimit(model.page == .logs ? nil : 1)
                        }
                        .font(NB.mono(11.5))
                    }
                }
                .textSelection(.enabled)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.term))
            }
            .cascadeIn(1)
            HStack(spacing: 10) {
                InkButton(title: "Проверить снова", enabled: !model.diagnosticsRunning) { model.openDiagnostics() }
                PillButton(title: "Скопировать журнал") { model.copyLogs() }
                PillButton(title: "Скопировать отчёт", enabled: !model.diagnostics.isEmpty) { model.copyDiagnostics() }
                Spacer()
                Button("Сообщить о проблеме") { model.openIssue() }
                    .buttonStyle(.plain).font(NB.rowTitle).underline()
            }
            .cascadeIn(2)
        }
    }
}

struct DiagnosticRow: View {
    let item: DiagnosticItem

    private var value: String {
        let pieces = item.detail.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return pieces.last ?? ""
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(item.name).font(NB.rowTitle).lineLimit(1)
            Spacer(minLength: 12)
            Text(value)
                .font(NB.body)
                .foregroundStyle(NB.t2)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
            ZStack {
                if item.isFail || item.isWarn {
                    Circle().fill(NB.ink)
                    Text("!").font(.system(size: 11, weight: .heavy)).foregroundStyle(NB.onInk)
                } else {
                    CheckCircle(on: true)
                }
            }
            .frame(width: 18, height: 18)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
    }
}

// MARK: - Настройки

struct SettingsPage: View {
    @ObservedObject var model: HUDModel

    private static let gameModes = [
        SegmentOption(id: "off", title: "Выкл"),
        SegmentOption(id: "games", title: "Игры"),
        SegmentOption(id: "wide", title: "Широкий"),
    ]

    var body: some View {
        PageBody {
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel("Обход")
                Card {
                    InkRow(symbol: "square.stack.3d.up.fill", title: "Адреса обхода") {
                        InkSegmented(options: SegmentOption.presets, selection: model.ipsetMode, enabled: !model.busy, select: model.selectIPSet)
                    }
                    RowDivider()
                    InkRow(symbol: "pause.fill", title: "Автопауза при VPN") {
                        NimbusSwitch(isOn: model.autoPauseVpn, action: model.toggleAutoPause)
                    }
                    if model.hasVpnWarning {
                        Text(model.vpnWarning)
                            .font(NB.secondary).foregroundStyle(NB.t2)
                            .padding(.leading, 44).padding(.trailing, 12).padding(.bottom, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    RowDivider()
                    InkRow(symbol: "hand.raised.fill", title: "Не трогать") {
                        InkField(placeholder: "IP или сеть через запятую", text: $model.leaveAlone, height: 30, onSubmit: model.commitLeaveAlone)
                            .frame(maxWidth: 260)
                    }
                }
            }
            .cascadeIn(0)
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel("Приложение")
                Card {
                    InkRow(symbol: "power", title: "Открывать при входе") {
                        NimbusSwitch(isOn: model.loginEnabled, action: model.toggleLogin)
                    }
                    RowDivider()
                    InkRow(symbol: "exclamationmark.bubble", title: "Сообщать о сбое") {
                        NimbusSwitch(isOn: model.reportFaults, action: model.toggleReportFaults)
                    }
                }
            }
            .cascadeIn(1)
            VStack(alignment: .leading, spacing: 8) {
                GroupLabel("О программе")
                Card {
                    InkRow(symbol: "info", title: "Версия") {
                        if model.updating {
                            ArcSpinner()
                        } else if model.canInstallUpdate {
                            InkButton(title: "Установить " + model.versionTitle, height: 26) { model.installUpdate() }
                        } else {
                            RowValue(text: model.appVersion)
                        }
                    }
                    RowDivider()
                    Button(action: model.openGitHub) {
                        InkRow(symbol: "chevron.left.forwardslash.chevron.right", title: "GitHub") {
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).foregroundStyle(NB.line)
                        }
                    }
                    .buttonStyle(.plain)
                    RowDivider()
                    Button(action: model.openIssue) {
                        InkRow(symbol: "exclamationmark.bubble.fill", title: "Сообщить о проблеме") {
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).foregroundStyle(NB.line)
                        }
                    }
                    .buttonStyle(.plain)
                    RowDivider()
                    Button(action: model.quit) {
                        InkRow(symbol: "xmark", title: "Выйти из Nimbus")
                    }
                    .buttonStyle(.plain)
                }
            }
            .cascadeIn(2)
        }
    }
}

// MARK: - DNS

struct DnsRemarkRow: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        Card {
            HStack(spacing: 10) {
                Text("Есть замечание: DNS подменяется").font(NB.rowTitle)
                Spacer()
                PillButton(title: "Как сменить DNS") { model.openDnsSettings() }
                PillButton(title: "Проверить DNS", enabled: model.dns != .checking) { model.checkDns() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }
}

struct DnsDiagnosticRow: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("DNS").font(NB.rowTitle)
                Spacer(minLength: 12)
                Text(model.dns.text).font(NB.body).foregroundStyle(NB.t2)
                if model.dns == .substituted {
                    PillButton(title: "Как сменить DNS", height: 26) { model.openDnsSettings() }
                }
                if model.dns == .checking {
                    ArcSpinner(size: 16)
                } else {
                    PillButton(title: "Проверить", height: 26) { model.checkDns() }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if !model.diagnostics.isEmpty { RowDivider(inset: 12) }
        }
    }
}

/// «Сообщать о сбое»: shown on a fault, opens the same issue page as «Сообщить о проблеме» when clicked.
struct FaultOffer: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        HStack(spacing: 10) {
            Text("Сбой").font(NB.rowTitle)
            InkButton(title: "Сообщить о проблеме", height: 28) {
                model.dismissFaultOffer()
                model.openIssue()
            }
            PillButton(title: "Закрыть", height: 28) { model.dismissFaultOffer() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.card))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }
}

// MARK: - Игры

struct GamesPage: View {
    @ObservedObject var model: HUDModel

    private static let gameModes = [
        SegmentOption(id: "games", title: "Игры"),
        SegmentOption(id: "wide", title: "Широкий"),
    ]

    var body: some View {
        PageBody {
            VStack(alignment: .leading, spacing: 8) {
                Card {
                    InkRow(symbol: "gamecontroller.fill", title: "Обход для игр") {
                        NimbusSwitch(isOn: model.gameFilterOn, enabled: !model.busy && !model.testing) { model.toggleGameFilter() }
                    }
                    if model.gameFilterOn {
                        RowDivider()
                        InkRow(symbol: "slider.horizontal.3", title: "Режим") {
                            InkSegmented(options: Self.gameModes, selection: model.gameFilterMode, enabled: !model.busy && !model.testing, select: model.selectGameFilter)
                        }
                    }
                }
            }
            .cascadeIn(0)
        }
    }
}
