import AppKit
import CryptoKit
import Foundation
import IOKit.pwr_mgt
import Security
import ServiceManagement
import SwiftUI

@_silgen_name("AuthorizationExecuteWithPrivileges")
private func executeWithPrivileges(
    _ authorization: AuthorizationRef,
    _ path: UnsafePointer<CChar>,
    _ flags: AuthorizationFlags,
    _ arguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>>,
    _ pipe: UnsafeMutablePointer<UnsafeMutablePointer<FILE>?>
) -> OSStatus

struct Strategy: Equatable {
    let id: String
    let name: String
}

struct GitHubRelease: Decodable {
    let tagName: String
    let draft: Bool?
    let prerelease: Bool?
    let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case draft
        case prerelease
        case assets
    }
}

struct GitHubReleaseAsset: Decodable {
    let name: String
    let downloadURL: URL
    let digest: String?

    enum CodingKeys: String, CodingKey {
        case name
        case downloadURL = "browser_download_url"
        case digest
    }
}

@main
struct NimbusMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let fileManager = FileManager.default
    private var statusItem: NSStatusItem!
    private let hudModel = HUDModel()
    private var hud: HUDController!
    private var window: NimbusWindowController!
    private var strategies: [Strategy] = []
    private var timer: Timer?
    private var updateTimer: Timer?
    private var busy = false
    private var testing = false
    private var cancellingTest = false
    private var checkingForUpdate = false
    private var updating = false
    private var availableRelease: GitHubRelease?
    private var authorization: AuthorizationRef?
    private var lastServiceProbe = Date.distantPast
    private var lastLayoutKey = ""
    private var statusMark: StatusMarkController?
    private let markOverride = MarkOverride(environment: ProcessInfo.processInfo.environment)
    private var engineWasRunning = false
    private var noticeTimer: Timer?
    private var loginChecked = false
    private var wizard: WizardWindowController?
    private let hadData = FileManager.default.fileExists(atPath: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ZapretMac", isDirectory: true).appendingPathComponent("selected-strategy").path)
    private var pausedByVpn = false
    private var lastVpnProbe = Date.distantPast
    private var vpnProbing = false
    private var startingSmartTest = false
    private let telegramService = TelegramService()
    private let lanProxy = LanProxyService()
    /// Keeps the Mac from idle sleep while the phone proxy is on; the display can still turn off.
    private var sleepAssertion: IOPMAssertionID = 0

    private func keepAwake(_ on: Bool) {
        if on {
            guard sleepAssertion == 0 else { return }
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "Nimbus: прокси для телефона" as CFString, &id) == kIOReturnSuccess {
                sleepAssertion = id
            }
        } else if sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }
    private let dnsResolver = DnsResolver()
    private let discordDebounce = FaultDebounce()
    private let youtubeDebounce = FaultDebounce()
    private var dnsGuardStarted = false
    private var dnsApplied = false
    private var dnsInterface = ""
    private var vpnActive = false
    private var asleep = false
    private var hiddenTicks = 0
    private var lastBackgroundProbe = Date()
    private var lastTelegramProbe = Date.distantPast
    private var lastErrorRaw = ""

    private let releaseURL = URL(string: "https://api.github.com/repos/relocpe/Nimbus/releases")!
    private let releaseAssetName = "Nimbus-macOS-universal.zip"

    private var dataRoot: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZapretMac", isDirectory: true)
    }

    private var payloadURL: URL {
        Bundle.main.resourceURL!.appendingPathComponent("Payload", isDirectory: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LegacyPanelSettings.clean()
        do {
            try initializeUserData()
            strategies = try loadStrategies()
        } catch {
            // showError is async; terminating right after it would quit before the alert is shown
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Nimbus"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        buildStatusItem()
        refreshHUD()
        migrateBundledPayloadIfNeeded()
        showPendingUpdateError()
        startExtras()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            // hidden and idle: every third tick is enough
            if !self.uiVisible && !self.testing && !self.busy && !self.updating {
                self.hiddenTicks += 1
                if self.hiddenTicks % 3 != 0 { return }
            } else {
                self.hiddenTicks = 0
            }
            self.refreshHUD()
        }
        checkForUpdate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.checkForUpdate()
        }
        showWizardIfFirstRun()
    }

    /// First launch only. Earlier installs already have a selected strategy and skip it.
    private func showWizardIfFirstRun() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "NimbusWizardDone") { return }
        if hadData {
            defaults.set(true, forKey: "NimbusWizardDone")
            return
        }
        showWizard()
    }

    private func showWizard() {
        if let wizard, wizard.isVisible { return }
        let controller = WizardWindowController(hud: hudModel)
        controller.model.startPick = { [weak self] in self?.hudModel.findAndApply() }
        controller.model.openDnsSettings = { [weak self] in self?.hudModel.openDnsSettings() }
        controller.model.close = { [weak controller] in controller?.closeWindow() }
        controller.onClose = { finished in
            if finished { UserDefaults.standard.set(true, forKey: "NimbusWizardDone") }
        }
        wizard = controller
        controller.show()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if hudModel.page == .editor && hudModel.editorDirty {
            return hudModel.confirmLeaveEditor() ? .terminateNow : .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopExtras()
        if let authorization {
            AuthorizationFree(authorization, [.destroyRights])
        }
    }

    private func initializeUserData() throws {
        let lists = dataRoot.appendingPathComponent("lists", isDirectory: true)
        try fileManager.createDirectory(at: lists, withIntermediateDirectories: true)
        let defaults = payloadURL.appendingPathComponent("default-lists", isDirectory: true)
        for name in try fileManager.contentsOfDirectory(atPath: defaults.path) {
            let target = lists.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: target.path) {
                try fileManager.copyItem(at: defaults.appendingPathComponent(name), to: target)
            }
        }
        refreshDefaultLists(in: lists, bundled: defaults)
        let strategyFile = dataRoot.appendingPathComponent("selected-strategy")
        if !fileManager.fileExists(atPath: strategyFile.path) {
            try writeState("general-simple-fake", to: strategyFile)
        }
        let ipsetFile = dataRoot.appendingPathComponent("ipset-mode")
        if !fileManager.fileExists(atPath: ipsetFile.path) {
            try writeState("none", to: ipsetFile)
        }
        let youtubeWsFile = dataRoot.appendingPathComponent("youtube-ws-mode")
        if !fileManager.fileExists(atPath: youtubeWsFile.path) {
            try writeState("ws-disorder", to: youtubeWsFile)
        }
        let autoPauseFile = dataRoot.appendingPathComponent("vpn-autopause")
        if !fileManager.fileExists(atPath: autoPauseFile.path) {
            try writeState("0", to: autoPauseFile)
        }
    }

    private func bundledEngineGeneration() -> String? {
        let url = payloadURL.appendingPathComponent("engine-generation")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func appliedEngineGeneration() -> String? {
        let url = dataRoot.appendingPathComponent("engine-generation")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// After installing a newer .app, sync bundled Payload (zapret2 / lists / lua) into the system location.
    private func migrateBundledPayloadIfNeeded() {
        guard let bundled = bundledEngineGeneration() else { return }
        let engineBinary = payloadURL.appendingPathComponent("bin/utunws2")
        guard fileManager.fileExists(atPath: engineBinary.path) else { return }
        if bundled == appliedEngineGeneration() { return }
        runPrivileged(script: "upgrade-payload.sh", arguments: [dataRoot.path], suppressErrorUI: true) { [weak self] failure in
            if let failure {
                // -60006 (cancelled password prompt) stays silent in showError
                self?.showError(failure)
                return
            }
            self?.showNotice("Обход обновлён")
        }
    }

    private func loadStrategies() throws -> [Strategy] {
        let text = try String(contentsOf: payloadURL.appendingPathComponent("strategies.tsv"), encoding: .utf8)
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", maxSplits: 1).map(String.init)
            return fields.count == 2 ? Strategy(id: fields[0], name: fields[1]) : nil
        }
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            statusMark = StatusMarkController(button: button, motionOverride: markOverride.motion)
            button.toolTip = "Nimbus"
            button.target = self
            button.action = #selector(toggleHUD)
            button.sendAction(on: [.leftMouseUp])
        }
        hud = HUDController(model: hudModel)
        window = NimbusWindowController(model: hudModel)
        installEditMenu()
        hudModel.openWindow = { [weak self] page in self?.openWindow(page) }
        hudModel.openIssue = { [weak self] in self?.openIssue() }
        hudModel.checkDns = { [weak self] in self?.checkDns() }
        hudModel.openDnsSettings = {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") { NSWorkspace.shared.open(url) }
        }
        hudModel.toggleReportFaults = { [weak self] in self?.toggleReportFaults() }
        hudModel.dismissFaultOffer = { [weak self] in self?.hudModel.faultOfferDismissed = true }
        hudModel.reportFaults = UserDefaults.standard.bool(forKey: "NimbusReportFaults")
        hudModel.selectGameFilter = { [weak self] mode in self?.selectGameFilter(mode: mode) }
        hudModel.toggleGameFilter = { [weak self] in self?.toggleGameFilter() }
        hudModel.toggleService = { [weak self] in self?.toggleService() }
        hudModel.selectStrategy = { [weak self] id in self?.selectStrategy(id: id) }
        hudModel.selectIPSet = { [weak self] mode in self?.selectIPSet(mode: mode) }
        hudModel.toggleLogin = { [weak self] in self?.toggleLoginItem() }
        hudModel.testStrategies = { [weak self] in self?.testStrategies() }
        hudModel.applyBest = { [weak self] in self?.applyBestStrategy() }
        hudModel.applyTestRow = { [weak self] name in self?.applyNamedStrategy(name) }
        hudModel.openLists = { [weak self] in self?.openListsPage() }
        hudModel.openList = { [weak self] name in self?.openList(name) }
        hudModel.saveList = { [weak self] in self?.saveCurrentList() }
        hudModel.openLogs = { [weak self] in self?.openLogsPage() }
        hudModel.copyLogs = { [weak self] in self?.copyLogs() }
        hudModel.restartService = { [weak self] in self?.restartService() }
        hudModel.openGitHub = { [weak self] in self?.openGitHub() }
        hudModel.installUpdate = { [weak self] in self?.installUpdate() }
        hudModel.findAndApply = { [weak self] in self?.findAndApply() }
        hudModel.updateLists = { [weak self] in self?.updateLists() }
        hudModel.openDiagnostics = { [weak self] in self?.openDiagnosticsPage() }
        hudModel.copyDiagnostics = { [weak self] in self?.copyDiagnosticsReport() }
        hudModel.toggleAutoPause = { [weak self] in self?.toggleAutoPause() }
        hudModel.leaveAlone = loadLeaveAlone()
        hudModel.leaveAloneChanged = { [weak self] text in self?.leaveAloneChanged(text) }
        hudModel.commitLeaveAlone = { [weak self] in
            guard let self else { return }
            self.leaveAloneWork?.cancel()
            self.saveLeaveAlone(self.hudModel.leaveAlone, normalizeField: true)
        }
        hudModel.addBypass = { [weak self] in self?.addListEntry(exclude: false) }
        hudModel.addExclude = { [weak self] in self?.addListEntry(exclude: true) }
        hudModel.removeUserEntry = { [weak self] entry in self?.removeListEntry(entry) }
        hudModel.importListFile = { [weak self] exclude in self?.importListFile(exclude: exclude) }
        hudModel.importEditorFile = { [weak self] in self?.importEditorFile() }
        hudModel.quit = { [weak self] in self?.quitApp() }
        hudModel.uninstall = { [weak self] in self?.uninstallApp() }
        hudModel.onShown = { [weak self] in self?.probeServices(force: true) }
        hudModel.recheckServices = { [weak self] in self?.probeServices(force: true) }
        hudModel.dismissNotice = { [weak self] in self?.dismissNotice() }
        hudModel.openMethods = { [weak self] in self?.openWindow(.more) }
        hudModel.copyReport = { [weak self] in self?.copyErrorReport() }
        hudModel.showTestError = { [weak self] row in self?.showTestError(row) }
        hudModel.confirmLeaveEditor = { [weak self] in self?.confirmLeaveEditor() ?? true }
        hudModel.toggleTelegram = { [weak self] in self?.toggleTelegram() }
        hudModel.connectTelegram = { [weak self] in self?.connectTelegram() }
        hudModel.copyTelegramLink = { [weak self] in self?.copyTelegramLink() }
        hudModel.commitTelegramPort = { [weak self] in self?.commitTelegramPort() }
        hudModel.toggleEncryptedDns = { [weak self] in self?.toggleEncryptedDns() }
        hudModel.toggleLanProxy = { [weak self] in self?.toggleLanProxy() }
        hudModel.copyLanProxy = { [weak self] in self?.copyLanProxy() }
        hudModel.checkSite = { [weak self] in self?.checkSite() }
        hudModel.addSiteToList = { [weak self] in self?.addSiteToList() }
    }

    /// Someone can see the state: the popover or the window.
    private var uiVisible: Bool { hud.isVisible || window.isVisible }

    private func openWindow(_ page: HUDPage) {
        hud.close()
        switch page {
        case .lists:
            hudModel.lists = listInfos()
            hudModel.userEntries = loadUserEntries()
        case .logs, .diagnostics:
            loadLogs()
        default:
            break
        }
        window.show(page)
        refreshHUD()
        probeServices(force: true)
    }

    /// An agent app has no menu bar, but text fields need the Edit shortcuts (⌘X ⌘C ⌘V ⌘A ⌘Z) and ⌘W.
    private func installEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Выйти из Nimbus", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Правка")
        edit.addItem(withTitle: "Отменить", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Повторить", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Скопировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Выбрать все", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Окно")
        windowMenu.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
    }

    private var dnsRunning = false
    private var wasProblem = false

    private func checkDns() {
        guard !dnsRunning else { return }
        dnsRunning = true
        hudModel.dns = .checking
        Task { [weak self] in
            let verdict = await DnsSubstitution.run()
            await MainActor.run {
                guard let self else { return }
                self.dnsRunning = false
                self.hudModel.dns = verdict
            }
        }
    }

    private func toggleReportFaults() {
        hudModel.reportFaults.toggle()
        UserDefaults.standard.set(hudModel.reportFaults, forKey: "NimbusReportFaults")
    }

    private func openIssue() {
        if let url = URL(string: "https://github.com/relocpe/Nimbus/issues/new") {
            NSWorkspace.shared.open(url)
        }
    }

    private static let gameModes = ["off", "games", "wide"]
    private static let lastGameModeKey = "NimbusLastGameMode"

    private var gameFilterMode: String {
        let mode = readState(from: dataRoot.appendingPathComponent("game-filter"))
        return Self.gameModes.contains(mode) ? mode : "off"
    }

    /// Same file run.sh reads. Game profiles match the main ipset (plus the user one next to it), so with
    /// «Только списки» they would catch nothing: switch to «Стандартные», as on Windows.
    private func selectGameFilter(mode: String) {
        guard !testing, Self.gameModes.contains(mode) else { return }
        do {
            var switchedPreset = false
            if mode != "off" {
                UserDefaults.standard.set(mode, forKey: Self.lastGameModeKey)
                if hudModel.ipsetMode == "none" {
                    try writeState("loaded", to: dataRoot.appendingPathComponent("ipset-mode"))
                    switchedPreset = true
                }
            }
            try writeState(mode, to: dataRoot.appendingPathComponent("game-filter"))
            refreshHUD()
            if isRunning() { statusMark?.userRestartedChecking() }
            applyIfRunning()
            if switchedPreset {
                showNotice("Адреса обхода переключены на «Стандартные»: без списка IP игровой фильтр не сработает.")
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    /// «Обход для игр»: on = the last mode picked (Игры by default), off = Выкл.
    private func toggleGameFilter() {
        if gameFilterMode != "off" {
            selectGameFilter(mode: "off")
        } else {
            let last = UserDefaults.standard.string(forKey: Self.lastGameModeKey) ?? "games"
            selectGameFilter(mode: last == "wide" ? "wide" : "games")
        }
    }

    @objc private func toggleHUD() {
        guard let button = statusItem.button else { return }
        if !hud.isVisible { refreshHUD() }
        statusMark?.click()
        hud.toggle(relativeTo: button)
    }

    private func refreshHUD() {
        guard statusItem != nil else { return }
        let running = isRunning()
        let selectedStrategy = readState(from: dataRoot.appendingPathComponent("selected-strategy"))
        let selectedIPSet = readState(from: dataRoot.appendingPathComponent("ipset-mode"))
        hudModel.update(\.running, running)
        dnsResolver.engineActive = running
        hudModel.update(\.busy, busy)
        if !busy { hudModel.update(\.switchIntent, nil) }
        hudModel.update(\.appVersion, displayVersion(currentVersion))
        if running != engineWasRunning || (running && hudModel.engineStarted == nil) {
            engineWasRunning = running
            hudModel.update(\.engineStarted, running ? (EngineClock.engineStartDate() ?? Date()) : nil)
        }
        hudModel.update(\.testing, testing)
        hudModel.update(\.cancellingTest, cancellingTest)
        hudModel.update(\.updating, updating)
        hudModel.update(\.strategies, strategies)
        hudModel.update(\.selectedStrategyID, selectedStrategy)
        hudModel.update(\.strategyName, strategies.first(where: { $0.id == selectedStrategy })?.name ?? selectedStrategy)
        hudModel.update(\.ipsetMode, selectedIPSet.isEmpty ? "none" : selectedIPSet)
        hudModel.update(\.gameFilterMode, gameFilterMode)
        if uiVisible || !loginChecked {
            // an XPC round trip to smd: only while someone can see the switch
            loginChecked = true
            hudModel.update(\.loginEnabled, SMAppService.mainApp.status == .enabled)
        }
        loadTestLive()
        if testing || uiVisible {
            probeServices(force: false)
            if hudModel.telegramOn, Date().timeIntervalSince(lastTelegramProbe) > 60 { probeTelegram() }
        } else {
            backgroundProbe()
        }
        hudModel.update(\.applyBestEnabled, !testing && !busy && hudModel.testRows.contains(where: { $0.isBest }))
        if testing {
            let progress = readState(from: dataRoot.appendingPathComponent("strategy-test-progress"))
            hudModel.update(\.testProgress, progress)
            if cancellingTest {
                hudModel.update(\.testTitle, "Остановка теста…")
            } else {
                hudModel.update(\.testTitle, progress.isEmpty ? "Остановить тест" : "Остановить")
            }
            hudModel.update(\.testEnabled, !cancellingTest)
        } else {
            hudModel.update(\.testTitle, hudModel.testRows.isEmpty ? "Проверка способов" : "Проверить снова")
            hudModel.update(\.testEnabled, !busy)
        }
        if window.isVisible && (hudModel.page == .logs || hudModel.page == .diagnostics) {
            loadLogs()
        }
        if window.isVisible && hudModel.page == .lists {
            hudModel.update(\.lists, listInfos())
            hudModel.update(\.userEntries, loadUserEntries())
        }
        hudModel.update(\.autoPauseVpn, readState(from: dataRoot.appendingPathComponent("vpn-autopause")) == "1")
        refreshVpnState()
        if updating {
            hudModel.update(\.versionTitle, "Установка обновления…")
            hudModel.update(\.canInstallUpdate, false)
        } else if let release = availableRelease {
            hudModel.update(\.versionTitle, "Версия \(displayVersion(release.tagName))")
            hudModel.update(\.canInstallUpdate, !busy && !testing)
        } else {
            hudModel.update(\.versionTitle, "Версия \(currentVersion)")
            hudModel.update(\.canInstallUpdate, false)
        }
        if !running {
            hudModel.update(\.discord, .off)
            hudModel.update(\.youtube, .off)
            hudModel.update(\.discordMs, nil)
            hudModel.update(\.youtubeMs, nil)
        }
        updateStatusGlyph()
        let layoutKey = "\(hudModel.page)|\(testing)|\(hudModel.testRows.count)|\(hudModel.testBest)|\(hudModel.testProgress)|\(hudModel.notice)|\(hudModel.lists.count)|\(hudModel.editorName)|\(hudModel.logLines.count)|\(hudModel.diagnosticsRunning)|\(hudModel.vpnWarning)|\(hudModel.vpnNote)|\(hudModel.userEntries.count)|\(hudModel.diagnostics.count)|\(hudModel.updatingLists)"
        if hud.isVisible, layoutKey != lastLayoutKey {
            lastLayoutKey = layoutKey
            hud.relayout()
        }
    }

    private func loadTestLive() {
        let best = readState(from: dataRoot.appendingPathComponent("strategy-test-best"))
        hudModel.update(\.testBest, best)
        let live = readState(from: dataRoot.appendingPathComponent("strategy-test-live.tsv"))
        let bestNames = best
        var rows: [TestRow] = []
        for line in live.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 3, !fields[0].isEmpty else { continue }
            let score = fields[1] == "err" ? "ошибка" : "\(fields[1])/\(fields[2])"
            let isBest = !bestNames.isEmpty && bestNames.contains(fields[0]) && bestNames.hasPrefix("Лучшая:")
            rows.append(TestRow(name: fields[0], score: score, isBest: isBest, detail: fields.count >= 7 ? fields[6] : ""))
        }
        hudModel.update(\.testRows, rows)
        if !testing {
            hudModel.update(\.testProgress, "")
        }
    }

    private func probeServices(force: Bool, background: Bool = false) {
        let running = isRunning()
        if !running {
            hudModel.update(\.discord, .off)
            hudModel.update(\.youtube, .off)
            return
        }
        if !force, Date().timeIntervalSince(lastServiceProbe) < 12 { return }
        lastServiceProbe = Date()
        if !background {
            if hudModel.discord == .off || hudModel.discord == .unknown { hudModel.discord = .checking }
            if hudModel.youtube == .off || hudModel.youtube == .unknown { hudModel.youtube = .checking }
            updateStatusGlyph()
        }
        probeURL("https://discord.com/") { [weak self] ok, ms in
            guard let self else { return }
            // in the background one miss is not a fault yet: the icon changes after two in a row
            if !self.discordDebounce.report(ok: ok, visible: !background) && !ok { return }
            self.hudModel.update(\.discord, ok ? .ok : .bad)
            self.hudModel.update(\.discordMs, ok ? ms : nil)
            self.hudModel.update(\.lastProbe, Date())
            self.updateStatusGlyph()
        }
        probeYouTube { [weak self] ok, ms in
            guard let self else { return }
            if !self.youtubeDebounce.report(ok: ok, visible: !background) && !ok { return }
            self.hudModel.update(\.youtube, ok ? .ok : .bad)
            self.hudModel.update(\.youtubeMs, ok ? ms : nil)
            self.hudModel.update(\.lastProbe, Date())
            self.updateStatusGlyph()
        }
    }

    private func updateStatusGlyph() {
        let problem = hudModel.phase == .problem
        if problem && !wasProblem { hudModel.faultOfferDismissed = false }
        wasProblem = problem
        if hudModel.phase != .problem {
            hudModel.update(\.problemSince, nil)
        } else if hudModel.problemSince == nil {
            hudModel.problemSince = Date()
        }
        let background = !hudModel.busy && !hudModel.testing && hudModel.switchIntent == nil
        statusMark?.set(markOverride.state ?? hudModel.phase, debounceChecking: background && markOverride.state == nil)
        statusItem?.button?.toolTip = "Nimbus — " + hudModel.heroTitle.lowercased()
    }


    private func probeURL(_ raw: String, done: @escaping (Bool, Int) -> Void) {
        guard let url = URL(string: raw) else {
            done(false, 0)
            return
        }
        let started = Date()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        request.httpMethod = "GET"
        URLSession.shared.dataTask(with: request) { _, response, error in
            let ok: Bool
            if error != nil {
                ok = false
            } else if let http = response as? HTTPURLResponse {
                ok = (200..<500).contains(http.statusCode)
            } else {
                ok = false
            }
            let ms = Int((Date().timeIntervalSince(started) * 1000).rounded())
            DispatchQueue.main.async { done(ok, ms) }
        }.resume()
    }

    private func isRunning() -> Bool {
        // read the process table in place; spawning pgrep every second stalled the main thread
        if let found = ProcessTable.contains("utunws2") { return found }
        if let found = ProcessTable.contains("utunws") { return found }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-x", "utunws2"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private func readState(from url: URL) -> String {
        guard let value = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func writeState(_ value: String, to url: URL) throws {
        try (value + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    @objc private func toggleService() {
        pausedByVpn = false
        if isRunning() {
            runPrivileged(script: "stop.sh", arguments: [])
        } else {
            statusMark?.userRestartedChecking()
            runPrivileged(script: "install.sh", arguments: [dataRoot.path])
        }
    }

    private func selectStrategy(id: String) {
        do {
            try writeState(id, to: dataRoot.appendingPathComponent("selected-strategy"))
            refreshHUD()
            if isRunning() { statusMark?.userRestartedChecking() }
            applyIfRunning()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func selectIPSet(mode: String) {
        do {
            try writeState(mode, to: dataRoot.appendingPathComponent("ipset-mode"))
            refreshHUD()
            if isRunning() { statusMark?.userRestartedChecking() }
            applyIfRunning()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func applyIfRunning() {
        if isRunning() {
            runPrivileged(script: "restart.sh", arguments: [])
        }
    }

    private func openListsPage() {
        hudModel.lists = listInfos()
        hudModel.userEntries = loadUserEntries()
        openWindow(.lists)
    }

    private func openList(_ name: String) {
        let url = dataRoot.appendingPathComponent("lists", isDirectory: true).appendingPathComponent(name)
        let size = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        if size > 80_000 {
            NSWorkspace.shared.open(url)
            return
        }
        hudModel.editorName = name
        hudModel.editorTitle = Self.listTitle(name)
        hudModel.editorText = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        hudModel.editorOriginal = hudModel.editorText
        hudModel.editorCaret = EditorCaret()
        withAnimation(Motion.cascade) { hudModel.page = .editor }
    }

    private func saveCurrentList() {
        let name = hudModel.editorName
        guard !name.isEmpty else { return }
        let url = dataRoot.appendingPathComponent("lists", isDirectory: true).appendingPathComponent(name)
        do {
            try hudModel.editorText.write(to: url, atomically: true, encoding: .utf8)
            showNotice("Сохранено")
            applyIfRunning()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func openLogsPage() {
        loadLogs()
        if window.isVisible {
            withAnimation(Motion.cascade) { hudModel.page = .logs }
        } else {
            openWindow(.logs)
        }
    }

    private func copyLogs() {
        NSPasteboard.general.clearContents()
        let visible = hudModel.visibleLogLines
        let text = visible.isEmpty ? hudModel.logs : visible.map { "\($0.time) \($0.level) \($0.source) \($0.text)" }.joined(separator: "\n")
        NSPasteboard.general.setString(text, forType: .string)
        showNotice("Логи скопированы")
    }

    private func restartService() {
        if isRunning() {
            statusMark?.userRestartedChecking()
            runPrivileged(script: "restart.sh", arguments: [])
        }
    }

    private func openGitHub() {
        if let url = URL(string: "https://github.com/relocpe/Nimbus") {
            NSWorkspace.shared.open(url)
        }
    }

    private func applyBestStrategy() {
        if let name = hudModel.testRows.first(where: { $0.isBest })?.name {
            applyNamedStrategy(name)
        }
    }

    private func applyNamedStrategy(_ name: String) {
        guard let id = strategies.first(where: { $0.name == name })?.id else {
            showError("Не нашёл способ \(name)")
            return
        }
        selectStrategy(id: id)
        showNotice("Способ: \(name)")
    }

    private static func listTitle(_ name: String) -> String {
        switch name {
        case "list-general.txt": return "Основные"
        case "list-general-user.txt": return "Основные"
        case "list-google.txt": return "Google"
        case "list-exclude.txt": return "Исключения"
        case "list-exclude-user.txt": return "Исключения"
        case "ipset-all.txt": return "IP-набор"
        case "ipset-all-user.txt": return "IP-набор"
        case "ipset-exclude.txt": return "IP исключения"
        case "ipset-exclude-user.txt": return "IP исключения"
        default: return name
        }
    }

    private func listInfos() -> [ListInfo] {
        let names = [
            "list-general-user.txt",
            "list-exclude-user.txt",
            "ipset-all-user.txt",
            "ipset-exclude-user.txt",
            "list-general.txt",
            "list-google.txt",
            "list-exclude.txt",
            "ipset-exclude.txt",
            "ipset-all.txt",
        ]
        let dir = dataRoot.appendingPathComponent("lists", isDirectory: true)
        return names.compactMap { name in
            let url = dir.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: url.path) else { return nil }
            let size = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let lines = text.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            let user = name.contains("-user")
            return ListInfo(
                id: name,
                title: name,
                detail: Self.listTitle(name) + (size > 80_000 ? " · \(lines) строк · открыть во внешнем редакторе" : " · \(lines) строк"),
                badge: user ? "свои" : "",
                external: size > 80_000,
                lines: lines
            )
        }
    }

    /// Last lines of zapret.log (source "nimbus") and engine.log (source "engine") for the Логи page.
    private func loadLogs(limit: Int = 400) {
        hudModel.update(\.logs, loadDiagnostics(limit: 90))
        let root = URL(fileURLWithPath: "/Library/Application Support/ZapretMac", isDirectory: true)
        var rows: [LogLine] = []
        for (name, source) in [("zapret.log", "nimbus"), ("engine.log", "engine")] {
            guard let text = try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8) else { continue }
            let tail = text.split(whereSeparator: \.isNewline).suffix(limit).joined(separator: "\n")
            rows += LogParser.parse(tail, source: source, startID: rows.count)
        }
        if rows != hudModel.logLines { hudModel.logLines = rows }
    }

    private func loadDiagnostics(limit: Int = 18) -> String {
        let root = URL(fileURLWithPath: "/Library/Application Support/ZapretMac", isDirectory: true)
        var chunks: [String] = []
        for name in ["zapret.log", "engine.log"] {
            let url = root.appendingPathComponent(name)
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                let tail = lines.suffix(limit)
                if !tail.isEmpty {
                    chunks.append("— \(name) —\n" + tail.joined(separator: "\n"))
                }
            }
        }
        return chunks.joined(separator: "\n\n")
    }

    private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            refreshHUD()
        } catch {
            showError("Не удалось изменить автозапуск: \(error.localizedDescription)")
        }
    }

    /// Full version with the pre-release part ("1.6.0-beta.1"). CFBundleShortVersionString only holds "1.6.0".
    private var currentVersion: String {
        if let full = Bundle.main.object(forInfoDictionaryKey: "NimbusVersion") as? String, !full.isEmpty { return full }
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private func displayVersion(_ version: String) -> String {
        version.first == "v" || version.first == "V" ? String(version.dropFirst()) : version
    }

    private func bundledVersion(_ releaseVersion: String) -> String {
        ReleaseVersion.numeric(releaseVersion)
    }

    private func checkForUpdate() {
        if checkingForUpdate || updating { return }
        checkingForUpdate = true
        let url = URL(string: releaseURL.absoluteString + "?t=\(Int(Date().timeIntervalSince1970 * 1000))&per_page=10")!
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Nimbus", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            var release: GitHubRelease?
            var completed = false
            if let response = response as? HTTPURLResponse,
               response.statusCode == 200,
               let data,
               let decoded = try? JSONDecoder().decode([GitHubRelease].self, from: data) {
                completed = true
                // only stable published releases: drafts, pre-releases and tags with a suffix are skipped
                let candidates = decoded.map { item in
                    (tag: item.tagName, draft: item.draft ?? false, prerelease: item.prerelease ?? false,
                     hasAsset: item.assets.contains { $0.name == self.releaseAssetName })
                }
                if let index = ReleaseVersion.pickUpdate(candidates, installed: self.currentVersion) {
                    release = decoded[index]
                }
            }
            DispatchQueue.main.async {
                self.checkingForUpdate = false
                if completed {
                    self.availableRelease = release
                }
                self.refreshHUD()
            }
        }.resume()
    }

    @objc private func installUpdate() {
        guard let release = availableRelease,
              let asset = release.assets.first(where: { $0.name == releaseAssetName }),
              !updating else { return }
        let target = Bundle.main.bundleURL.standardizedFileURL
        guard target.pathExtension == "app",
              !target.path.contains("/AppTranslocation/") else {
            showError("Переместите Nimbus.app в папку Программы и запустите снова")
            return
        }
        updating = true
        refreshHUD()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let source = self.fileManager.temporaryDirectory.appendingPathComponent("Nimbus-\(UUID().uuidString).zip")
            do {
                let arguments = ["-fL", "--connect-timeout", "5", "-A", "Nimbus", "-o", source.path, asset.downloadURL.absoluteString]
                do {
                    try self.runProcess("/usr/bin/curl", arguments: ["--resolve", "release-assets.githubusercontent.com:443:185.199.109.133", "--max-time", "30"] + arguments)
                } catch {
                    try? self.fileManager.removeItem(at: source)
                    try self.runProcess("/usr/bin/curl", arguments: ["--max-time", "120"] + arguments)
                }
                try self.prepareAndLaunchUpdate(source: source, release: release, asset: asset, target: target)
                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                try? self.fileManager.removeItem(at: source)
                DispatchQueue.main.async {
                    self.updating = false
                    self.refreshHUD()
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    private func prepareAndLaunchUpdate(source: URL, release: GitHubRelease, asset: GitHubReleaseAsset, target: URL) throws {
        let workRoot = fileManager.temporaryDirectory.appendingPathComponent("Nimbus-Update-\(UUID().uuidString)", isDirectory: true)
        let archive = workRoot.appendingPathComponent(releaseAssetName)
        let extracted = workRoot.appendingPathComponent("extracted", isDirectory: true)
        do {
            try fileManager.createDirectory(at: extracted, withIntermediateDirectories: true)
            try fileManager.moveItem(at: source, to: archive)
            try verifyDigest(of: archive, expected: asset.digest)
            try runProcess("/usr/bin/ditto", arguments: ["-x", "-k", archive.path, extracted.path])
            let app = extracted.appendingPathComponent("Nimbus.app", isDirectory: true)
            try verifyUpdate(app, version: release.tagName)
            let updater = payloadURL.appendingPathComponent("update-app.sh")
            let updaterCopy = workRoot.appendingPathComponent("update-app.sh")
            try fileManager.copyItem(at: updater, to: updaterCopy)
            let log = dataRoot.appendingPathComponent("update.log")
            let command = ([
                "/usr/bin/nohup", "/bin/sh", updaterCopy.path, app.path, target.path,
                String(ProcessInfo.processInfo.processIdentifier), workRoot.path,
                isRunning() ? "1" : "0", dataRoot.path, String(getuid()), String(getgid())
            ].map(shellQuote).joined(separator: " ")) + " >\(shellQuote(log.path)) 2>&1 </dev/null &"
            let result = try executePrivileged(command: command)
            guard result.status == 0 else {
                throw NSError(domain: "Nimbus.Update", code: 2, userInfo: [NSLocalizedDescriptionKey: result.output.isEmpty ? "Не удалось запустить установку обновления" : result.output])
            }
        } catch {
            try? fileManager.removeItem(at: workRoot)
            throw error
        }
    }

    private func verifyDigest(of archive: URL, expected: String?) throws {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        // no digest, no install
        if let problem = UpdateIntegrity.check(digest: expected, actualHex: actual) {
            throw NSError(domain: "Nimbus.Update", code: 3, userInfo: [NSLocalizedDescriptionKey: problem])
        }
    }

    private func verifyUpdate(_ app: URL, version: String) throws {
        guard fileManager.fileExists(atPath: app.path),
              let bundle = Bundle(url: app),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              let bundledVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              displayVersion(bundledVersion) == self.bundledVersion(version),
              ReleaseVersion.compare((bundle.object(forInfoDictionaryKey: "NimbusVersion") as? String) ?? bundledVersion, version) == .orderedSame else {
            throw NSError(domain: "Nimbus.Update", code: 4, userInfo: [NSLocalizedDescriptionKey: "Архив релиза содержит неподходящую версию приложения"])
        }
        try runProcess("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", app.path])
        let executable = app.appendingPathComponent("Contents/MacOS/Nimbus")
        try runProcess("/usr/bin/lipo", arguments: [executable.path, "-verify_arch", "x86_64"])
        try runProcess("/usr/bin/lipo", arguments: [executable.path, "-verify_arch", "arm64"])
    }

    private func runProcess(_ path: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "Nimbus.Update", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: message?.isEmpty == false ? message! : "Проверка обновления не пройдена"])
        }
    }

    private func showPendingUpdateError() {
        let file = dataRoot.appendingPathComponent("update-error")
        guard let message = try? String(contentsOf: file, encoding: .utf8), !message.isEmpty else { return }
        try? fileManager.removeItem(at: file)
        showError(message)
    }

    @objc private func testStrategies() {
        if busy { return }
        let report = dataRoot.appendingPathComponent("strategy-test.txt")
        let live = dataRoot.appendingPathComponent("strategy-test-live.tsv")
        let bestFile = dataRoot.appendingPathComponent("strategy-test-best")
        let cancel = dataRoot.appendingPathComponent("strategy-test-cancel")
        if testing {
            do {
                try Data().write(to: cancel, options: .atomic)
                cancellingTest = true
                refreshHUD()
            } catch {
                showNotice("Не удалось сохранить список", error: true)
            }
            return
        }
        if !startingSmartTest {
            hudModel.testIsSmart = false
        }
        startingSmartTest = false
        statusMark?.userRestartedChecking()
        writeTestPlan()
        try? fileManager.removeItem(at: report)
        try? fileManager.removeItem(at: live)
        try? fileManager.removeItem(at: bestFile)
        try? fileManager.removeItem(at: cancel)
        try? fileManager.removeItem(at: dataRoot.appendingPathComponent("strategy-test-apply"))
        hudModel.testRows = []
        hudModel.testBest = ""
        hudModel.testProgress = "Подготовка"
        testing = true
        cancellingTest = false
        refreshHUD()
        if !hudModel.testIsSmart {
            openWindow(.more)
        }
        runPrivileged(
            script: "test-strategies.sh",
            arguments: [dataRoot.path, String(getuid()), String(getgid())]
        ) { [weak self] failure in
            guard let self else { return }
            self.testing = false
            self.cancellingTest = false
            try? self.fileManager.removeItem(at: cancel)
            if self.hudModel.testIsSmart {
                let apply = (try? String(contentsOf: self.dataRoot.appendingPathComponent("strategy-test-apply"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !apply.isEmpty, self.strategies.contains(where: { $0.id == apply }) {
                    self.selectStrategy(id: apply)
                    let name = self.strategies.first(where: { $0.id == apply })?.name ?? apply
                    self.showNotice("Подобран способ: \(name)", methods: true)
                } else if failure == nil {
                    self.showNotice("Ни один способ не прошёл проверку. Результаты — на странице Способы.", error: true, methods: true)
                }
            }
            self.refreshHUD()
            if let failure {
                self.showError(failure)
            }
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func uninstallApp() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Удалить Nimbus?"
        alert.informativeText = "Обход остановится, фоновая служба, автозапуск и настройки будут удалены, Nimbus.app переместится в Корзину, а приложение закроется."
        alert.addButton(withTitle: "Отмена")
        let deleteButton = alert.addButton(withTitle: "Удалить")
        deleteButton.hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        stopExtras()
        try? SMAppService.mainApp.unregister()
        runPrivileged(script: "uninstall.sh", arguments: [dataRoot.path]) { [weak self] failure in
            guard let self, failure == nil else { return }
            let bundleURL = Bundle.main.bundleURL
            if bundleURL.pathExtension == "app" {
                try? self.fileManager.trashItem(at: bundleURL, resultingItemURL: nil)
            }
            self.hudModel.editorText = self.hudModel.editorOriginal
            NSApp.terminate(nil)
        }
    }

    private func runPrivileged(script: String, arguments: [String], suppressErrorUI: Bool = false, completion: ((String?) -> Void)? = nil) {
        if busy { return }
        busy = true
        refreshHUD()
        let payload = payloadURL
        let dataArguments = arguments
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var failure: String?
            let stagingRoot = self.fileManager.temporaryDirectory.appendingPathComponent("Nimbus-\(UUID().uuidString)", isDirectory: true)
            let stagedPayload = stagingRoot.appendingPathComponent("Payload", isDirectory: true)
            do {
                try self.fileManager.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
                try self.fileManager.copyItem(at: payload, to: stagedPayload)
                let shFiles = (try? self.fileManager.contentsOfDirectory(atPath: stagedPayload.path)) ?? []
                for name in shFiles where name.hasSuffix(".sh") {
                    try? self.fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stagedPayload.appendingPathComponent(name).path)
                }
                let utunwsPath = stagedPayload.appendingPathComponent("bin/utunws2").path
                if self.fileManager.fileExists(atPath: utunwsPath) {
                    try? self.fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: utunwsPath)
                }
                var commandArguments = [stagedPayload.path]
                if script == "install.sh" || script == "test-strategies.sh" || script == "upgrade-payload.sh" {
                    commandArguments = [stagedPayload.path] + dataArguments
                } else {
                    commandArguments = dataArguments
                }
                let command = (["/bin/sh", stagedPayload.appendingPathComponent(script).path] + commandArguments)
                    .map(self.shellQuote)
                    .joined(separator: " ")
                let result = try self.executePrivileged(command: command + " 2>&1")
                if result.status != 0 {
                    failure = result.output.isEmpty ? "Операция не выполнена" : result.output
                    let diagnostics = self.serviceDiagnostics()
                    if !diagnostics.isEmpty {
                        failure = (failure ?? "Операция не выполнена") + "\n\n" + diagnostics
                    }
                }
            } catch {
                failure = error.localizedDescription
            }
            try? self.fileManager.removeItem(at: stagingRoot)
            DispatchQueue.main.async {
                self.busy = false
                self.refreshHUD()
                if let failure, !suppressErrorUI { self.showError(failure) }
                completion?(failure)
            }
        }
    }

    private func executePrivileged(command: String) throws -> (status: Int32, output: String) {
        var auth = authorization
        if auth == nil {
            let status = kAuthorizationRightExecute.withCString { name in
                var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
                return withUnsafeMutablePointer(to: &item) { item in
                    var rights = AuthorizationRights(count: 1, items: item)
                    return AuthorizationCreate(&rights, nil, [.interactionAllowed, .extendRights], &auth)
                }
            }
            guard status == errAuthorizationSuccess, let auth else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            }
            authorization = auth
        }
        guard let auth else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(errAuthorizationInvalidRef)) }
        let arguments = calloc(3, MemoryLayout<UnsafeMutablePointer<CChar>>.stride)!
            .bindMemory(to: UnsafeMutablePointer<CChar>.self, capacity: 3)
        arguments[0] = strdup("-c")!
        let marker = "ZAPRET_EXIT_STATUS="
        let wrappedCommand = command + "\nresult=$?\nprintf '\\n" + marker + "%d\\n' \"$result\""
        arguments[1] = strdup(wrappedCommand)!
        defer {
            free(arguments[0])
            free(arguments[1])
            free(arguments)
        }
        var pipe: UnsafeMutablePointer<FILE>?
        let executeStatus = "/bin/sh".withCString {
            executeWithPrivileges(auth, $0, [], arguments, &pipe)
        }
        guard executeStatus == errAuthorizationSuccess, let pipe else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(executeStatus))
        }
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = fread(&buffer, 1, buffer.count, pipe)
            if count == 0 { break }
            output.append(buffer, count: count)
        }
        fclose(pipe)
        var text = String(data: output, encoding: .utf8) ?? ""
        guard let range = text.range(of: marker, options: .backwards) else { return (1, text) }
        let statusText = text[range.upperBound...].prefix { $0.isNumber }
        let exitStatus = Int32(statusText) ?? 1
        text.removeSubrange(range.lowerBound...)
        return (exitStatus, text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func serviceDiagnostics() -> String {
        loadDiagnostics(limit: 18)
    }

    private func showNotice(_ message: String, error: Bool = false, diagnostics: Bool = false, methods: Bool = false, actionTitle: String = "", action: (() -> Void)? = nil) {
        hudModel.notice = message
        hudModel.noticeError = error
        hudModel.noticeDiagnostics = diagnostics
        hudModel.noticeCopy = diagnostics
        hudModel.noticeMethods = methods
        hudModel.noticeActionTitle = actionTitle
        hudModel.noticeAction = action
        noticeTimer?.invalidate()
        if !error {
            let duration: TimeInterval = (methods || !actionTitle.isEmpty) ? 8 : 3.2
            noticeTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                self?.hudModel.notice = ""
                self?.hudModel.noticeActionTitle = ""
                self?.hudModel.noticeAction = nil
                if self?.hud.isVisible == true {
                    self?.hud.relayout()
                }
            }
        }
        if hud.isVisible {
            hud.relayout()
        }
    }

    private func dismissNotice() {
        noticeTimer?.invalidate()
        hudModel.notice = ""
        hudModel.noticeActionTitle = ""
        hudModel.noticeAction = nil
        if hud.isVisible {
            hud.relayout()
        }
    }

    /// Two lines for the banner: a short title, then the failure itself, not the engine log.
    private static func noticeText(_ message: String) -> String {
        let lines = message.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        let last = lines.last ?? message.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail: String
        if let colon = last.lastIndex(of: ":"), last.distance(from: colon, to: last.endIndex) > 2 {
            let after = last[last.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            detail = after.isEmpty ? last : after
        } else {
            detail = last
        }
        let engine = message.contains("utunws2") || message.contains("desync") || message.contains("LUA")
        return engine ? "Обход не запустился\n\(detail)" : detail
    }

    private func showError(_ message: String) {
        let explained = EngineErrors.explain(message)
        // a cancelled password prompt is the user's answer, not an error
        if explained.silent { return }
        let text = explained.text == message.trimmingCharacters(in: .whitespacesAndNewlines) ? Self.noticeText(message) : explained.text
        DispatchQueue.main.async {
            self.lastErrorRaw = message
            if self.statusItem == nil || self.hud == nil {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = "Nimbus"
                alert.informativeText = text
                alert.runModal()
                return
            }
            self.showNotice(text, error: true, diagnostics: explained.offerDiagnostics)
            if let button = self.statusItem.button, !self.uiVisible {
                self.hud.show(relativeTo: button)
            }
        }
    }

    private func findAndApply() {
        if busy { return }
        if testing {
            if hudModel.testIsSmart { testStrategies() }
            return
        }
        hudModel.testIsSmart = true
        startingSmartTest = true
        testStrategies()
    }

    private func writeTestPlan() {
        let mode = hudModel.testIsSmart ? "smart" : "full"
        try? writeState(mode, to: dataRoot.appendingPathComponent("strategy-test-mode"))
        let extra = HostParser.normalize(hudModel.extraHost) ?? ""
        try? writeState(extra, to: dataRoot.appendingPathComponent("strategy-test-extra"))
        let winners = StrategyOrdering.parseWinners(hudModel.testBest)
        let current = readState(from: dataRoot.appendingPathComponent("selected-strategy"))
        let ordered = hudModel.testIsSmart ? StrategyOrdering.smartOrder(strategies, currentID: current, winners: winners) : strategies
        let tsv = ordered.map { "\($0.id)\t\($0.name)" }.joined(separator: "\n") + "\n"
        try? tsv.write(to: dataRoot.appendingPathComponent("strategy-test-order.tsv"), atomically: true, encoding: .utf8)
    }

    private func refreshVpnState() {
        let now = Date()
        if vpnProbing || now.timeIntervalSince(lastVpnProbe) < 4 { return }
        lastVpnProbe = now
        vpnProbing = true
        // `route get default` is a subprocess: run it off the main thread so it can't stall an animation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let interface = VpnProbe.defaultInterface()
            let address = SystemInfo.ipv4Address(of: interface)
            let reason = VpnProbe.reason(defaultInterface: interface)
            DispatchQueue.main.async {
                guard let self else { return }
                self.vpnProbing = false
                self.applyVpnState(interface: interface, address: address, reason: reason)
            }
        }
    }

    private func applyVpnState(interface: String, address: String, reason: String?) {
        let networkChanged = !dnsInterface.isEmpty && interface != dnsInterface
        let vpnNow = reason != nil || VpnProbe.defaultRouteIsTunnel(interface)
        if networkChanged || vpnNow != vpnActive || (hudModel.encryptedDnsOn && !dnsApplied && !vpnNow) {
            vpnActive = vpnNow
            followDns(interface: interface, networkChanged: networkChanged)
        }
        hudModel.update(\.networkInterface, interface)
        hudModel.update(\.networkAddress, address)
        if hudModel.lanProxyOn { hudModel.update(\.lanProxyHost, LanProxyService.lanAddress() ?? "") }
        // VPN traffic is left alone, so a VPN is a note, not a warning; only a client that takes over every connection is
        let fullTunnel = reason.map(TunnelProbe.isFullTunnelClient) ?? false
        hudModel.update(\.vpnWarning, fullTunnel ? "\(reason ?? "VPN") · обход не сработает" : "")
        hudModel.update(\.vpnNote, reason != nil && !fullTunnel ? "\(reason ?? "VPN") · не трогаем" : "")
        // auto-pause keeps its old meaning: everything goes through the VPN
        let warning = VpnProbe.defaultRouteIsTunnel(interface)
        let auto = hudModel.autoPauseVpn
        if auto, warning, isRunning(), !testing, !busy, !updating {
            pausedByVpn = true
            runPrivileged(script: "stop.sh", arguments: []) { [weak self] failure in
                if failure == nil { self?.showNotice("Nimbus на паузе: активен VPN") }
            }
            return
        }
        if auto, !warning, pausedByVpn, !isRunning(), !testing, !busy, !updating {
            pausedByVpn = false
            runPrivileged(script: "install.sh", arguments: [dataRoot.path]) { [weak self] failure in
                if failure == nil { self?.showNotice("VPN выключен, Nimbus снова включён") }
            }
            return
        }
        if !warning, isRunning() { pausedByVpn = false }
    }

    // MARK: Не трогать адреса

    private var leaveAloneFile: URL { dataRoot.appendingPathComponent("leave-alone") }
    private var leaveAloneWork: DispatchWorkItem?

    private func loadLeaveAlone() -> String {
        let text = (try? String(contentsOf: leaveAloneFile, encoding: .utf8)) ?? ""
        return LeaveAlone.parse(text).entries.joined(separator: ", ")
    }

    /// Saves the valid entries a moment after typing stops. The root service reads the file every couple of seconds
    /// and reloads only the pf anchor, so nothing restarts.
    private func leaveAloneChanged(_ text: String) {
        leaveAloneWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveLeaveAlone(text, normalizeField: false) }
        leaveAloneWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func saveLeaveAlone(_ text: String, normalizeField: Bool) {
        let parsed = LeaveAlone.parse(text)
        do {
            try (parsed.entries.joined(separator: "\n") + (parsed.entries.isEmpty ? "" : "\n")).write(to: leaveAloneFile, atomically: true, encoding: .utf8)
        } catch {
            showError(error.localizedDescription)
            return
        }
        if normalizeField {
            let normalized = parsed.entries.joined(separator: ", ")
            if normalized != text { hudModel.leaveAlone = normalized }
            if !parsed.invalid.isEmpty { showError("Не распознал: " + parsed.invalid.prefix(3).joined(separator: ", ")) }
        }
    }

    private func toggleAutoPause() {
        do {
            let next = readState(from: dataRoot.appendingPathComponent("vpn-autopause")) != "1"
            try writeState(next ? "1" : "0", to: dataRoot.appendingPathComponent("vpn-autopause"))
            if !next { pausedByVpn = false }
            refreshHUD()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func updateLists() {
        if busy || testing || hudModel.updatingLists { return }
        hudModel.updatingLists = true
        refreshHUD()
        let listsDir = dataRoot.appendingPathComponent("lists", isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var failure: String?
            var updated: [String] = []
            do {
                var files: [String: String] = [:]
                for name in UpstreamLists.files {
                    guard let url = URL(string: UpstreamLists.baseURL + name) else { continue }
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 20
                    request.setValue("Nimbus", forHTTPHeaderField: "User-Agent")
                    let data = try self.urlData(request)
                    let text = String(data: data, encoding: .utf8) ?? ""
                    if let reason = UpstreamLists.validate(name: name, text: text) { throw NSError(domain: "Nimbus.Lists", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
                    files[name] = UserListIO.normalize(text)
                    updated.append(name)
                }
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                let backup = listsDir.appendingPathComponent("backup-\(stamp)", isDirectory: true)
                try self.fileManager.createDirectory(at: backup, withIntermediateDirectories: true)
                try self.fileManager.createDirectory(at: listsDir, withIntermediateDirectories: true)
                for (name, text) in files {
                    let dest = listsDir.appendingPathComponent(name)
                    if self.fileManager.fileExists(atPath: dest.path) {
                        try self.fileManager.copyItem(at: dest, to: backup.appendingPathComponent(name))
                    }
                    let body = text.hasSuffix("\n") ? text : text + "\n"
                    try body.write(to: dest, atomically: true, encoding: .utf8)
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.hudModel.updatingLists = false
                if let failure {
                    self.showError(failure)
                } else {
                    self.showNotice("Списки обновлены (\(updated.count))")
                    self.applyIfRunning()
                }
                self.refreshHUD()
            }
        }
    }

    private func urlData(_ request: URLRequest) throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        var resultData: Data?
        var resultError: Error?
        let lock = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            defer { lock.signal() }
            if let error {
                resultError = error
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                resultError = NSError(domain: "Nimbus.Lists", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) для \(request.url?.lastPathComponent ?? "")"])
                return
            }
            resultData = data
        }
        task.resume()
        if lock.wait(timeout: .now() + 25) == .timedOut {
            task.cancel()
            throw NSError(domain: "Nimbus.Lists", code: 2, userInfo: [NSLocalizedDescriptionKey: "Таймаут загрузки списков"])
        }
        if let resultError { throw resultError }
        guard let resultData, !resultData.isEmpty else {
            throw NSError(domain: "Nimbus.Lists", code: 3, userInfo: [NSLocalizedDescriptionKey: "Пустой ответ"])
        }
        return resultData
    }

    private func openDiagnosticsPage() {
        if !window.isVisible || hudModel.section != .diagnostics {
            openWindow(.diagnostics)
        }
        guard !hudModel.diagnosticsRunning else { return }
        hudModel.diagnostics = []
        hudModel.youtubeDnsPicked = dnsResolver.youtubeDnsPicked
        hudModel.diagnosticsRunning = true
        hudModel.diagnosticsElapsed = 0
        let started = Date()
        let out = dataRoot.appendingPathComponent("diagnostics.txt")
        try? fileManager.removeItem(at: out)
        diagnosticsRun += 1
        let run = diagnosticsRun
        // another privileged job holds the helper: wait for it instead of dropping the check
        waitForHelper(until: started.addingTimeInterval(60)) { [weak self] free in
            guard let self, run == self.diagnosticsRun else { return }
            guard free else {
                self.finishDiagnostics(run: run, started: started, text: "", problem: "Другая операция не закончилась за минуту. Попробуйте ещё раз.")
                return
            }
            self.runPrivileged(script: "diagnose.sh", arguments: [out.path, String(getuid()), String(getgid())], suppressErrorUI: true) { [weak self] failure in
                guard let self else { return }
                let text = (try? String(contentsOf: out, encoding: .utf8)) ?? ""
                self.finishDiagnostics(run: run, started: started, text: text, problem: failure != nil && text.isEmpty ? "Проверка не выполнена. Попробуйте ещё раз." : nil)
            }
        }
        // whatever happens in the helper, the spinner ends
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
            guard let self, run == self.diagnosticsRun, self.hudModel.diagnosticsRunning else { return }
            self.finishDiagnostics(run: run, started: started, text: "", problem: "Проверка не ответила за 90 секунд. Попробуйте ещё раз.")
        }
    }

    private var diagnosticsRun = 0

    private func waitForHelper(until deadline: Date, done: @escaping (Bool) -> Void) {
        if !busy { done(true); return }
        if Date() > deadline { done(false); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.waitForHelper(until: deadline, done: done)
        }
    }

    private func finishDiagnostics(run: Int, started: Date, text: String, problem: String?) {
        guard run == diagnosticsRun, hudModel.diagnosticsRunning else { return }
        hudModel.diagnosticsElapsed = Date().timeIntervalSince(started)
        hudModel.diagnosticsRunning = false
        var rows = Self.parseDiagnosticRows(text)
        if let problem { rows.append(DiagnosticItem(level: "FAIL", name: "Проверка", detail: problem)) }
        hudModel.diagnostics = rows
        hudModel.youtubeDnsPicked = dnsResolver.youtubeDnsPicked
        hudModel.diagnosticText = Self.formatDiagnosticReport(rows)
        loadLogs()
    }

    private static func parseDiagnosticRows(_ text: String) -> [DiagnosticItem] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 2, ["OK", "WARN", "FAIL"].contains(parts[0]) else { return nil }
            return DiagnosticItem(level: parts[0], name: parts[1], detail: parts.count > 2 ? parts[2] : "")
        }
    }

    private static func formatDiagnosticReport(_ rows: [DiagnosticItem]) -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let header = "Nimbus \(version) · \(Date())"
        var lines = [header, ""]
        for row in rows {
            let detail = row.detail.isEmpty ? "" : " — \(row.detail)"
            lines.append("[\(row.level)] \(row.name)\(detail)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func copyDiagnosticsReport() {
        let text = hudModel.diagnosticText
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private var userListsDir: URL { dataRoot.appendingPathComponent("lists", isDirectory: true) }

    private func readUserList(_ name: String) -> String {
        (try? String(contentsOf: userListsDir.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }

    /// Writes the lists an import changed (all but `keep`, which the editor holds) and shows the result.
    private func writeImported(_ outcome: ListImport.Outcome, keep: String? = nil) throws -> Bool {
        var wrote = false
        for (name, text) in outcome.files where name != keep {
            try text.write(to: userListsDir.appendingPathComponent(name), atomically: true, encoding: .utf8)
            wrote = true
        }
        hudModel.userEntries = loadUserEntries()
        hudModel.lists = listInfos()
        showNotice(outcome.message)
        return wrote
    }

    private func pickListFile() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Выбрать файл"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let size = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        if size > ListImport.maxFileBytes {
            showError("Файл слишком большой")
            return nil
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            showError("Не получилось прочитать файл")
            return nil
        }
        return text
    }

    private func importListFile(exclude: Bool) {
        guard let text = pickListFile() else { return }
        do {
            let outcome = ListImport.merge(text, exclude: exclude, read: readUserList)
            if try writeImported(outcome) { applyIfRunning() }
        } catch {
            showNotice("Не удалось импортировать список", error: true)
        }
    }

    /// The open list keeps its unsaved text: entries for it are appended there, the other kind goes to its own file.
    private func importEditorFile() {
        let name = hudModel.editorName
        guard name.hasSuffix("-user.txt"), let text = pickListFile() else { return }
        let exclude = name == UserListIO.excludeDomains || name == UserListIO.excludeIpset
        do {
            let outcome = ListImport.merge(text, exclude: exclude) { file in
                file == name ? hudModel.editorText : readUserList(file)
            }
            if let merged = outcome.files[name] { hudModel.editorText = merged }
            if try writeImported(outcome, keep: name) { applyIfRunning() }
        } catch {
            showNotice("Не удалось импортировать список", error: true)
        }
    }

    private func addListEntry(exclude: Bool) {
        let tokens = ListImport.tokens(hudModel.listInput)
        if tokens.count > 1 {
            do {
                let outcome = ListImport.merge(hudModel.listInput, exclude: exclude, read: readUserList)
                hudModel.listInput = ""
                if try writeImported(outcome) { applyIfRunning() }
            } catch {
                showError(error.localizedDescription)
            }
            return
        }
        guard let parsed = HostParser.parse(tokens.first ?? "") else {
            showError("Не получилось распознать домен или IP")
            return
        }
        let name = UserListIO.file(isIP: parsed.isIP, exclude: exclude)
        let url = dataRoot.appendingPathComponent("lists", isDirectory: true).appendingPathComponent(name)
        do {
            if !fileManager.fileExists(atPath: url.path) { try "".write(to: url, atomically: true, encoding: .utf8) }
            let current = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try UserListIO.add(current, entry: parsed.value).write(to: url, atomically: true, encoding: .utf8)
            hudModel.listInput = ""
            showNotice(exclude ? "Исключено: \(parsed.value)" : "Добавлено в обход: \(parsed.value)")
            hudModel.userEntries = loadUserEntries()
            applyIfRunning()
        } catch {
            showNotice("Не удалось сохранить список", error: true)
        }
    }

    private func removeListEntry(_ entry: UserEntry) {
        let url = dataRoot.appendingPathComponent("lists", isDirectory: true).appendingPathComponent(entry.file)
        do {
            let current = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try UserListIO.remove(current, entry: entry.value).write(to: url, atomically: true, encoding: .utf8)
            hudModel.userEntries = loadUserEntries()
            applyIfRunning()
            showNotice("Удалено: \(entry.value)", actionTitle: "Вернуть") { [weak self] in
                self?.restoreListEntry(entry)
            }
        } catch {
            showNotice("Не удалось сохранить список", error: true)
        }
    }

    private func restoreListEntry(_ entry: UserEntry) {
        let url = dataRoot.appendingPathComponent("lists", isDirectory: true).appendingPathComponent(entry.file)
        do {
            let current = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try UserListIO.add(current, entry: entry.value).write(to: url, atomically: true, encoding: .utf8)
            hudModel.userEntries = loadUserEntries()
            applyIfRunning()
            showNotice("Возвращено: \(entry.value)")
        } catch {
            showNotice("Не удалось сохранить список", error: true)
        }
    }

    private func loadUserEntries() -> [UserEntry] {
        let dir = dataRoot.appendingPathComponent("lists", isDirectory: true)
        var rows: [UserEntry] = []
        for name in [UserListIO.bypassDomains, UserListIO.bypassIpset, UserListIO.excludeDomains, UserListIO.excludeIpset] {
            let text = (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? ""
            for value in UserListIO.entries(text) {
                rows.append(UserEntry(file: name, value: value))
            }
        }
        return rows
    }

        private func showInformation(_ message: String) {
        DispatchQueue.main.async {
            self.showNotice(message)
            if let button = self.statusItem.button, !self.uiVisible {
                self.hud.show(relativeTo: button)
            }
        }
    }
}

// MARK: - Telegram, encrypted DNS, site check, background checks

extension AppDelegate {
    private func dataFile(_ name: String) -> URL { dataRoot.appendingPathComponent(name) }

    fileprivate func startExtras() {
        restoreInterruptedStrategyTestIfNeeded()
        // whatever an earlier session left in dns-want must not be applied before our resolver is up
        writeDnsWant("off")
        loadTelegram()
        if readState(from: dataFile("lan-proxy-enabled")) == "1" { startLanProxy() }
        if readState(from: dataFile("encrypted-dns")) == "1" { startEncryptedDns(announce: false) }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.systemWillSleep()
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.systemDidWake()
        }
        // update-app.sh waits for this file; without it the previous version goes back in place
        if fileManager.fileExists(atPath: dataFile("update-pending").path) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self else { return }
                try? Data().write(to: self.dataFile("update-ok"))
            }
        }
    }

    /// Restores selected-strategy and ipset-mode if an earlier strategy test was interrupted before cleanup.
    private func restoreInterruptedStrategyTestIfNeeded() {
        let marker = dataFile("strategy-test-restore")
        guard fileManager.fileExists(atPath: marker.path), !isStrategyTestRunning() else { return }
        if let content = try? String(contentsOf: marker, encoding: .utf8) {
            var savedStrategy: String?
            var savedIpset: String?
            for line in content.split(whereSeparator: \.isNewline) {
                if line.hasPrefix("strategy=") { savedStrategy = String(line.dropFirst("strategy=".count)).trimmingCharacters(in: .whitespacesAndNewlines) }
                if line.hasPrefix("ipset=") { savedIpset = String(line.dropFirst("ipset=".count)).trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            if let s = savedStrategy, !s.isEmpty { try? writeState(s, to: dataFile("selected-strategy")) }
            if let m = savedIpset, !m.isEmpty { try? writeState(m, to: dataFile("ipset-mode")) }
        }
        try? fileManager.removeItem(at: marker)
    }

    private func isStrategyTestRunning() -> Bool {
        let out = Self.output("/usr/bin/pgrep", ["-f", "test-strategies.sh"])
        return !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    fileprivate func stopExtras() {
        keepAwake(false)
        writeDnsWant("off")
        telegramService.stop()
    }

    /// Built-in lists follow the app version unless the user edited them.
    fileprivate func refreshDefaultLists(in lists: URL, bundled: URL) {
        let recordFile = dataFile("default-list-hashes")
        var recorded: [String: String] = [:]
        for line in readState(from: recordFile).split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 { recorded[parts[1]] = parts[0] }
        }
        var next: [String] = []
        for name in DefaultListRefresh.managed {
            guard let fresh = try? Data(contentsOf: bundled.appendingPathComponent(name)) else { continue }
            let target = lists.appendingPathComponent(name)
            let current = try? Data(contentsOf: target)
            let freshHash = Self.hexDigest(fresh)
            let currentHash = current.map(Self.hexDigest)
            let decision = DefaultListRefresh.decide(
                current: currentHash, recorded: recorded[name], bundled: freshHash,
                currentLines: current.map(Self.lineCount) ?? 0, bundledLines: Self.lineCount(fresh))
            if decision == .replace { try? fresh.write(to: target, options: .atomic) }
            let keep = decision == .keep && currentHash != freshHash
            next.append((keep ? (recorded[name] ?? freshHash) : freshHash) + " " + name)
        }
        try? (next.joined(separator: "\n") + "\n").write(to: recordFile, atomically: true, encoding: .utf8)
    }

    private static func hexDigest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func lineCount(_ data: Data) -> Int {
        (String(data: data, encoding: .utf8) ?? "").split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }.count
    }

    // MARK: probes

    /// Hidden: a quiet check every 90 s; the icon's fault pose is the only sign.
    fileprivate func backgroundProbe() {
        guard isRunning(), !busy, !testing, Date().timeIntervalSince(lastBackgroundProbe) >= 90 else { return }
        lastBackgroundProbe = Date()
        probeServices(force: true, background: true)
    }

    /// The page alone opens without the bypass too often; video comes from a googlevideo node.
    fileprivate func probeYouTube(done: @escaping (Bool, Int) -> Void) {
        probeURL("https://www.youtube.com/") { [weak self] ok, ms in
            guard ok, let self, let mapping = URL(string: GoogleVideo.mappingURL) else { done(ok, ms); return }
            let request = URLRequest(url: mapping, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
            URLSession.shared.dataTask(with: request) { data, _, _ in
                let host = GoogleVideo.cacheHost(data.flatMap { String(data: $0, encoding: .utf8) })
                DispatchQueue.main.async {
                    guard let host else { done(ok, ms); return }
                    self.probeURL("https://" + host + "/generate_204") { nodeOK, _ in done(nodeOK, ms) }
                }
            }.resume()
        }
    }

    // MARK: errors

    fileprivate func copyErrorReport() {
        let text = ["Nimbus " + displayVersion(currentVersion), hudModel.notice, lastErrorRaw, loadDiagnostics()]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showNotice("Отчёт скопирован")
    }

    fileprivate func showTestError(_ row: TestRow) {
        let detail = row.detail.isEmpty ? "" : EngineErrors.explain(row.detail).text
        lastErrorRaw = row.detail
        showNotice(detail.isEmpty ? "«\(row.name)» не запустился." : "«\(row.name)» не запустился: \(detail)", error: true, diagnostics: true)
    }

    /// Unsaved list edits: save, drop or stay.
    fileprivate func confirmLeaveEditor() -> Bool {
        guard hudModel.page == .editor, hudModel.editorDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Сохранить изменения в списке «\(hudModel.editorTitle)»?"
        alert.addButton(withTitle: "Сохранить")
        alert.addButton(withTitle: "Не сохранять")
        alert.addButton(withTitle: "Отмена")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            saveCurrentList()
            hudModel.editorOriginal = hudModel.editorText
            return true
        case .alertSecondButtonReturn:
            hudModel.editorText = hudModel.editorOriginal
            return true
        default:
            return false
        }
    }

    // MARK: Telegram

    // MARK: proxy for phones

    private func startLanProxy() {
        lanProxy.start(port: LanProxy.defaultPort) { [weak self] error in
            guard let self else { return }
            guard error == nil else {
                self.hudModel.lanProxyOn = false
                self.keepAwake(false)
                try? self.writeState("0", to: self.dataFile("lan-proxy-enabled"))
                self.showNotice("Прокси для телефона не запустился: порт \(LanProxy.defaultPort) занят.", error: true)
                return
            }
            self.hudModel.lanProxyOn = true
            self.keepAwake(true)
            self.hudModel.lanProxyHost = LanProxyService.lanAddress() ?? ""
        }
    }

    fileprivate func toggleLanProxy() {
        if hudModel.lanProxyOn {
            lanProxy.stop()
            hudModel.lanProxyOn = false
            hudModel.lanProxyHost = ""
            keepAwake(false)
            try? writeState("0", to: dataFile("lan-proxy-enabled"))
        } else {
            try? writeState("1", to: dataFile("lan-proxy-enabled"))
            startLanProxy()
        }
    }

    fileprivate func copyLanProxy() {
        hudModel.lanProxyHost = LanProxyService.lanAddress() ?? ""
        guard !hudModel.lanProxyHost.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hudModel.lanProxyAddress, forType: .string)
    }

    fileprivate func loadTelegram() {
        let port = Int(readState(from: dataFile("telegram-port"))) ?? TelegramProxy.defaultPort
        hudModel.telegramPort = TelegramProxy.isValidPort(port) ? port : TelegramProxy.defaultPort
        hudModel.telegramPortText = String(hudModel.telegramPort)
        var secret = readState(from: dataFile("telegram-secret"))
        if !TelegramProxy.isValidSecret(secret) {
            // made once; the link in Telegram keeps working across restarts
            secret = TelegramProxy.newSecret()
            try? writeState(secret, to: dataFile("telegram-secret"))
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dataFile("telegram-secret").path)
        }
        hudModel.telegramSecret = secret
        hudModel.telegramOn = readState(from: dataFile("telegram-enabled")) == "1"
        if hudModel.telegramOn { startTelegram() }
    }

    private func startTelegram() {
        let port = hudModel.telegramPort
        hudModel.telegram = .checking
        telegramService.start(port: port, secretHex: hudModel.telegramSecret) { [weak self] error in
            guard let self else { return }
            if error != nil {
                self.hudModel.telegram = .bad
                self.showNotice("Прокси для Telegram не запустился: порт \(port) занят. Укажите другой на странице Telegram.", error: true)
                return
            }
            self.probeTelegram()
        }
    }

    fileprivate func toggleTelegram() {
        let on = !hudModel.telegramOn
        hudModel.telegramOn = on
        try? writeState(on ? "1" : "0", to: dataFile("telegram-enabled"))
        if on {
            startTelegram()
        } else {
            telegramService.stop()
            hudModel.telegram = .off
            hudModel.telegramMs = nil
        }
    }

    fileprivate func commitTelegramPort() {
        let text = hudModel.telegramPortText.trimmingCharacters(in: .whitespaces)
        guard let port = Int(text), TelegramProxy.isValidPort(port) else {
            hudModel.telegramPortText = String(hudModel.telegramPort)
            showNotice("Порт — число от 1024 до 65535", error: true)
            return
        }
        guard port != hudModel.telegramPort else { return }
        hudModel.telegramPort = port
        try? writeState(String(port), to: dataFile("telegram-port"))
        if hudModel.telegramOn {
            startTelegram()
            showNotice("Порт сменился. Подключите Telegram заново.")
        }
    }

    fileprivate func connectTelegram() {
        guard let url = URL(string: hudModel.telegramLink), NSWorkspace.shared.urlForApplication(toOpen: url) != nil else {
            showNotice("Telegram не установлен. Скопируйте ссылку и откройте её в Telegram.", error: true)
            return
        }
        NSWorkspace.shared.open(url)
    }

    fileprivate func copyTelegramLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hudModel.telegramLink, forType: .string)
    }

    fileprivate func probeTelegram() {
        guard hudModel.telegramOn, telegramService.running else { return }
        lastTelegramProbe = Date()
        if hudModel.telegram != .ok { hudModel.telegram = .checking }
        Task { @MainActor [weak self] in
            let ms = await TelegramService.probe()
            guard let self, self.hudModel.telegramOn else { return }
            self.hudModel.telegram = ms != nil ? .ok : .bad
            self.hudModel.telegramMs = ms
        }
    }

    // MARK: encrypted DNS

    fileprivate func toggleEncryptedDns() {
        if hudModel.encryptedDnsOn {
            hudModel.encryptedDnsOn = false
            try? writeState("0", to: dataFile("encrypted-dns"))
            followDns(interface: hudModel.networkInterface, networkChanged: false)
            // the watcher puts the old servers back within a second; answer until then
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, !self.hudModel.encryptedDnsOn else { return }
                self.dnsResolver.stop()
            }
            showNotice("Зашифрованный DNS выключен")
        } else {
            startEncryptedDns(announce: true)
        }
    }

    /// One password prompt per session: the root watcher follows dns-want and puts DNS back when the app is gone.
    private func startEncryptedDns(announce: Bool) {
        if busy {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startEncryptedDns(announce: announce) }
            return
        }
        guard dnsGuardStarted else {
            writeDnsWant("off")
            runPrivileged(script: "dns-guard.sh", arguments: ["start", dataRoot.path, String(getpid())], suppressErrorUI: true) { [weak self] failure in
                guard let self else { return }
                if let failure {
                    self.hudModel.encryptedDnsOn = false
                    self.showError(failure)
                    return
                }
                self.dnsGuardStarted = true
                self.startEncryptedDns(announce: announce)
            }
            return
        }
        dnsResolver.start { [weak self] error in
            guard let self else { return }
            if error != nil {
                self.hudModel.encryptedDnsOn = false
                try? self.writeState("0", to: self.dataFile("encrypted-dns"))
                self.showNotice("Не удалось включить зашифрованный DNS: порт 53 занят другой программой.", error: true)
                return
            }
            self.hudModel.encryptedDnsOn = true
            try? self.writeState("1", to: self.dataFile("encrypted-dns"))
            self.followDns(interface: self.hudModel.networkInterface, networkChanged: false)
            if announce {
                self.showNotice(self.vpnActive ? "Зашифрованный DNS включится, когда VPN отключится" : "Зашифрованный DNS включён")
            }
        }
    }

    /// Ours while on, awake and without a VPN; the original otherwise.
    fileprivate func followDns(interface: String, networkChanged: Bool) {
        if networkChanged { dnsResolver.resetYoutubeCache() }
        let step = EncryptedDNS.plan(
            enabled: hudModel.encryptedDnsOn && dnsGuardStarted && !asleep, vpnActive: vpnActive,
            resolverRunning: dnsResolver.running, applied: dnsApplied, networkChanged: networkChanged)
        switch step {
        case .none:
            return
        case .restore:
            writeDnsWant("off")
            dnsApplied = false
            dnsInterface = ""
        case .apply, .reapply:
            guard !interface.isEmpty else { return }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let order = Self.output("/usr/sbin/networksetup", ["-listnetworkserviceorder"])
                let service = NetworkServices.service(forDevice: interface, order: order)
                DispatchQueue.main.async {
                    guard let self, let service, self.hudModel.encryptedDnsOn, !self.vpnActive, !self.asleep else { return }
                    self.writeDnsWant("on " + service)
                    self.dnsApplied = true
                    self.dnsInterface = interface
                }
            }
        }
    }

    private func writeDnsWant(_ value: String) {
        try? (value + "\n").write(to: dataFile("dns-want"), atomically: true, encoding: .utf8)
    }

    private static func output(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func systemWillSleep() {
        asleep = true
        followDns(interface: hudModel.networkInterface, networkChanged: false)
    }

    private func systemDidWake() {
        asleep = false
        dnsResolver.resetYoutubeCache()
        // the network comes back a moment later; the next VPN check picks the interface up
        lastVpnProbe = .distantPast
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.followDns(interface: self.hudModel.networkInterface, networkChanged: true)
        }
    }

    // MARK: Не открывается сайт

    fileprivate func checkSite() {
        guard !hudModel.siteChecking, let host = SiteCheck.target(hudModel.siteInput) else { return }
        hudModel.siteTarget = host
        hudModel.siteChecking = true
        hudModel.siteVerdict = ""
        hudModel.siteCanAdd = false
        hudModel.siteRows = SiteStep.allCases.map { SiteRow(step: $0, result: .pending) }
        Task { @MainActor [weak self] in
            await SiteProbe.run(host) { step, result in
                guard let self else { return }
                self.hudModel.siteRows = self.hudModel.siteRows.map { $0.step == step ? SiteRow(step: step, result: result) : $0 }
            }
            self?.siteFinished(host)
        }
    }

    private func siteFinished(_ host: String) {
        guard host == hudModel.siteTarget else { return }
        hudModel.siteRows = hudModel.siteRows.map { $0.result == .pending ? SiteRow(step: $0.step, result: .skipped) : $0 }
        var results: [SiteStep: SiteResult] = [:]
        for row in hudModel.siteRows { results[row.step] = row.result }
        hudModel.siteVerdict = SiteCheck.verdict(results)
        hudModel.siteCanAdd = SiteCheck.offerAdd(results)
        hudModel.siteChecking = false
    }

    /// Into list-general-user.txt, re-apply, check again.
    fileprivate func addSiteToList() {
        let host = hudModel.siteTarget
        guard !host.isEmpty else { return }
        let url = dataRoot.appendingPathComponent("lists", isDirectory: true).appendingPathComponent(UserListIO.bypassDomains)
        do {
            let current = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try UserListIO.add(current, entry: host).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            showNotice("Не удалось сохранить список", error: true)
            return
        }
        hudModel.siteCanAdd = false
        hudModel.userEntries = loadUserEntries()
        guard isRunning() else {
            showNotice("Добавлено в обход: \(host). Включите обход и проверьте снова.")
            return
        }
        showNotice("Добавлено в обход: \(host)")
        runPrivileged(script: "restart.sh", arguments: []) { [weak self] failure in
            guard failure == nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.checkSite() }
        }
    }
}
