import AppKit
import SwiftUI

// Nimbus design system: colors, motion and small controls.

// MARK: - Tokens

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// Resolves to `dark` under Dark Aqua and to `light` otherwise.
    static func nimbus(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

enum NB {
    private static func c(_ t: ThemeColor) -> Color {
        Color(nsColor: .nimbus(
            light: NSColor(hex: t.light, alpha: t.lightAlpha),
            dark: NSColor(hex: t.dark, alpha: t.darkAlpha)
        ))
    }

    static let panel = c(SignalTokens.bg)
    static let solid = c(SignalTokens.solid)
    static let card = c(SignalTokens.card)
    static let border = c(SignalTokens.border)
    static let divider = c(SignalTokens.divider)
    static let control = c(SignalTokens.control)
    /// 1 px strokes on buttons and fields (solid, never translucent).
    static let line = border
    static let line2 = divider
    static let edge = border
    static let hover = c(SignalTokens.cardHover)
    static let sel = c(SignalTokens.sel)
    static let t1 = c(SignalTokens.t1)
    static let t2 = c(SignalTokens.t2)
    static let t3 = c(SignalTokens.t3)
    static let accent = c(SignalTokens.accent)
    static let accentFill = c(SignalTokens.accentFill)
    static let onAccent = c(SignalTokens.onAccent)
    static let accentSoft = c(SignalTokens.accentSoft)
    static let warn = c(SignalTokens.warn)
    static let err = c(SignalTokens.accent)
    static let dotOff = c(SignalTokens.dotOff)
    static let ring = t3
    static let scrim = c(SignalTokens.scrim)
    static let shadow = Color.black.opacity(0.35)

    static let width: CGFloat = 300
    /// Dictator-style window: sidebar + detail, opened from the compact menu bar.
    static let shellWidth: CGFloat = 920
    static let shellHeight: CGFloat = 620
    static let sidebarWidth: CGFloat = 208
    /// The panel hugs its content up to this height, then scrolls inside (the header stays).
    static let maxPanelHeight: CGFloat = 520
    /// Pages other than the main one (lists, logs, settings…) keep one steady height.
    static let pageHeight: CGFloat = 447
    static let padding: CGFloat = 16
    static let column: CGFloat = 268
    static let radius: CGFloat = 14
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 8
    static let cardPadding: CGFloat = 14
    static let rowHeight: CGFloat = 32
    static let footerHeight: CGFloat = 40

    // Type scale (spec §2): five sizes, SF Pro, no tracking except the overline.
    static let display = Font.system(size: 20, weight: .semibold)
    static let title = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    static let label = Font.system(size: 13, weight: .medium)
    static let caption = Font.system(size: 12)
    static let overline = Font.system(size: 11, weight: .semibold)
    static let keyHint = Font.system(size: 12, weight: .medium)
    /// Older name for caption, kept for the secondary pages.
    static let small = caption
    static func mono(_ size: CGFloat = 12, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Motion

enum Motion {
    static var reduce: Bool { MotionSettings.reduceMotion }
    // Critically damped springs: fluid, no overshoot.
    static var snappy: Animation { reduce ? .easeOut(duration: 0.12) : .spring(response: 0.24, dampingFraction: 1) }
    static var smooth: Animation { reduce ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 1) }
    static var panel: Animation { reduce ? .easeOut(duration: 0.14) : .spring(response: 0.42, dampingFraction: 1) }
    /// Sidebar capsule, 400 ms. Same curve as the Dictator nav film.
    static func selection(_ duration: Double = 0.4) -> Animation {
        reduce ? .easeOut(duration: 0.12) : .timingCurve(0.3, 1.2, 0.4, 1, duration: duration)
    }
    /// Icon flying from the sidebar row into the page header, 260 ms.
    static var flight: Animation { reduce ? .easeOut(duration: 0.12) : .timingCurve(0.35, 0, 0.25, 1, duration: 0.26) }
    /// Header tile settles after the flight. Stiffness 420, damping 17.
    static var pop: Animation { reduce ? .easeOut(duration: 0.12) : .interpolatingSpring(mass: 1, stiffness: 420, damping: 17) }
    static let staggerStep: Double = 0.022
}

enum PanelChrome {
    case hud, shell
}

private struct PanelChromeKey: EnvironmentKey {
    static let defaultValue = PanelChrome.hud
}

private struct PanelActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False from the moment the panel starts closing until it is shown again.
    var panelActive: Bool {
        get { self[PanelActiveKey.self] }
        set { self[PanelActiveKey.self] = newValue }
    }

    /// HUD popover uses a back chevron; the window uses the sidebar.
    var panelChrome: PanelChrome {
        get { self[PanelChromeKey.self] }
        set { self[PanelChromeKey.self] = newValue }
    }
}

/// Fades + lifts a row in when its page appears; rows reveal one after another.
struct StaggerReveal: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || Motion.reduce ? 0 : 6)
            .onAppear {
                let delay = Motion.reduce ? 0 : Double(min(index, 14)) * Motion.staggerStep
                withAnimation(Motion.smooth.delay(delay)) { shown = true }
            }
    }
}

extension View {
    func reveal(_ index: Int) -> some View { modifier(StaggerReveal(index: index)) }
}

/// Offset + blur + opacity; used for page morphs and swapped text.
struct BlurShift: ViewModifier {
    let x: CGFloat
    let y: CGFloat
    let blur: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x, y: y).blur(radius: blur).opacity(opacity)
    }
}

/// Offset + opacity only, for whole pages (see `AnyTransition.page`).
struct PageShift: ViewModifier {
    let x: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x).opacity(opacity)
    }
}

extension AnyTransition {
    static func page(forward: Bool) -> AnyTransition {
        if Motion.reduce { return .opacity }
        // No blur here: the Ещё, Списки, Логи and editor pages hold real text fields (AppKit views),
        // and blurring a page with AppKit views in it makes SwiftUI render the whole page offscreen
        // on every frame. Offset + opacity are plain layer properties and cost nothing per frame.
        let dx: CGFloat = 20
        return .asymmetric(
            insertion: .modifier(
                active: PageShift(x: forward ? dx : -dx, opacity: 0),
                identity: PageShift(x: 0, opacity: 1)
            ),
            removal: .modifier(
                active: PageShift(x: forward ? -dx : dx, opacity: 0),
                identity: PageShift(x: 0, opacity: 1)
            )
        )
    }

    /// Old text lifts and blurs out, new text rises in.
    static var textSwap: AnyTransition {
        if Motion.reduce { return .opacity }
        return .asymmetric(
            insertion: .modifier(
                active: BlurShift(x: 0, y: 5, blur: 2, opacity: 0),
                identity: BlurShift(x: 0, y: 0, blur: 0, opacity: 1)
            ),
            removal: .modifier(
                active: BlurShift(x: 0, y: -5, blur: 2, opacity: 0),
                identity: BlurShift(x: 0, y: 0, blur: 0, opacity: 1)
            )
        )
    }
}

/// Digits roll individually (SwiftUI numeric text transition).
struct RollingText: View {
    let text: String
    var font: Font = NB.body
    var color: Color = NB.t1

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .contentTransition(Motion.reduce ? .opacity : .numericText())
            .animation(Motion.smooth, value: text)
    }
}

// MARK: - The mark

enum StatusMarkImage {
    private static let images: [String: NSImage] = {
        var loaded: [String: NSImage] = [:]
        for frame in MarkFrame.all {
            loaded[frame.assetName] = load(frame.assetName, template: true)
        }
        return loaded
    }()

    static func image(for frame: MarkFrame) -> NSImage {
        images[frame.assetName]!
    }

    private static func load(_ name: String, template: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        for file in [name, name + "@2x"] {
            if let url = locate(file, "png"), let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) {
                rep.size = size
                image.addRepresentation(rep)
            }
        }
        image.isTemplate = template
        image.accessibilityDescription = "Nimbus"
        return image
    }

    private static func locate(_ name: String, _ ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }
        let fm = FileManager.default
        var roots = [URL(fileURLWithPath: fm.currentDirectoryPath)]
        roots.append(URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent())
        if let resources = Bundle.main.resourceURL {
            roots.append(resources)
        }
        for root in roots {
            let local = root.appendingPathComponent("\(name).\(ext)")
            if fm.fileExists(atPath: local.path) { return local }
            var dir = root
            for _ in 0..<6 {
                let url = dir.appendingPathComponent("macos/Resources/\(name).\(ext)")
                if fm.fileExists(atPath: url.path) { return url }
                dir.deleteLastPathComponent()
            }
        }
        return nil
    }
}

enum MotionClock {
    static func now() -> TimeInterval {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        let nanos = mach_continuous_time() * UInt64(info.numer) / UInt64(info.denom)
        return TimeInterval(nanos) / 1_000_000_000
    }
}

final class StatusMarkController {
    private static let checkingDebounce: TimeInterval = 0.25

    private weak var button: NSStatusBarButton?
    private var player = MarkPlayer()
    private var pauses = MarkPauses()
    private let motionOverride: Bool?
    private var shown: MarkFrame?
    private var timer: DispatchSourceTimer?
    private var debounceWork: DispatchWorkItem?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var windowObservation: NSKeyValueObservation?

    init(button: NSStatusBarButton, motionOverride: Bool? = nil) {
        self.button = button
        self.motionOverride = motionOverride
        button.imagePosition = .imageOnly
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.screenAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.screenAsleep = false }
        observe(workspace, NSWorkspace.willSleepNotification) { $0.systemAsleep = true }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.systemAsleep = false }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false }
        observe(workspace, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { _ in }
        let distributed = DistributedNotificationCenter.default()
        observe(distributed, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked = true }
        observe(distributed, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenLocked = false }
        pauses.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        observe(NotificationCenter.default, Notification.Name.NSProcessInfoPowerStateDidChange) {
            $0.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        observe(NotificationCenter.default, NSWindow.didChangeOcclusionStateNotification) { [weak button] pauses in
            guard let window = button?.window else { return }
            pauses.occluded = !window.occlusionState.contains(.visible)
        }
        windowObservation = button.observe(\.window, options: [.new]) { [weak self] button, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pauses.occluded = button.window.map { !$0.occlusionState.contains(.visible) } ?? false
                self.sync()
            }
        }
        sync()
    }

    deinit {
        timer?.cancel()
        for (center, token) in observers {
            center.removeObserver(token)
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping (inout MarkPauses) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            change(&self.pauses)
            self.sync()
        }
        observers.append((center, token))
    }

    /// With `debounceChecking`, a switch into `checking` only shows if it is still current after 250 ms.
    func set(_ next: MarkState, debounceChecking: Bool = false) {
        if next != .checking || next == player.state { cancelDebounce() }
        guard next != player.state else { return }
        if next == .checking, debounceChecking {
            if debounceWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.debounceWork = nil
                    self.player.set(.checking, now: MotionClock.now())
                    self.sync()
                }
                debounceWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.checkingDebounce, execute: work)
            }
            return
        }
        cancelDebounce()
        player.set(next, now: MotionClock.now())
        sync()
    }

    /// Starts a new 20 s limit. For explicit user actions only.
    func userRestartedChecking() {
        cancelDebounce()
        player.restartChecking(now: MotionClock.now())
        sync()
    }

    private func cancelDebounce() {
        debounceWork?.cancel()
        debounceWork = nil
    }

    private func sync() {
        var next = pauses
        next.reduceMotion = motionOverride.map { !$0 } ?? MotionSettings.reduceMotion
        let now = MotionClock.now()
        player.setPauses(next, now: now)
        render(now: now)
    }

    private func render(now: TimeInterval) {
        show(player.frame(at: now))
        if let wait = player.nextTick(at: now) {
            schedule(after: wait)
        } else {
            stopTimer()
        }
    }

    private func show(_ frame: MarkFrame) {
        if shown == frame { return }
        shown = frame
        button?.image = StatusMarkImage.image(for: frame)
    }

    private func schedule(after wait: TimeInterval) {
        let source: DispatchSourceTimer
        if let timer {
            source = timer
        } else {
            source = DispatchSource.makeTimerSource(queue: .main)
            source.setEventHandler { [weak self] in self?.render(now: MotionClock.now()) }
            timer = source
            source.resume()
        }
        source.schedule(deadline: .now() + wait + 0.002, repeating: .never, leeway: .milliseconds(12))
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

}

// MARK: - Controls

struct Keycap: View {
    let keys: [String]

    init(_ keys: String...) { self.keys = keys }
    init(keys: [String]) { self.keys = keys }

    var body: some View {
        KeyHint(text: keys.joined())
    }
}

struct PageScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.vertical) {
            content().frame(maxWidth: .infinity, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct Hairline: View {
    var body: some View {
        DottedRule()
    }
}

struct NimbusSwitch: View {
    let isOn: Bool
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                if isOn {
                    Capsule().fill(NB.accent)
                    Circle().fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                        .frame(width: 18, height: 18).padding(2)
                } else {
                    Capsule().fill(NB.card).overlay(Capsule().strokeBorder(NB.control, lineWidth: 1))
                    Circle().fill(Color.white).overlay(Circle().strokeBorder(NB.control, lineWidth: 1))
                        .frame(width: 18, height: 18).padding(2)
                }
            }
            .frame(width: 38, height: 22)
            .animation(Motion.snappy, value: isOn)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "включено" : "выключено")
    }
}

/// Overline: 11 pt semibold caps, +0.06 em.
struct CapLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(NB.overline)
            .tracking(0.66)
            .foregroundStyle(NB.t2)
            .lineLimit(1)
    }
}

/// macOS shortcut hint (⌘↩, ⌘F): 12 pt medium, t3.
struct KeyHint: View {
    let text: String
    var color: Color = NB.t3

    var body: some View {
        Text(text).font(NB.keyHint).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}

/// «Подобрать»: 28 high, at least 88 wide, never truncated. Normal = bg + 1 px border; failure = red fill.
struct PickButton: View {
    let title: String
    var hint = ""
    var accent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NB.controlRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(NB.bodyStrong).lineLimit(1).fixedSize()
                if !hint.isEmpty {
                    Text(hint).font(NB.keyHint).opacity(0.7).lineLimit(1).fixedSize()
                }
            }
            .foregroundStyle(accent ? NB.onAccent : NB.t1)
            .padding(.horizontal, 12)
            .frame(minWidth: 88)
            .frame(height: 28)
            .background {
                if accent {
                    shape.fill(NB.accentFill)
                } else {
                    shape.fill(NB.panel).overlay(shape.strokeBorder(NB.border, lineWidth: 1))
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

struct ChipPicker: View {
    let options: [SegmentOption]
    let selection: String
    var enabled = true
    var compact = false
    let select: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let on = option.id == selection
                Button {
                    select(option.id)
                } label: {
                    Text(option.title)
                        .font(NB.caption.weight(.medium))
                        .foregroundStyle(on ? NB.solid : NB.t1)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, compact ? 8 : 10)
                        .frame(height: compact ? 24 : 28)
                        .background {
                            if on {
                                Capsule().fill(NB.t1)
                            } else {
                                Capsule().strokeBorder(NB.border, lineWidth: 1)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .animation(Motion.snappy, value: selection)
    }
}

/// Service state glyph in a 16 pt box: dot 8, spinner 10, triangle 11×10, ring 9.
struct StateShape: View {
    let health: ServiceHealth

    var body: some View {
        Group {
            switch health {
            case .ok:
                Circle().fill(NB.t1).frame(width: 8, height: 8)
            case .bad:
                Triangle().fill(NB.warn).frame(width: 11, height: 10)
            case .checking, .unknown:
                ServiceSpinner()
            case .off:
                Circle().strokeBorder(NB.t3, lineWidth: 1.5).frame(width: 9, height: 9)
            }
        }
        .frame(width: 16, height: 16)
    }
}

/// 10 pt arc that turns while a probe runs (only while the panel is open; still under Reduce Motion).
struct ServiceSpinner: View {
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: Motion.reduce || !panelActive)) { t in
            let angle = Motion.reduce ? 0 : (t.date.timeIntervalSinceReferenceDate * 360).truncatingRemainder(dividingBy: 360)
            Circle().trim(from: 0, to: 0.75)
                .stroke(NB.t2, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .frame(width: 10, height: 10)
                .rotationEffect(.degrees(angle - 90))
        }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 1 px solid divider (the dotted rule is gone).
struct DottedRule: View {
    var vertical = false

    var body: some View {
        NB.divider
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// The panel's dot N, 36×42 (pitch 3, dot 2). It plays the red segment once when the panel opens
/// (`openEpoch`) and then stays a still picture, so nothing keeps redrawing in the panel. Reduce Motion skips it.
struct DotMarkView: View {
    let state: MarkState
    var openEpoch = 0
    var pitch: CGFloat = 3
    var dot: CGFloat = 2
    @Environment(\.panelActive) private var panelActive
    @State private var sweepFrom: Date?

    /// The epoch whose sweep already played, so coming back from another page doesn't replay it.
    private static var playedEpoch = -1

    var body: some View {
        ZStack {
            if let from = sweepFrom {
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                    let t = context.date.timeIntervalSince(from)
                    if let start = DotMark.sweepStart(at: t, state: state) {
                        DotMarkCanvas(cells: DotMark.sweepCells(for: state, start: start), pitch: pitch, dot: dot)
                    } else {
                        DotMarkCanvas(cells: DotMark.cells(for: state), pitch: pitch, dot: dot)
                            .task { sweepFrom = nil }
                    }
                }
            } else {
                DotMarkCanvas(cells: DotMark.cells(for: state), pitch: pitch, dot: dot)
                    .id(state)
                    .transition(.opacity)
            }
        }
        .frame(width: CGFloat(DotMark.columns) * pitch, height: CGFloat(DotMark.rows) * pitch)
        .animation(.easeOut(duration: 0.14), value: state)
        .onAppear(perform: playIfOpened)
        .onChange(of: openEpoch) { _, _ in playIfOpened() }
        .onChange(of: state) { _, _ in sweepFrom = nil }
        .accessibilityHidden(true)
    }

    private func playIfOpened() {
        guard Self.playedEpoch != openEpoch else { return }
        Self.playedEpoch = openEpoch
        guard panelActive, !Motion.reduce, DotMark.playsSweep(state) else { return }
        sweepFrom = Date()
    }
}

private struct DotMarkCanvas: View {
    let cells: [DotKind]
    let pitch: CGFloat
    let dot: CGFloat

    var body: some View {
        Canvas { context, _ in
            for (index, kind) in cells.enumerated() {
                let cx = CGFloat(index % DotMark.columns) * pitch + pitch / 2
                let cy = CGFloat(index / DotMark.columns) * pitch + pitch / 2
                let r = dot / 2
                let circle = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                switch kind {
                case .background, .gap:
                    // grid dots are noise at this size
                    if pitch >= 4 { context.fill(Path(ellipseIn: CGRect(x: cx - 0.75, y: cy - 0.75, width: 1.5, height: 1.5)), with: .color(NB.dotOff)) }
                case .ring:
                    context.fill(circle, with: .color(NB.dotOff))
                case .ink:
                    context.fill(circle, with: .color(NB.t1))
                case .accent:
                    context.fill(circle, with: .color(NB.accent))
                }
            }
        }
    }
}

/// Dense 32 pt row with hover/selection fill.
struct RowButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        RowChrome(selected: selected, pressed: configuration.isPressed) { configuration.label }
    }
}

struct RowChrome<Content: View>: View {
    var selected = false
    var pressed = false
    @ViewBuilder let content: () -> Content
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) { content() }
            .font(NB.body)
            .foregroundStyle(NB.t1)
            .padding(.horizontal, 10)
            .frame(height: NB.rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(pressed ? NB.sel : (selected || hovering ? NB.hover : Color.clear))
            )
            .padding(.horizontal, -10)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.08), value: hovering)
    }
}

struct SectionLabel: View {
    let title: String
    var trailing: String = ""

    var body: some View {
        HStack {
            CapLabel(title)
            Spacer(minLength: 8)
            if !trailing.isEmpty {
                Text(trailing).font(NB.caption).foregroundStyle(NB.t3).monospacedDigit().lineLimit(1)
            }
        }
        .frame(height: 30, alignment: .bottom)
        .padding(.bottom, 4)
    }
}

struct RowIcon: View {
    let name: String
    var color: Color = NB.t2

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(color)
            .frame(width: 16, height: 16)
    }
}

/// Drop shadow for a rounded panel, drawn as its own static layer behind it. SwiftUI's `.shadow` on the
/// panel blurred the panel's own pixels, so it was recomputed on every frame of every animation inside;
/// this one only depends on the size. The inside of the shape is cut out so the translucent panel
/// isn't darkened from below.
struct ShapeShadow: View {
    struct Layer {
        var opacity: Double
        var radius: CGFloat
        var y: CGFloat
    }

    var cornerRadius: CGFloat
    var layers: [Layer]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            ForEach(layers.indices, id: \.self) { i in
                shape
                    .fill(Color.black)
                    .shadow(color: .black.opacity(layers[i].opacity), radius: layers[i].radius, y: layers[i].y)
            }
        }
        .mask {
            Rectangle()
                .padding(-64)
                .overlay(shape.blendMode(.destinationOut))
                .compositingGroup()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Visual effect material behind the panel tint.
struct PanelMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Small arc spinner used while a diagnostic check is running.
struct ArcSpinner: View {
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: Motion.reduce || !panelActive)) { t in
            let angle = Motion.reduce ? 0 : (t.date.timeIntervalSinceReferenceDate * 480).truncatingRemainder(dividingBy: 360)
            ZStack {
                Circle().stroke(NB.divider, lineWidth: 1.5)
                Circle().trim(from: 0, to: 0.25).stroke(NB.t2, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: 12, height: 12)
        }
        .frame(width: 16, height: 16)
    }
}
