import AppKit
import SwiftUI

// Nimbus design system: colors, motion and small controls.
// «Сигнал»: monochrome, one brand red, dotted lines, 4 pt grid. Icon sources are in docs/brand.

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
    static let raised = c(SignalTokens.card)
    static let line = c(SignalTokens.line)
    static let line2 = c(SignalTokens.track)
    static let edge = c(SignalTokens.edge)
    static let hover = c(SignalTokens.hover)
    static let sel = c(SignalTokens.sel)
    static let kbd = c(SignalTokens.card)
    static let t1 = c(SignalTokens.t1)
    static let t2 = c(SignalTokens.t2)
    static let t3 = c(SignalTokens.t3)
    static let accent = c(SignalTokens.accent)
    static let onAccent = c(SignalTokens.onAccent)
    static let accentSoft = c(SignalTokens.accentSoft)
    static let warn = c(SignalTokens.warn)
    static let err = c(SignalTokens.accent)
    static let dotOff = c(SignalTokens.dotOff)
    static let ring = c(SignalTokens.ring)
    static let switchOff = c(SignalTokens.switchOff)
    static let scrim = c(SignalTokens.scrim)
    static let shadow = Color.black.opacity(0.35)

    static let width: CGFloat = 336
    static let panelHeight: CGFloat = 432
    static let radius: CGFloat = 16
    static let rowHeight: CGFloat = 32
    static let headerHeight: CGFloat = 44
    static let footerHeight: CGFloat = 40

    static let body = Font.system(size: 13)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let label = Font.system(size: 12, weight: .medium)
    static let small = Font.system(size: 12)
    static let hero = Font.system(size: 28, weight: .semibold)
    static func mono(_ size: CGFloat = 12, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension PanelAppearance {
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Motion

enum Motion {
    static var reduce: Bool { MotionSettings.reduceMotion }
    // Critically damped springs: fluid, no overshoot.
    static var snappy: Animation { reduce ? .easeOut(duration: 0.12) : .spring(response: 0.24, dampingFraction: 1) }
    static var smooth: Animation { reduce ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 1) }
    static var panel: Animation { reduce ? .easeOut(duration: 0.14) : .spring(response: 0.42, dampingFraction: 1) }
    static let staggerStep: Double = 0.022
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

/// Text that cross-fades with a small vertical shift whenever its value changes.
struct SwapText: View {
    let text: String
    var font: Font = NB.body
    var color: Color = NB.t1

    var body: some View {
        ZStack(alignment: .leading) {
            Text(text)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(1)
                .id(text)
                .transition(.textSwap)
        }
        .animation(Motion.snappy, value: text)
    }
}

/// Digits roll individually (SwiftUI numeric text transition).
struct RollingText: View {
    let text: String
    var font: Font = .system(size: 12.5)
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
        for name in MarkFrame.allAssetNames {
            loaded[name] = load(name)
        }
        return loaded
    }()

    static func image(for state: MarkState) -> NSImage {
        image(for: .still(state))
    }

    static func image(for frame: MarkFrame) -> NSImage {
        images[frame.assetName]!
    }

    private static func load(_ name: String) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image: NSImage
        if let url = locate(name, "pdf"), let loaded = NSImage(contentsOf: url) {
            image = loaded
        } else {
            image = NSImage(size: size)
            for file in [name, name + "@2x"] {
                if let url = locate(file, "png"), let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) {
                    rep.size = size
                    image.addRepresentation(rep)
                }
            }
        }
        image.size = size
        image.isTemplate = true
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
    private var state: MarkState?
    private var shown: MarkFrame?
    private var checkingStarted: TimeInterval?
    private var timer: DispatchSourceTimer?
    private var finishAt: TimeInterval?
    private var debounceWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var screenAsleep = false
    private var systemAsleep = false
    private var sessionInactive = false

    private var paused: Bool { screenAsleep || systemAsleep || sessionInactive }

    init(button: NSStatusBarButton) {
        self.button = button
        button.imagePosition = .imageOnly
        let center = NSWorkspace.shared.notificationCenter
        observe(center, NSWorkspace.screensDidSleepNotification) { $0.screenAsleep = true }
        observe(center, NSWorkspace.screensDidWakeNotification) { $0.screenAsleep = false }
        observe(center, NSWorkspace.willSleepNotification) { $0.systemAsleep = true }
        observe(center, NSWorkspace.didWakeNotification) { $0.systemAsleep = false }
        observe(center, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        observe(center, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false }
        observe(center, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { _ in }
        set(.off)
    }

    deinit {
        timer?.cancel()
        for token in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping (StatusMarkController) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            change(self)
            self.sync()
        })
    }

    /// With `debounceChecking`, a switch into `checking` only shows if it is still current after 250 ms.
    func set(_ next: MarkState, debounceChecking: Bool = false) {
        if next != .checking || next == state { cancelDebounce() }
        guard next != state else { return }
        if next == .checking, debounceChecking {
            if debounceWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    self?.debounceWork = nil
                    self?.apply(.checking)
                }
                debounceWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.checkingDebounce, execute: work)
            }
            return
        }
        cancelDebounce()
        apply(next)
    }

    /// Starts a new 20 s limit. For explicit user actions only.
    func userRestartedChecking() {
        cancelDebounce()
        checkingStarted = MotionClock.now()
        if state == .checking { sync() }
    }

    private func cancelDebounce() {
        debounceWork?.cancel()
        debounceWork = nil
    }

    private func apply(_ next: MarkState) {
        let previous = state
        state = next
        if next == .checking {
            checkingStarted = MotionClock.now()
        } else if previous == .checking {
            if next == .on, timer != nil, let delay = ConnectingMotion.finishDelay(elapsed: elapsed(), reduceMotion: MotionSettings.reduceMotion) {
                finishAt = MotionClock.now() + delay
                return
            }
            checkingStarted = nil
        }
        sync()
    }

    private func elapsed() -> TimeInterval {
        checkingStarted.map { MotionClock.now() - $0 } ?? 0
    }

    private func currentFrame() -> MarkFrame {
        ConnectingMotion.frame(for: state ?? .off, elapsed: elapsed(), reduceMotion: MotionSettings.reduceMotion, paused: paused)
    }

    private func sync() {
        if finishAt != nil {
            finishAt = nil
            if state != .checking { checkingStarted = nil }
        }
        let frame = currentFrame()
        show(frame)
        if case .connecting = frame {
            if timer == nil { startTimer() }
        } else {
            stopTimer()
        }
    }

    private func tick() {
        if let end = finishAt {
            let now = MotionClock.now()
            if now >= end - 0.001 {
                sync()
            } else {
                show(.connecting(ConnectingMotion.index(at: elapsed())))
            }
            return
        }
        let frame = currentFrame()
        show(frame)
        if case .connecting = frame { return }
        stopTimer()
    }

    private func show(_ frame: MarkFrame) {
        guard frame != shown else { return }
        shown = frame
        button?.image = StatusMarkImage.image(for: frame)
    }

    private func startTimer() {
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + ConnectingMotion.interval, repeating: ConnectingMotion.interval, leeway: .milliseconds(10))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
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
        HStack(spacing: 2) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NB.t2)
                    .frame(minWidth: 18, minHeight: 18)
                    .padding(.horizontal, key.count > 1 ? 4 : 0)
                    .background(NB.kbd, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(NB.line, lineWidth: 1))
            }
        }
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

/// 44×24 switch: a red track with a white knob when on, an outlined track with a ring knob when off.
struct NimbusSwitch: View {
    let isOn: Bool
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                if isOn {
                    Capsule().fill(NB.accent)
                    Circle().fill(Color.white).frame(width: 18, height: 18).padding(3)
                } else {
                    Capsule().strokeBorder(NB.switchOff, lineWidth: 1.5)
                    Circle().strokeBorder(NB.switchOff, lineWidth: 1.5).frame(width: 14, height: 14).padding(5)
                }
            }
            .frame(width: 44, height: 24)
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

/// Spaced capitals in the secondary color: «NIMBUS», «ОБХОД», «ПРИЛОЖЕНИЕ».
struct CapLabel: View {
    let text: String
    var kerning: CGFloat = 1.54

    init(_ text: String, kerning: CGFloat = 1.54) {
        self.text = text
        self.kerning = kerning
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .kerning(kerning)
            .foregroundStyle(NB.t2)
            .lineLimit(1)
    }
}

/// Shortcut hint as plain text, no keycap.
struct KeyHint: View {
    let text: String
    var color: Color = NB.t3

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).kerning(0.22).foregroundStyle(color)
    }
}

/// 36 pt outlined capsule; filled with the accent when it is the next thing to do.
struct PillButton: View {
    let title: String
    var hint = ""
    var accent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
                if !hint.isEmpty {
                    Text(hint).font(.system(size: 11, weight: .medium)).opacity(0.7)
                }
            }
            .foregroundStyle(accent ? NB.onAccent : NB.t1)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background {
                if accent {
                    Capsule().fill(NB.accent)
                } else {
                    Capsule().strokeBorder(NB.line, lineWidth: 1.5)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// A row of 28 pt capsules, one of them filled; used instead of menus inside the panel.
struct ChipPicker: View {
    let options: [SegmentOption]
    let selection: String
    var enabled = true
    let select: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let on = option.id == selection
                Button {
                    select(option.id)
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(on ? NB.solid : NB.t1)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background {
                            if on {
                                Capsule().fill(NB.t1)
                            } else {
                                Capsule().strokeBorder(NB.line, lineWidth: 1.5)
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

/// Service state by shape: dot works, open arc is being checked, ring is off, triangle gets no answer.
struct StateShape: View {
    let health: ServiceHealth

    var body: some View {
        switch health {
        case .ok:
            Circle().fill(NB.t1).frame(width: 9, height: 9).frame(width: 10, height: 10)
        case .bad:
            Triangle().fill(NB.warn).frame(width: 11, height: 10).frame(width: 12, height: 12)
        case .checking, .unknown:
            Circle().trim(from: 0, to: 0.75)
                .stroke(NB.t2, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 8.2, height: 8.2)
                .frame(width: 10, height: 10)
        case .off:
            Circle().strokeBorder(NB.ring, lineWidth: 1.5).frame(width: 9, height: 9).frame(width: 10, height: 10)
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

/// 1.5 pt dotted rule, horizontal or vertical.
struct DottedRule: View {
    var vertical = false

    var body: some View {
        GeometryReader { geo in
            Path { path in
                if vertical {
                    path.move(to: CGPoint(x: 0.75, y: 0))
                    path.addLine(to: CGPoint(x: 0.75, y: geo.size.height))
                } else {
                    path.move(to: CGPoint(x: 0, y: 0.75))
                    path.addLine(to: CGPoint(x: geo.size.width, y: 0.75))
                }
            }
            .stroke(NB.line, style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 1.5]))
        }
        .frame(width: vertical ? 1.5 : nil, height: vertical ? nil : 1.5)
    }
}

/// The big N of the panel drawn from dots; the dots carry the state (see `DotMark`).
struct DotMarkView: View {
    let state: MarkState
    var pitch: CGFloat = 8
    var dot: CGFloat = 6

    var body: some View {
        ZStack {
            DotMarkCanvas(state: state, pitch: pitch, dot: dot)
                .id(state)
                .transition(.opacity)
        }
        .frame(width: CGFloat(DotMark.columns) * pitch, height: CGFloat(DotMark.rows) * pitch)
        .animation(.easeOut(duration: 0.14), value: state)
        .accessibilityHidden(true)
    }
}

private struct DotMarkCanvas: View {
    let state: MarkState
    let pitch: CGFloat
    let dot: CGFloat

    var body: some View {
        let cells = DotMark.cells(for: state)
        Canvas { context, _ in
            for (index, kind) in cells.enumerated() {
                let cx = CGFloat(index % DotMark.columns) * pitch + pitch / 2
                let cy = CGFloat(index / DotMark.columns) * pitch + pitch / 2
                func circle(_ r: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                }
                switch kind {
                case .background, .gap:
                    context.fill(circle(1), with: .color(NB.dotOff))
                case .ring:
                    context.stroke(circle(dot / 2 - 0.75), with: .color(NB.ring), lineWidth: 1.5)
                case .ink:
                    context.fill(circle(dot / 2), with: .color(NB.t1))
                case .accent:
                    context.fill(circle(dot / 2), with: .color(NB.accent))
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
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(pressed ? NB.sel : (selected || hovering ? NB.hover : Color.clear))
            )
            .padding(.horizontal, 6)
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
            Text(title).font(NB.label).foregroundStyle(NB.t2)
            Spacer(minLength: 8)
            if !trailing.isEmpty {
                Text(trailing).font(.system(size: 11)).foregroundStyle(NB.t3).monospacedDigit().lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 30, alignment: .bottom)
        .padding(.bottom, 4)
    }
}

struct RowIcon: View {
    let name: String
    var color: Color = NB.t2

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 12.5, weight: .regular))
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
                Circle().stroke(NB.line2, lineWidth: 1.5)
                Circle().trim(from: 0, to: 0.25).stroke(NB.t2, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: 12, height: 12)
        }
        .frame(width: 16, height: 16)
    }
}
