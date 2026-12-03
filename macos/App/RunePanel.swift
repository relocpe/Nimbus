import AppKit

/// Runs nimbus-panel (Contents/MacOS/nimbus-panel) and keeps it fed: the main page is drawn there,
/// with Rune, in a non-activating panel under the status item. Everything it shows comes from
/// HUDModel through PanelBridge; its presses come back as `onAction`.
///
/// If the helper is missing, crashes twice, or NIMBUS_NATIVE_PANEL=1 is set, `available` turns
/// false and the app keeps using the SwiftUI panel.
final class RunePanel {
    /// Window size: the 300 pt panel, the tallest main page (520) and the 18 pt shadow margin.
    static let margin: Double = 18
    static let size = (width: 300 + 2 * margin, height: 520 + 2 * margin)

    var onAction: (String, String?) -> Void = { _, _ in }
    var onShown: () -> Void = {}
    var onHidden: (String) -> Void = { _ in }

    private(set) var isVisible = false
    private(set) var available: Bool
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var lastState = ""
    private var glyphsSent = false
    private var crashes = 0
    private var hiddenAt = Date.distantPast
    private weak var button: NSStatusBarButton?
    private var outsideMonitor: Any?
    /// The panel's window in Cocoa screen coordinates while it's open.
    private var frame = NSRect.zero
    private let executable: URL

    init(executable: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/nimbus-panel")) {
        self.executable = executable
        available = ProcessInfo.processInfo.environment["NIMBUS_NATIVE_PANEL"] != "1"
            && FileManager.default.isExecutableFile(atPath: executable.path)
    }

    // MARK: process

    private func ensureRunning() -> Bool {
        guard available else { return false }
        if let process, process.isRunning { return true }
        let p = Process()
        p.executableURL = executable
        let stdin = Pipe()
        let stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.standardError
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            DispatchQueue.main.async { self?.receive(chunk) }
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async { self?.exited(proc) }
        }
        do {
            try p.run()
        } catch {
            NSLog("Nimbus: nimbus-panel did not start: \(error)")
            available = false
            return false
        }
        process = p
        input = stdin.fileHandleForWriting
        lastState = ""
        glyphsSent = false
        return true
    }

    private func exited(_ proc: Process) {
        guard proc === process else { return }
        process = nil
        input = nil
        buffer.removeAll()
        if isVisible {
            closed()
            onHidden("exit")
        }
        if proc.terminationReason == .uncaughtSignal || proc.terminationStatus != 0 {
            crashes += 1
            NSLog("Nimbus: nimbus-panel exited (\(proc.terminationStatus)), \(crashes) time(s)")
            if crashes >= 2 { available = false }
        }
    }

    private func write(_ line: String) {
        guard let input, !line.isEmpty else { return }
        do {
            try input.write(contentsOf: Data((line + "\n").utf8))
        } catch {
            NSLog("Nimbus: nimbus-panel pipe: \(error)")
        }
    }

    func stop() {
        write(PanelBridge.quit)
        try? input?.close()
    }

    private func receive(_ chunk: Data) {
        for line in PanelBridge.lines(&buffer, appending: chunk) {
            guard let event = PanelBridge.event(line) else { continue }
            switch event {
            case .ready:
                break
            case .shown:
                onShown()
            case let .hidden(reason):
                guard isVisible else { continue }
                closed()
                onHidden(reason)
            case let .action(id, value):
                onAction(id, value)
            }
        }
    }

    // MARK: state

    func update(_ state: PanelBridge.State) {
        guard ensureRunning() else { return }
        if !glyphsSent {
            glyphsSent = true
            write(PanelBridge.glyphs(scale: 2, items: Self.symbolPNGs()))
        }
        let line = PanelBridge.line(state)
        if line != lastState {
            lastState = line
            write(line)
        }
    }

    // MARK: showing

    /// A click on the status item lands after the panel has already closed on blur; that click
    /// shouldn't reopen it.
    var recentlyHidden: Bool { Date().timeIntervalSince(hiddenAt) < 0.35 }

    func show(relativeTo button: NSStatusBarButton) {
        guard ensureRunning(), let window = button.window else { return }
        self.button = button
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = window.screen ?? NSScreen.main
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let mainHeight = NSScreen.screens.first?.frame.height ?? frame.height
        let menuBarBottom = min(anchor.minY, screen?.visibleFrame.maxY ?? anchor.minY)
        let origin = PanelBridge.placement(
            button: (Double(anchor.minX), Double(menuBarBottom), Double(anchor.width), Double(anchor.height)),
            screen: (Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)),
            mainHeight: Double(mainHeight), size: Self.size, margin: Self.margin)
        write(PanelBridge.show(x: origin.x, y: origin.y, width: Self.size.width, height: Self.size.height, align: "top"))
        isVisible = true
        button.highlight(true)
        self.frame = NSRect(x: origin.x, y: Double(mainHeight) - origin.y - Self.size.height, width: Self.size.width, height: Self.size.height)
            .insetBy(dx: Self.margin, dy: Self.margin)
        watchOutsideClicks()
    }

    func hide() {
        guard isVisible else { return }
        write(PanelBridge.hide)
        closed()
    }

    private func closed() {
        isVisible = false
        hiddenAt = Date()
        button?.highlight(false)
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil
    }

    /// The panel closes itself when it loses focus; this covers a click elsewhere while it never had it
    /// (another app's window or the desktop). Clicks inside the panel belong to nimbus-panel, so they show
    /// up here too and are skipped by position.
    private func watchOutsideClicks() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.isVisible, !self.frame.contains(NSEvent.mouseLocation) else { return }
            self.hide()
        }
    }

    // MARK: glyphs

    /// SF Symbols for the panel, as template PNGs at 2×: the same symbols, sizes and weights
    /// MainPage uses.
    static func symbolPNGs() -> [String: Data] {
        let symbols: [(String, String, CGFloat, NSFont.Weight, CGFloat)] = [
            ("more", "ellipsis", 14, .regular, 16),
            ("settings", "gearshape", 14, .regular, 16),
            ("test", "flask", 14, .regular, 16),
            ("lists", "list.bullet", 14, .regular, 16),
            ("diagnostics", "waveform.path.ecg", 14, .regular, 16),
            ("update", "arrow.triangle.2.circlepath", 14, .regular, 16),
            ("chevron", "chevron.up.chevron.down", 9, .semibold, 12),
        ]
        var out: [String: Data] = [:]
        for (name, symbol, size, weight, box) in symbols {
            if let png = templatePNG(symbol: symbol, pointSize: size, weight: weight, box: box, scale: 2) {
                out[name] = png
            }
        }
        return out
    }

    private static func templatePNG(symbol: String, pointSize: CGFloat, weight: NSFont.Weight, box: CGFloat, scale: CGFloat) -> Data? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
        let px = Int(box * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: box, height: box)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let s = image.size
        let rect = NSRect(x: (box - s.width) / 2, y: (box - s.height) / 2, width: s.width, height: s.height)
        image.draw(in: rect)
        NSColor.black.set()
        rect.fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
