// Renders the real popover (NimbusHUD.swift) and window (NimbusWindow.swift) with sample data to PNG.
// Used by .github/workflows/screenshots.yml; not part of the app build.
import AppKit
import SwiftUI

final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct Strategy {
    let id: String
    let name: String
}

@main
struct RenderHUD {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "screens"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let strategies = [
            "general", "general (ALT)", "general (ALT2)", "general (ALT3)", "general (ALT4)", "general (SIMPLE FAKE)",
        ].enumerated().map { Strategy(id: "s\($0.offset)", name: $0.element) }

        func base(_ m: HUDModel) {
            m.strategies = strategies
            m.selectedStrategyID = "s3"
            m.strategyName = "general (ALT3)"
            m.running = true
            m.loginEnabled = true
            m.ipsetMode = "loaded"
            m.gameFilterMode = "games"
            m.discord = .ok
            m.youtube = .ok
            m.discordMs = 42
            m.youtubeMs = 118
            m.lastProbe = Date().addingTimeInterval(-12)
            m.engineStarted = Date().addingTimeInterval(-8076)
            m.networkInterface = "en0"
            m.networkAddress = "203.0.113.24"
            m.vpnNote = "туннель utun4 · не трогаем"
            m.leaveAlone = "203.0.113.7, 203.0.113.0/24"
            m.appVersion = "1.9.0"
            m.versionTitle = "Версия 1.9.0"
            m.telegramOn = true
            m.telegram = .ok
            m.telegramMs = 64
            m.telegramSecret = "00112233445566778899aabbccddeeff"
        }
        let logText = """
        11:24:01 запуск · general (ALT3)
        11:31:44 WARN VPN interface utun3 appeared
        12:03:12 ERROR desync: fake rejected by 203.0.113.90:443
        12:14:31 discord.com:443 tls ok · 41 ms
        """
        let engineText = """
        11:24:01 pf anchor "nimbus" loaded · 14 rules
        11:24:01 hostlist list-general.txt · 1 240 domains
        12:03:12 fallback split2 · ttl 4
        """

        let lists = [
            ListInfo(id: "list-general.txt", title: "Основные", detail: "", badge: "", external: false, lines: 1240),
            ListInfo(id: "list-google.txt", title: "Google", detail: "", badge: "", external: false, lines: 491),
            ListInfo(id: "list-exclude.txt", title: "Исключения", detail: "", badge: "", external: false, lines: 86),
            ListInfo(id: "ipset-all.txt", title: "IP-набор", detail: "", badge: "", external: true, lines: 52113),
        ]
        let entries = [
            UserEntry(file: UserListIO.bypassDomains, value: "chatgpt.com"),
            UserEntry(file: UserListIO.bypassIpset, value: "203.0.113.0/24"),
            UserEntry(file: "list-exclude-user.txt", value: "gosuslugi.ru"),
        ]
        let diagnostics = [
            DiagnosticItem(level: "OK", name: "Движок", detail: "работает"),
            DiagnosticItem(level: "OK", name: "Правила pf", detail: "14 правил"),
            DiagnosticItem(level: "OK", name: "Discord", detail: "42 мс"),
            DiagnosticItem(level: "WARN", name: "VPN", detail: "utun3, включите автопаузу"),
            DiagnosticItem(level: "OK", name: "Списки", detail: "обновлены 2 ч назад"),
        ]
        let stem = "\(out)/macos"
        for dark in [true, false] {
            app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let theme = dark ? "dark" : "light"
            shoot("\(stem)-\(theme)-main", dark: dark, setup: { m in base(m) })
            shoot("\(stem)-\(theme)-main-problem", dark: dark, setup: { m in
                base(m)
                m.youtube = .bad
                m.youtubeMs = nil
            })
            shoot("\(stem)-\(theme)-main-off", dark: dark, setup: { m in
                base(m)
                m.running = false
                m.discord = .off
                m.youtube = .off
                m.gameFilterMode = "off"
            })
            shoot("\(stem)-\(theme)-main-checking", dark: dark, setup: { m in
                base(m)
                m.running = false
                m.switchIntent = true
                m.discord = .checking
                m.youtube = .checking
                m.discordMs = nil
                m.youtubeMs = nil
            })
            shootWindow("\(stem)-\(theme)-window-overview", dark: dark) { m in base(m) }
            shootWindow("\(stem)-\(theme)-window-overview-problem", dark: dark) { m in
                base(m)
                m.youtube = .bad
                m.youtubeMs = nil
            }
            shootWindow("\(stem)-\(theme)-window-methods", dark: dark) { m in
                base(m)
                m.page = .more
                m.testRows = [
                    TestRow(name: "general (ALT3)", score: "23/27", isBest: true),
                    TestRow(name: "general", score: "20/27", isBest: false),
                    TestRow(name: "general (ALT4)", score: "ошибка", isBest: false, detail: "pf did not load"),
                ]
                m.testBest = "general (ALT3)"
                m.applyBestEnabled = true
            }
            shootWindow("\(stem)-\(theme)-window-lists", dark: dark) { m in
                base(m)
                m.page = .lists
                m.userEntries = entries
                m.lists = lists
            }
            shootWindow("\(stem)-\(theme)-window-editor", dark: dark) { m in
                base(m)
                m.page = .editor
                m.editorName = "list-general-user.txt"
                m.editorTitle = "Основные"
                m.editorOriginal = "# свои домены для обхода\n\ndiscord.com\ndiscord.gg\nyoutube.com\n"
                m.editorText = m.editorOriginal + "chatgpt.com\n"
            }
            shootWindow("\(stem)-\(theme)-window-diagnostics", dark: dark) { m in
                base(m)
                m.page = .diagnostics
                m.diagnosticsElapsed = 0.84
                m.diagnostics = diagnostics
                m.logLines = LogParser.parse(logText, source: "nimbus") + LogParser.parse(engineText, source: "engine", startID: 100)
            }
            shootWindow("\(stem)-\(theme)-window-settings", dark: dark) { m in
                base(m)
                m.page = .settings
                m.encryptedDnsOn = true
            }
            shootWindow("\(stem)-\(theme)-window-telegram", dark: dark) { m in
                base(m)
                m.page = .telegram
            }
            shootWindow("\(stem)-\(theme)-window-phone", dark: dark) { m in
                base(m)
                m.page = .phone
                m.lanProxyOn = true
                m.lanProxyHost = "203.0.113.24"
            }
            shootWindow("\(stem)-\(theme)-window-phone-off", dark: dark) { m in
                base(m)
                m.page = .phone
            }
        shootWindow("\(stem)-\(theme)-window-games", dark: dark) { m in
                base(m)
                m.page = .games
                m.ipsetMode = "any"
            }
            shootWindow("\(stem)-\(theme)-window-site-check", dark: dark) { m in
                base(m)
                m.page = .diagnostics
                m.diagnostics = diagnostics
                m.dns = .substituted
                m.siteInput = "example.com"
                m.siteTarget = "example.com"
                m.siteRows = [
                    SiteRow(step: .dns, result: .ok),
                    SiteRow(step: .tcp, result: .ok),
                    SiteRow(step: .tls, result: .blocked),
                    SiteRow(step: .quic, result: .timeout),
                ]
                m.siteVerdict = SiteCheck.verdict([.dns: .ok, .tcp: .ok, .tls: .blocked, .quic: .timeout])
                m.siteCanAdd = true
            }
            shoot("\(stem)-\(theme)-main-pick-result", dark: dark, setup: { m in
                base(m)
                m.notice = "Подобран способ: general (ALT3)"
                m.noticeMethods = true
            })
            shoot("\(stem)-\(theme)-main-error", dark: dark, setup: { m in
                base(m)
                m.running = false
                m.discord = .off
                m.youtube = .off
                m.notice = EngineErrors.explain("pf did not load").text
                m.noticeError = true
                m.noticeDiagnostics = true
                m.noticeCopy = true
            })
        }
        menuBarSheet("\(out)/macos-menubar-icons")
        exit(0)
    }

    /// The menu bar icon at real size on light and dark bars (1× and 2×), every pose and frame.
    static func menuBarSheet(_ path: String) {
        let frames = MarkFrame.all
        let cell: CGFloat = 26
        let size = NSSize(width: CGFloat(frames.count) * cell + 12, height: 4 * cell + 8)
        for scale in [1, 2] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            for (row, dark) in [false, true].enumerated() {
                let y = size.height - 4 - CGFloat(row + 1) * cell * 2
                (dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1) : NSColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: y, width: size.width, height: cell * 2).fill()
                for (i, frame) in frames.enumerated() {
                    let image = StatusMarkImage.image(for: frame)
                    NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                        image.draw(in: NSRect(x: 6 + CGFloat(i) * cell + 4, y: y + cell - 9, width: 18, height: 18))
                    }
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            save(rep, to: path + (scale == 2 ? "@2x" : "") + ".png")
        }
    }

    /// Opens the real HUDController panel under a fake status item at the top of the main screen,
    /// optionally runs `then` (page switch, ⌘K) and captures the whole window, so the shot shows
    /// exactly what the window size and position give on a real Mac.
    static func shoot(_ path: String, dark: Bool, setup: (HUDModel) -> Void, then: ((HUDModel) -> Void)? = nil) {
        let model = HUDModel()
        setup(model)
        let controller = HUDController(model: model)
        let screen = NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 875)
        let anchor = NSRect(x: visible.midX - 12, y: visible.maxY, width: 24, height: 24)
        NSApp.activate(ignoringOtherApps: true)
        controller.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.show(below: anchor, on: screen)
        // CPU rendering on CI is slow; leave the open animation and row reveals plenty of time to finish
        RunLoop.current.run(until: Date().addingTimeInterval(2.5))
        if let then {
            then(model)
            RunLoop.current.run(until: Date().addingTimeInterval(2.0))
        }
        let window = controller.window
        guard let content = window.contentView else { return }
        let size = content.bounds.size
        let frame = window.frame
        let topGap = visible.maxY - (frame.maxY - HUDController.margin)
        print("\(path): window \(Int(size.width))x\(Int(size.height)), panel \(Int(controller.panelHeight)) pt, top gap \(Int(topGap)) pt, inside visibleFrame \(visible.contains(frame.insetBy(dx: HUDController.margin, dy: HUDController.margin)))")

        let scale = 2
        guard let panelRep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: panelRep)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        // a plain desktop-like backdrop under the translucent panel
        (dark ? NSColor(srgbRed: 0.11, green: 0.14, blue: 0.20, alpha: 1) : NSColor(srgbRed: 0.79, green: 0.84, blue: 0.91, alpha: 1)).setFill()
        NSRect(origin: .zero, size: size).fill()
        panelRep.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        save(rep, to: path + ".png")
        controller.close()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    }

    static func save(_ rep: NSBitmapImageRep, to path: String) {
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("saved \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
        }
    }

    /// The real window at 880×600, content only (the traffic lights live in the title bar view).
    static func shootWindow(_ path: String, dark: Bool, setup: (HUDModel) -> Void) {
        let model = HUDModel()
        setup(model)
        let controller = NimbusWindowController(model: model)
        NSApp.activate(ignoringOtherApps: true)
        controller.show(nil)
        guard let window = controller.nsWindow, let content = window.contentView else { return }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        RunLoop.current.run(until: Date().addingTimeInterval(2.5))
        let size = content.bounds.size
        guard let viewRep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: viewRep)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        viewRep.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        print("\(path): window \(Int(size.width))x\(Int(size.height))")
        save(rep, to: path + ".png")
        window.orderOut(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    }
}
