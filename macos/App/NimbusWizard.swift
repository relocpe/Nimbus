import AppKit
import SwiftUI

/// First run: intro, system check with DNS, strategy pick.
final class WizardModel: ObservableObject {
    /// Step 3 starts the pick by itself; reaching it counts as done, so closing there won't bring the wizard back.
    @Published var step = 1 {
        didSet {
            guard step == 3, oldValue != 3 else { return }
            finished = true
            guard !pickStarted else { return }
            pickStarted = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.startPick() }
        }
    }
    private var pickStarted = false
    @Published var vpnText = "Проверяем…"
    @Published var dns: DnsVerdict = .checking
    var finished = false

    var startPick: () -> Void = {}
    var openDnsSettings: () -> Void = {}
    var close: () -> Void = {}

    func check() {
        vpnText = "Проверяем…"
        dns = .checking
        DispatchQueue.global().async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/sbin/ifconfig")
            proc.arguments = ["-l"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            var tunnels: [String] = []
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                tunnels = text.split(separator: " ").map(String.init).filter { TunnelProbe.isTunnelName($0) && $0 != "utun50" }
            }
            DispatchQueue.main.async { self.vpnText = tunnels.isEmpty ? "Не найден" : "Найден" }
        }
        Task {
            let verdict = await DnsSubstitution.run()
            await MainActor.run { self.dns = verdict }
        }
    }
}

final class WizardWindowController: NSObject, NSWindowDelegate {
    let model = WizardModel()
    private var window: NSWindow?
    var onClose: (Bool) -> Void = { _ in }

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered, defer: false)
            w.title = "Nimbus"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: WizardView(wizard: model, hud: hud))
            w.center()
            w.delegate = self
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    let hud: HUDModel
    init(hud: HUDModel) { self.hud = hud }

    var isVisible: Bool { window?.isVisible ?? false }
    func closeWindow() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        onClose(model.finished)
    }
}

struct WizardView: View {
    @ObservedObject var wizard: WizardModel
    @ObservedObject var hud: HUDModel

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(wizard.step)")
                    .font(.system(size: 150, weight: .bold, design: .rounded))
                    .foregroundStyle(NB.t1)
                    .contentTransition(.numericText())
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { i in
                        Capsule()
                            .fill(i == wizard.step ? NB.ink : NB.line)
                            .frame(width: i == wizard.step ? 34 : 6, height: 6)
                    }
                }
                .padding(.leading, 8)
                .animation(Motion.cascade, value: wizard.step)
                Spacer()
            }
            .frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 20) {
                Group {
                    switch wizard.step {
                    case 1: intro
                    case 2: check
                    default: pick
                    }
                }
                Spacer()
                HStack {
                    if wizard.step > 1 {
                        PillButton(title: "Назад") { wizard.step -= 1 }
                    }
                    Spacer()
                    if wizard.step == 3 && !hud.testing && hud.testBest.isEmpty {
                        PillButton(title: "Готово") {
                            wizard.finished = true
                            wizard.close()
                        }
                    } else {
                        InkButton(title: wizard.step == 1 ? "Начать" : wizard.step == 2 ? "Продолжить" : "Готово",
                                  enabled: !(wizard.step == 3 && hud.testing)) {
                            if wizard.step < 3 {
                                wizard.step += 1
                                if wizard.step == 2 { wizard.check() }
                            } else {
                                wizard.finished = true
                                wizard.close()
                            }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .padding(32)
        .frame(width: 720, height: 500)
        .background(NB.page)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Это Nimbus").font(.system(size: 40, weight: .bold, design: .rounded)).padding(.bottom, 14)
            introRow("Одна кнопка в строке меню")
            introRow("Сам подберёт способ")
            introRow("Ничего не отправляет")
        }
    }

    private func introRow(_ text: String) -> some View {
        Text(text).font(NB.rowTitle)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).fill(NB.card))
            .overlay(RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous).strokeBorder(NB.cardStroke, lineWidth: 1))
    }

    private var check: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Проверим систему").font(.system(size: 40, weight: .bold, design: .rounded)).padding(.bottom, 14)
            Card {
                checkRow("Права администратора", value: "macOS спросит пароль при включении")
                RowDivider(inset: 12)
                checkRow("VPN", value: wizard.vpnText)
                RowDivider(inset: 12)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("DNS").font(NB.rowTitle)
                        if wizard.dns == .substituted {
                            Text("Провайдер подменяет адреса").font(NB.body).foregroundStyle(NB.t2)
                        }
                    }
                    Spacer()
                    if wizard.dns == .substituted {
                        PillButton(title: "Как сменить", height: 28) { wizard.openDnsSettings() }
                    }
                    Text(wizard.dns.text).font(NB.body).foregroundStyle(NB.t2)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
        }
    }

    private func checkRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title).font(NB.rowTitle)
            Spacer()
            Text(value).font(NB.body).foregroundStyle(NB.t2)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
    }

    private var pick: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Подбираем способ").font(.system(size: 40, weight: .bold, design: .rounded)).padding(.bottom, 14)
            if !hud.testing && hud.testBest.isEmpty {
                InkButton(title: "Подобрать") { wizard.startPick() }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(hud.testing ? (hud.testProgress.isEmpty ? "Подготовка" : hud.testProgress) : (hud.testBest.isEmpty ? "Ещё не запускали" : hud.strategyName))
                            .font(NB.rowTitle).lineLimit(1)
                        Spacer()
                        Text(pickCount).font(NB.body).monospacedDigit().foregroundStyle(NB.t2)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NB.line.opacity(0.3))
                            Capsule().fill(NB.ink).frame(width: geo.size.width * hud.testFraction)
                        }
                    }
                    .frame(height: 6)
                    if !hud.testing && !hud.testBest.isEmpty {
                        Text(hud.testBest).font(NB.body).foregroundStyle(NB.t2).lineLimit(2)
                    }
                }
                .padding(16)
            }
            Text("Окно можно закрыть").font(NB.body).foregroundStyle(NB.t2)
        }
    }

    private var pickCount: String {
        // progress lines look like «Стратегия 9/24: …»
        guard let range = hud.testProgress.range(of: #"\d+\s*/\s*\d+"#, options: .regularExpression) else { return "" }
        return hud.testProgress[range].replacingOccurrences(of: "/", with: "из")
    }
}

