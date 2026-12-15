import AppKit
import SwiftUI

/// Full window opened from the compact menu bar: Dictator-style sidebar, Signal tokens, SF Symbols.

final class ShellController {
    private let model: HUDModel
    private var window: NSWindow?
    private var hosting: NSHostingController<NimbusShellView>?

    init(model: HUDModel) {
        self.model = model
    }

    var isVisible: Bool { window?.isVisible == true }

    func show(_ page: ShellPage) {
        model.shellPage = page
        if page == .lists { model.page = .lists }
        if window == nil {
            let root = NimbusShellView(model: model)
            let host = NSHostingController(rootView: root)
            host.sizingOptions = []
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: NB.shellWidth, height: NB.shellHeight),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.title = "Nimbus"
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.isReleasedWhenClosed = false
            win.contentViewController = host
            win.minSize = NSSize(width: 760, height: 520)
            win.setContentSize(NSSize(width: NB.shellWidth, height: NB.shellHeight))
            win.center()
            window = win
            hosting = host
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct NimbusShellView: View {
    @ObservedObject var model: HUDModel
    @Namespace private var navSpace
    @State private var landing: CGFloat = 1

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: NB.sidebarWidth)
                .background(NB.panel)
            Rectangle().fill(NB.divider).frame(width: 1)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NB.solid)
        }
        .frame(minWidth: 760, minHeight: 520)
        .environment(\.panelChrome, .shell)
        .environment(\.panelActive, true)
        .foregroundStyle(NB.t1)
        .font(NB.body)
        .preferredColorScheme(nil)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 36)
            ForEach(sidebarSections, id: \.title) { section in
                Text(section.title)
                    .font(NB.overline)
                    .foregroundStyle(NB.t3)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                ForEach(section.pages, id: \.self) { page in
                    sidebarRow(page).reveal(page.revealIndex)
                }
            }
            Spacer(minLength: 12)
            sidebarStatus
                .padding(12)
        }
    }

    private var sidebarSections: [(title: String, pages: [ShellPage])] {
        [
            ("Обход", [.overview, .lists, .strategies]),
            ("Система", [.diagnostics, .settings]),
        ]
    }

    private func sidebarRow(_ page: ShellPage) -> some View {
        let on = model.shellPage == page
        return Button {
            choose(page)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if on {
                        Image(systemName: page.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(NB.solid)
                    } else {
                        NavTile(symbol: page.icon, size: 20)
                            .modifier(IconFlight(id: page.rawValue, ns: navSpace, source: true))
                    }
                }
                .frame(width: 20, height: 20)
                Text(page.title)
                    .font(NB.label)
                    .foregroundStyle(on ? NB.solid : NB.t1)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background {
                if on {
                    Capsule().fill(NB.t1).matchedGeometryEffect(id: "nav-selection", in: navSpace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Capsule slides to the new row. The row's tile flies into the header, then the header tile settles.
    private func choose(_ page: ShellPage) {
        guard page != model.shellPage else { return }
        landing = Motion.reduce ? 1 : 0.46
        withAnimation(Motion.selection()) {
            model.shellPage = page
            if page == .lists { model.page = .lists }
            if page == .diagnostics { model.runDiagnostics() }
        }
        withAnimation(Motion.flight) { landing = Motion.reduce ? 1 : 1.10 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(Motion.pop) { landing = 1 }
        }
    }

    private var sidebarStatus: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.running ? NB.t1 : Color.clear)
                .overlay(Circle().strokeBorder(NB.t1, lineWidth: 1.5))
                .frame(width: 10, height: 10)
            Text(model.running ? "Работает" : "Выключен")
                .font(NB.caption)
                .foregroundStyle(NB.t1)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NB.border, lineWidth: 1)
        )
    }

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.shellPage != .lists || model.page != .editor {
                shellHeader
            }
            Group {
                switch model.shellPage {
                case .overview: OverviewPage(model: model)
                case .lists:
                    if model.page == .editor {
                        EditorPage(model: model)
                    } else {
                        ListsPage(model: model)
                    }
                case .strategies: StrategiesPage(model: model)
                case .diagnostics: DiagnosticsPage(model: model)
                case .settings: WindowSettingsPage(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.top, 28)
    }

    private var shellHeader: some View {
        HStack(spacing: 12) {
            NavTile(symbol: model.shellPage.icon, size: 32, ink: true)
                .scaleEffect(landing)
                .modifier(IconFlight(id: model.shellPage.rawValue, ns: navSpace, source: false))
            Text(model.shellPage.title).font(NB.display).foregroundStyle(NB.t1)
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }
}

/// Position link so the sidebar tile flies into the header tile. Reduce Motion keeps both in place.
private struct IconFlight: ViewModifier {
    let id: String
    let ns: Namespace.ID
    let source: Bool

    func body(content: Content) -> some View {
        if Motion.reduce {
            content
        } else {
            content.matchedGeometryEffect(id: "nav-" + id, in: ns, properties: .position, isSource: source)
        }
    }
}

/// Sidebar glyph sits in a small tile. The selected row drops the tile; the header keeps an ink tile.
private struct NavTile: View {
    let symbol: String
    var size: CGFloat = 20
    var ink = false

    var body: some View {
        RoundedRectangle(cornerRadius: size >= 28 ? 10 : 6, style: .continuous)
            .fill(ink ? NB.t1 : NB.card)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(ink ? NB.solid : NB.t1)
            )
            .accessibilityHidden(true)
    }
}

private extension ShellPage {
    var revealIndex: Int {
        switch self {
        case .overview: return 0
        case .lists: return 1
        case .strategies: return 2
        case .diagnostics: return 3
        case .settings: return 4
        }
    }
}

struct OverviewPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                statusBanner
                section("Сервисы", trailing: probeLabel) {
                    HStack(spacing: 10) {
                        overviewTile(name: "Discord", symbol: "bubble.left.and.bubble.right", health: model.discord, ms: model.discordMs)
                        overviewTile(name: "YouTube", symbol: "play.rectangle", health: model.youtube, ms: model.youtubeMs)
                    }
                }
                section("Способ") {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(NB.card)
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 14))
                                .foregroundStyle(NB.t1)
                        }
                        .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Текущий").font(NB.label)
                            Text(model.strategyName)
                                .font(NB.caption)
                                .foregroundStyle(NB.t2)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        PanelButton(title: "Сменить", height: 28, action: { model.openShell(.strategies) })
                        PickButton(title: model.autoTitle, hint: "⌘F", accent: model.phase == .problem, enabled: model.findEnabled, action: model.findAndApply)
                    }
                    .padding(12)
                    .background(NB.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if model.discord == .bad || model.youtube == .bad || model.hasVpnWarning {
                    section("Диагностика") {
                        HStack {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(NB.warn)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Есть замечание").font(NB.label)
                                Text(model.hasVpnWarning ? model.vpnWarning : "Сервис не отвечает")
                                    .font(NB.caption)
                                    .foregroundStyle(NB.t2)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            PanelButton(title: "Открыть", height: 28, action: { model.openShell(.diagnostics) })
                        }
                        .padding(12)
                        .background(NB.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private var probeLabel: String {
        if let placeholder = model.probePlaceholder, !placeholder.isEmpty { return placeholder }
        return ""
    }

    private var statusBanner: some View {
        HStack(spacing: 14) {
            Circle()
                .strokeBorder(Color.white.opacity(0.85), lineWidth: 2)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.running ? "Работает" : "Выключен")
                    .font(NB.display)
                    .foregroundStyle(.white)
                if model.running {
                    RunningText(started: model.engineStarted)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            Spacer(minLength: 8)
            Button(action: model.performToggle) {
                Text(model.running ? "Выключить" : "Включить")
                    .font(NB.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black))
    }

    private func section<Content: View>(_ title: String, trailing: String = "", @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(NB.caption).foregroundStyle(NB.t3)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing).font(NB.caption).foregroundStyle(NB.t3)
                }
            }
            content()
        }
    }

    private func overviewTile(name: String, symbol: String, health: ServiceHealth, ms: Int?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(NB.t2).frame(width: 16, height: 16)
                Text(name).font(NB.caption).foregroundStyle(NB.t2)
            }
            Group {
                switch health {
                case .ok: Text(ms.map { "\($0) мс" } ?? "—").foregroundStyle(NB.t1)
                case .bad: Text("нет ответа").foregroundStyle(NB.warn)
                case .off: Text("—").foregroundStyle(NB.t3)
                case .checking, .unknown: Text("проверка").foregroundStyle(NB.t2)
                }
            }
            .font(NB.display)
            .monospacedDigit()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NB.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct StrategiesPage: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 2).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.strategyName).font(NB.display).foregroundStyle(.white).lineLimit(1)
                    Text("текущий способ").font(NB.caption).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Button(action: model.findAndApply) {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars").font(.system(size: 12))
                        Text(model.autoTitle).font(NB.label)
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Capsule().fill(.white))
                }
                .buttonStyle(.plain)
                .disabled(!model.findEnabled)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black))
            .padding(.horizontal, 24)

            HStack {
                Text("Все способы").font(NB.caption).foregroundStyle(NB.t3)
                Spacer()
                Text("\(model.strategies.count)").font(NB.caption).foregroundStyle(NB.t3).monospacedDigit()
            }
            .padding(.horizontal, 24)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.strategies, id: \.id) { strategy in
                        Button {
                            model.selectStrategy(strategy.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(strategy.name).font(NB.label).foregroundStyle(NB.t1).lineLimit(1)
                                    Text(strategy.id).font(NB.caption).foregroundStyle(NB.t3).lineLimit(1)
                                }
                                Spacer()
                                ZStack {
                                    Circle().strokeBorder(NB.control, lineWidth: 1.5).frame(width: 18, height: 18)
                                    if strategy.id == model.selectedStrategyID {
                                        Circle().fill(NB.t1).frame(width: 10, height: 10)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if strategy.id != model.strategies.last?.id {
                            NB.divider.frame(height: 1).padding(.leading, 16)
                        }
                    }
                }
                .background(NB.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
    }
}

struct WindowSettingsPage: View {
    @ObservedObject var model: HUDModel

    private var vpnLine: String {
        if model.hasVpnWarning { return model.vpnWarning }
        return model.vpnNote.isEmpty ? "VPN не обнаружен" : model.vpnNote
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                group("Обход") {
                    SettingsRow(stacked: true) {
                        Text("Адреса обхода")
                        ChipPicker(options: SegmentOption.presets, selection: model.ipsetMode, enabled: !model.busy, select: model.selectIPSet)
                    }
                    Hairline()
                    SettingsRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Автопауза при VPN")
                            Text(vpnLine)
                                .font(NB.caption)
                                .foregroundStyle(model.hasVpnWarning ? NB.warn : NB.t2)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        NimbusSwitch(isOn: model.autoPauseVpn, action: model.toggleAutoPause)
                    }
                    Hairline()
                    SettingsRow {
                        Text("Не трогать").fixedSize()
                        CapsuleField(placeholder: "IP или сеть", text: $model.leaveAlone, onSubmit: model.commitLeaveAlone)
                    }
                }
                group("Приложение") {
                    SettingsRow {
                        Text("Открывать при входе")
                        Spacer()
                        NimbusSwitch(isOn: model.loginEnabled, action: model.toggleLogin)
                    }
                    Hairline()
                    SettingsRow {
                        Text("Тема")
                        Spacer()
                        Text("Как в системе").font(NB.caption).foregroundStyle(NB.t3)
                    }
                }
                group("О программе") {
                    SettingsRow {
                        Text("Версия")
                        Spacer()
                        Text(model.appVersion.isEmpty ? model.versionTitle : model.appVersion)
                            .font(NB.caption)
                            .foregroundStyle(NB.t3)
                            .monospacedDigit()
                    }
                    Hairline()
                    Button(action: model.openGitHub) {
                        SettingsRow {
                            Text("Сообщить о проблеме")
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NB.t3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if model.canInstallUpdate || model.updating {
                        Hairline()
                        Button(action: model.installUpdate) {
                            SettingsRow {
                                Text(model.updating ? "Установка…" : model.versionTitle).lineLimit(1)
                                Spacer()
                                if model.updating { ArcSpinner() } else { Tag(text: "Установить", accent: true) }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!model.canInstallUpdate || model.updating)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(NB.caption).foregroundStyle(NB.t3)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 12)
                .background(NB.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
