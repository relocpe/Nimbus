import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Nimbus r5 «Инверсия»: graphite and white, inverted capsules, Dictator motion.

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

    static func nimbus(_ t: ThemeColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hc = MotionSettings.increaseContrast
            if dark {
                let alpha = hc ? (t.highContrastDarkAlpha ?? t.darkAlpha) : t.darkAlpha
                return NSColor(hex: t.dark, alpha: alpha)
            } else {
                let alpha = hc ? (t.highContrastLightAlpha ?? t.lightAlpha) : t.lightAlpha
                return NSColor(hex: t.light, alpha: alpha)
            }
        }
    }
}

enum NB {
    private static func c(_ t: ThemeColor) -> Color { Color(nsColor: .nimbus(t)) }

    static let page = c(InkTokens.page)
    static let pop = c(InkTokens.pop)
    static let side = c(InkTokens.side)
    static let card = c(InkTokens.card)
    static let card2 = c(InkTokens.card2)
    static let sep = c(InkTokens.sep)
    static let t1 = c(InkTokens.t1)
    static let t2 = c(InkTokens.t2)
    static let line = c(InkTokens.line)
    static let cardStroke = c(InkTokens.cardStroke)
    static let focusRing = c(InkTokens.focusRing)
    static let tile = c(InkTokens.tile)
    static let tileGlyph = c(InkTokens.tileGlyph)
    static let ink = c(InkTokens.ink)
    static let onInk = c(InkTokens.onInk)
    static let onInk2 = c(InkTokens.onInk2)
    static let button = c(InkTokens.button)
    static let term = c(InkTokens.term)
    static let termText = c(InkTokens.termText)
    static let termText2 = c(InkTokens.termText2)
    static let popCard = c(InkTokens.popCard)
    static let popButton = c(InkTokens.popButton)
    static let toggleOnTrack = c(InkTokens.toggleOnTrack)
    static let toggleOnKnob = c(InkTokens.toggleOnKnob)
    static let toggleOffFill = c(InkTokens.toggleOffFill)
    static let toggleOffLine = c(InkTokens.toggleOffLine)
    static let popoverToggleOnTrack = c(InkTokens.popoverToggleOnTrack)
    static let popoverToggleOnKnob = c(InkTokens.popoverToggleOnKnob)

    static let popoverWidth: CGFloat = 300
    /// The popover hugs its content up to this height, then scrolls inside.
    static let maxPanelHeight: CGFloat = 560
    static let sidebarWidth: CGFloat = 196
    static let windowSize = CGSize(width: 880, height: 600)
    static let grid: CGFloat = 4
    static let windowPadding: CGFloat = 32
    static let cardRadius: CGFloat = 12
    static let rowHeight: CGFloat = 44

    // 4-step typography scale synced with design/tokens.json (30 / 15 / 13 / 11.5)
    static let display = Font.system(size: 30, weight: .bold, design: .rounded)
    static let heading = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13)
    static let rowTitle = Font.system(size: 13, weight: .medium)
    static let secondary = Font.system(size: 11.5)
    static let groupLabel = Font.system(size: 13, weight: .semibold)
    static let buttonFont = Font.system(size: 13, weight: .semibold)
    static func rounded(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static func mono(_ size: CGFloat = 11.5, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Motion (numbers from Telegram Dictator, see docs/details.md)

enum Motion {
    static var reduce: Bool { MotionSettings.reduceMotion }
    /// Reduce Motion: every movement becomes a 150 ms cross-fade.
    static let reduced = Animation.easeInOut(duration: 0.15)
    static func rm(_ a: Animation) -> Animation { reduce ? reduced : a }

    /// Landing of the flying tile, badges. k 420, c 17.
    static var pop: Animation { rm(.interpolatingSpring(mass: 1, stiffness: 420, damping: 17)) }
    /// Page blocks, popover open, state values. k 380, c 32.
    static var cascade: Animation { rm(.interpolatingSpring(mass: 1, stiffness: 380, damping: 32)) }
    /// Switch knob and track: response 0.47, ζ 0.70 (4.6 % overshoot).
    static var toggle: Animation { rm(.spring(response: 0.47, dampingFraction: 0.70)) }
    static func easeOut(_ d: Double) -> Animation { rm(.timingCurve(0.22, 1, 0.36, 1, duration: d)) }
    static func selection(_ d: Double = 0.26) -> Animation { rm(.timingCurve(0.3, 1.2, 0.4, 1, duration: d)) }
    static var flight: Animation { rm(.timingCurve(0.35, 0, 0.25, 1, duration: 0.26)) }
    static var press: Animation { rm(.timingCurve(0.42, 0, 0.58, 1, duration: 0.2)) }
    static var close: Animation { rm(.timingCurve(0.42, 0, 1, 1, duration: 0.15)) }
    /// Older names used by the controllers.
    static var snappy: Animation { close }
    static var smooth: Animation { cascade }
    static var panel: Animation { cascade }

    static func cascadeDelay(_ i: Int) -> Double { 0.05 + Double(min(i, 12)) * 0.012 }
}

private struct PanelActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False while the popover is closed; ambient animations run only when someone can see them.
    var panelActive: Bool {
        get { self[PanelActiveKey.self] }
        set { self[PanelActiveKey.self] = newValue }
    }
}

/// Page blocks come in one after another: opacity 150 ms, 14 pt lift on the cascade spring.
struct CascadeIn: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || Motion.reduce ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                if Motion.reduce {
                    withAnimation(Motion.reduced) { shown = true }
                    return
                }
                let delay = Motion.cascadeDelay(index)
                withAnimation(.linear(duration: 0.15).delay(delay)) { shown = true }
                withAnimation(Motion.cascade.delay(delay)) { shown = true }
            }
    }
}

/// Titles: blur 6 and 8 pt below, opacity 450 ms, position 600 ms.
struct BlurIn: ViewModifier {
    let visible: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: visible || Motion.reduce ? 0 : 6)
            .offset(y: visible || Motion.reduce ? 0 : 8)
            .opacity(visible ? 1 : 0)
    }
}

/// The old title lifts and blurs out.
struct BlurOut: ViewModifier {
    let gone: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: gone && !Motion.reduce ? 6 : 0)
            .offset(y: gone && !Motion.reduce ? -4 : 0)
            .opacity(gone ? 0 : 1)
    }
}

extension AnyTransition {
    static var blurTitle: AnyTransition {
        if Motion.reduce { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: BlurIn(visible: false), identity: BlurIn(visible: true)),
            removal: .modifier(active: BlurOut(gone: true), identity: BlurOut(gone: false))
        )
    }

    static var toast: AnyTransition {
        Motion.reduce ? .opacity : .offset(y: 12).combined(with: .opacity)
    }
}

extension View {
    func cascadeIn(_ index: Int) -> some View { modifier(CascadeIn(index: index)) }
    /// Older name.
    func reveal(_ index: Int) -> some View { modifier(CascadeIn(index: index)) }
}

/// Buttons shrink to 0.93 while pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduce ? 0.93 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// Sidebar rows give a subtle 0.98 press feedback.
struct SidebarPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduce ? 0.98 : 1)
            .animation(Motion.rm(.easeOut(duration: 0.1)), value: configuration.isPressed)
    }
}

/// Digits roll individually.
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
            .animation(Motion.selection(0.45), value: text)
    }
}

// MARK: - The mark

/// Menu bar images: one colour set per menu bar appearance, picked when the bar draws.
enum StatusMarkImage {
    private static var cache: [MarkFrame: NSImage] = [:]

    static func image(for frame: MarkFrame) -> NSImage {
        if let image = cache[frame] { return image }
        let image = make(frame)
        cache[frame] = image
        return image
    }

    private static func make(_ frame: MarkFrame) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let light = reps(frame.assetName, size: size)
        let dark = reps(frame.darkAssetName, size: size)
        let image = NSImage(size: size, flipped: false) { rect in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSGraphicsContext.current?.imageInterpolation = .none
            (isDark ? dark : light).draw(in: rect)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "Nimbus"
        return image
    }

    private static func reps(_ name: String, size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        for file in [name, name + "@2x"] {
            if let url = locate(file, "png"), let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) {
                rep.size = size
                image.addRepresentation(rep)
            }
        }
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

/// The still pixel N of a state, as in the menu bar (popover header, sidebar).
struct MarkImage: View {
    let state: MarkState
    var size: CGFloat = 18

    private var frame: MarkFrame { .pose(MarkPose(state)) }

    var body: some View {
        Image(nsImage: StatusMarkImage.image(for: frame))
            .interpolation(.none)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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

    /// The status item was clicked: the mark drops a pixel for two frames.
    func click() {
        player.click(now: MotionClock.now())
        render(now: MotionClock.now())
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

// MARK: - Components

struct Hairline: View {
    var body: some View { NB.sep.frame(height: 1) }
}

/// Dark square tile with a white glyph: the icon of every section and row.
struct Tile: View {
    let symbol: String
    var size: CGFloat = 20
    var inverted = false

    var body: some View {
        RoundedRectangle(cornerRadius: size >= 40 ? 10 : size >= 28 ? 8 : 6, style: .continuous)
            .fill(inverted ? NB.onInk : NB.tile)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(inverted ? NB.ink : NB.tileGlyph)
            )
            .accessibilityHidden(true)
    }
}

/// Primary action: ink capsule, onInk text.
struct InkButton: View {
    let title: String
    var symbol: String?
    var height: CGFloat = 32
    var inverted = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
                Text(title).font(NB.buttonFont).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, height >= 40 ? 20 : 14)
            .frame(height: height)
            .foregroundStyle(inverted ? NB.ink : NB.onInk)
            .background(Capsule().fill(inverted ? NB.onInk : NB.ink))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Secondary action: light grey capsule with hover state.
struct PillButton: View {
    let title: String
    var symbol: String?
    var height: CGFloat = 32
    var fill: Color = NB.button
    var minWidth: CGFloat? = nil
    var enabled = true
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(NB.buttonFont).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(minWidth: minWidth)
            .frame(height: height)
            .foregroundStyle(NB.t1)
            .background(Capsule().fill(hovered && enabled ? NB.card2 : fill))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovered = $0 }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Inline copy button: turns into «Скопировано» with a checkmark for 1.4 s in place.
struct CopyButton: View {
    let title: String
    var height: CGFloat = 32
    var minWidth: CGFloat = 116
    var enabled = true
    let action: () -> Void
    @State private var copied = false
    @State private var hovered = false
    @State private var resetWork: DispatchWorkItem?

    var body: some View {
        Button {
            action()
            resetWork?.cancel()
            withAnimation(Motion.rm(.easeOut(duration: 0.12))) { copied = true }
            let work = DispatchWorkItem {
                withAnimation(Motion.rm(.easeOut(duration: 0.15))) { copied = false }
            }
            resetWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
        } label: {
            HStack(spacing: 5) {
                if copied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .transition(Motion.reduce ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                }
                Text(copied ? "Скопировано" : title)
                    .font(NB.buttonFont)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(minWidth: minWidth)
            .frame(height: height)
            .foregroundStyle(NB.t1)
            .background(Capsule().fill(hovered && enabled ? NB.card2 : NB.button))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovered = $0 }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Outline capsule on top of an ink block («Выключить»).
struct OutlineButton: View {
    let title: String
    var onInk = true
    var height: CGFloat = 32
    var enabled = true
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(NB.buttonFont)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(height: height)
                .foregroundStyle(onInk ? NB.onInk : NB.t1)
                .background(Capsule().fill(!onInk && hovered && enabled ? NB.card2 : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: height / 2, style: .circular).strokeBorder(onInk ? NB.onInk2 : NB.line, lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovered = $0 }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Switch v2: 44×20 track, 26×16 knob, spring 0.47/0.70, knob stretches while pressed; keyboard-focusable Button.
struct NimbusSwitch: View {
    let isOn: Bool
    var enabled = true
    var label: String = ""
    let action: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private var reduce: Bool { Motion.reduce || envReduceMotion }

    var body: some View {
        Button { if enabled { action() } } label: {
            SwitchTrack(isOn: isOn, reduce: reduce)
        }
        .buttonStyle(SwitchButtonStyle(isOn: isOn, reduce: reduce))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .focused($focused)
        .overlay(
            Capsule()
                .strokeBorder(NB.focusRing, lineWidth: 2)
                .padding(-3)
                .opacity(focused ? 1 : 0)
        )
        .accessibilityLabel(label.isEmpty ? "Переключатель" : label)
        .accessibilityValue(isOn ? "Вкл" : "Выкл")
    }
}

private struct SwitchTrack: View {
    let isOn: Bool
    let reduce: Bool
    var pressed = false

    var body: some View {
        let knobWidth: CGFloat = pressed && !reduce ? 30 : 26
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? NB.toggleOnTrack : NB.toggleOffFill)
                .overlay(Capsule().strokeBorder(isOn ? Color.clear : NB.toggleOffLine, lineWidth: 1.5))
            Capsule()
                .fill(isOn ? NB.toggleOnKnob : NB.toggleOffLine)
                .frame(width: knobWidth, height: 16)
                .padding(2)
        }
        .frame(width: 44, height: 20)
        .contentShape(Capsule())
        .animation(reduce ? Motion.reduced : Motion.toggle, value: isOn)
        .animation(reduce ? Motion.reduced : Motion.press, value: pressed)
    }
}

private struct SwitchButtonStyle: ButtonStyle {
    let isOn: Bool
    let reduce: Bool

    func makeBody(configuration: Configuration) -> some View {
        SwitchTrack(isOn: isOn, reduce: reduce, pressed: configuration.isPressed)
    }
}

/// Compact calm monochrome switch for the popover (36×20, 14 pt knob): never competes with the primary ink capsule.
struct PopoverSwitch: View {
    let isOn: Bool
    var enabled = true
    var label: String = ""
    let action: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private var reduce: Bool { Motion.reduce || envReduceMotion }

    var body: some View {
        Button { if enabled { action() } } label: {
            PopoverSwitchTrack(isOn: isOn, reduce: reduce)
        }
        .buttonStyle(PopoverSwitchButtonStyle(isOn: isOn, reduce: reduce))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .focused($focused)
        .overlay(
            Capsule()
                .strokeBorder(NB.focusRing, lineWidth: 2)
                .padding(-3)
                .opacity(focused ? 1 : 0)
        )
        .accessibilityLabel(label.isEmpty ? "Переключатель" : label)
        .accessibilityValue(isOn ? "Вкл" : "Выкл")
    }
}

private struct PopoverSwitchTrack: View {
    let isOn: Bool
    let reduce: Bool
    var pressed = false

    var body: some View {
        let knobWidth: CGFloat = pressed && !reduce ? 17 : 14
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? NB.popoverToggleOnTrack : NB.toggleOffFill)
                .overlay(Capsule().strokeBorder(isOn ? Color.clear : NB.toggleOffLine, lineWidth: 1))
            Capsule()
                .fill(isOn ? NB.popoverToggleOnKnob : NB.line)
                .frame(width: knobWidth, height: 14)
                .padding(3)
        }
        .frame(width: 36, height: 20)
        .contentShape(Capsule())
        .animation(reduce ? Motion.reduced : Motion.toggle, value: isOn)
        .animation(reduce ? Motion.reduced : Motion.press, value: pressed)
    }
}

private struct PopoverSwitchButtonStyle: ButtonStyle {
    let isOn: Bool
    let reduce: Bool

    func makeBody(configuration: Configuration) -> some View {
        PopoverSwitchTrack(isOn: isOn, reduce: reduce, pressed: configuration.isPressed)
    }
}

/// Segmented control: the selected option is an ink capsule that slides over.
struct InkSegmented: View {
    let options: [SegmentOption]
    let selection: String
    var enabled = true
    let select: (String) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let on = option.id == selection
                Button {
                    if !on { select(option.id) }
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .foregroundStyle(on ? NB.onInk : NB.t1)
                        .background {
                            if on {
                                Capsule().fill(NB.ink).matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(NB.button))
        .animation(Motion.selection(), value: selection)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// Group heading above a card: 13 semibold, optional trailing text.
struct GroupLabel<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(NB.groupLabel).foregroundStyle(NB.t1)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 4)
    }
}

extension GroupLabel where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// Rounded grey card holding rows with a subtle 1 px hairline.
struct Card<Content: View>: View {
    var fill: Color = NB.card
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NB.cardRadius, style: .continuous)
        VStack(spacing: 0) { content() }
            .background(shape.fill(fill))
            .clipShape(shape)
            .overlay(shape.strokeBorder(NB.cardStroke, lineWidth: 1))
    }
}

/// Divider between rows, inset past the tile.
struct RowDivider: View {
    var inset: CGFloat = 44
    var body: some View { NB.sep.frame(height: 1).padding(.leading, inset) }
}

/// A 44 pt row: tile, title, trailing accessory.
struct InkRow<Trailing: View>: View {
    var symbol: String?
    let title: String
    var height: CGFloat = NB.rowHeight
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let symbol { Tile(symbol: symbol) }
            Text(title).font(NB.rowTitle).foregroundStyle(NB.t1).lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: height)
        .contentShape(Rectangle())
    }
}

extension InkRow where Trailing == EmptyView {
    init(symbol: String? = nil, title: String, height: CGFloat = NB.rowHeight) {
        self.init(symbol: symbol, title: title, height: height) { EmptyView() }
    }
}

/// Value on the right of a row, with a chevron when the row opens something.
struct RowValue: View {
    let text: String
    var chevron = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(NB.body).foregroundStyle(NB.t2).lineLimit(1)
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(NB.line)
            }
        }
    }
}

/// Outlined or muted badge («обход», «исключение»); filled only for a single primary highlight.
struct InkBadge: View {
    let text: String
    var filled = false
    var muted = false

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .foregroundStyle(filled && !muted ? NB.onInk : NB.t1)
            .background(Capsule().fill(muted ? NB.card2 : (filled ? NB.ink : Color.clear)))
            .overlay(Capsule().strokeBorder((filled || muted) ? Color.clear : NB.line, lineWidth: 1))
    }
}

/// Round check mark: ink filled when on, outlined circle when off.
struct CheckCircle: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(on ? Color.clear : NB.line, lineWidth: 1.5)
            if on {
                Circle().fill(NB.ink)
                Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(NB.onInk)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .frame(width: 18, height: 18)
        .animation(Motion.pop, value: on)
    }
}

/// Spinning arc for work in progress.
struct ArcSpinner: View {
    var color: Color = NB.t1
    var size: CGFloat = 14
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: Motion.reduce || !panelActive)) { t in
            let angle = Motion.reduce ? 0 : (t.date.timeIntervalSinceReferenceDate * 400).truncatingRemainder(dividingBy: 360)
            Circle()
                .trim(from: 0, to: 0.7)
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees(angle))
        }
        .frame(width: size, height: size)
    }
}

/// Diagonal hatching of the fault block.
struct Hatch: Shape {
    var spacing: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += spacing
        }
        return p
    }
}

/// Ring that expands and fades every 1.8 s while running.
private struct Ping: View {
    let color: Color
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: Motion.reduce || !active)) { t in
            let p = Motion.reduce ? 1 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
            Circle()
                .stroke(color, lineWidth: 1.5)
                .scaleEffect(0.36 + 0.9 * p)
                .opacity(Motion.reduce ? 0 : 0.6 * (1 - p))
        }
    }
}

/// Light band that sweeps across the ink block while checking (900 ms).
struct Glint: View {
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: Motion.reduce || !panelActive)) { t in
                let cycle = 1.6
                let p = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle) / 0.9
                LinearGradient(colors: [.clear, NB.onInk.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.45)
                    .rotationEffect(.degrees(18))
                    .offset(x: -geo.size.width * 0.5 + geo.size.width * 1.6 * min(p, 1))
                    .opacity(p <= 1 && !Motion.reduce ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
    }
}

/// One status word, rounded bold. Changes blur in and out.
struct StatusWord: View {
    let state: MarkState
    var size: CGFloat = 32
    var color: Color = NB.t1

    static func word(_ state: MarkState) -> String {
        switch state {
        case .off: return "Выключен"
        case .on: return "Работает"
        case .checking: return "Проверка"
        case .problem: return "Сбой"
        }
    }

    var busy = false

    var body: some View {
        ZStack(alignment: .leading) {
            Text(Self.word(state))
                .font(NB.rounded(size))
                .foregroundStyle(color)
                .opacity(busy ? 0.65 : 1)
                .lineLimit(1)
                .fixedSize()
                .id(state)
                .transition(Motion.reduce ? .opacity : .asymmetric(
                    insertion: .offset(y: 4).combined(with: .opacity),
                    removal: .offset(y: -4).combined(with: .opacity)
                ))
        }
        .animation(Motion.rm(.easeOut(duration: 0.18)), value: state)
        .animation(Motion.rm(.easeOut(duration: 0.15)), value: busy)
    }
}

/// Text field in a capsule outline. A pasted block of lines becomes one line of entries.
struct InkField: View {
    let placeholder: String
    @Binding var text: String
    var symbol: String?
    var height: CGFloat = 36
    var pasteAsList = false
    var onSubmit: () -> Void = {}

    @ViewBuilder private var field: some View {
        let base = TextField("", text: $text, prompt: Text(placeholder).foregroundColor(NB.t2))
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

    static func pasteList() {
        guard let pasted = NSPasteboard.general.string(forType: .string),
              let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        let multiline = pasted.rangeOfCharacter(from: .newlines) != nil
        let insert = multiline ? ListImport.tokens(pasted).joined(separator: ", ") : pasted
        editor.insertText(insert, replacementRange: editor.selectedRange())
    }

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(NB.t2)
            }
            field
        }
        .padding(.horizontal, 14)
        .frame(height: height)
        .overlay(Capsule().strokeBorder(NB.sep, lineWidth: 1.5))
    }
}

/// Small grey caption («14 с назад»).
struct Caption: View {
    let text: String
    var body: some View {
        Text(text).font(NB.secondary).foregroundStyle(NB.t2).monospacedDigit().lineLimit(1)
    }
}

/// «14 с назад» that ticks while visible.
struct SinceText: View {
    let date: Date?
    let placeholder: String?
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        if panelActive && placeholder == nil && date != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Caption(text: label(now: context.date))
            }
        } else {
            Caption(text: label(now: Date()))
        }
    }

    private func label(now: Date) -> String {
        if let placeholder { return placeholder }
        guard let date else { return "" }
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "\(s) с назад" }
        return "\(s / 60) мин назад"
    }
}

/// Uptime under the status word («2 ч 14 мин»).
struct UptimeText: View {
    let started: Date?
    var color: Color = NB.t2
    var size: CGFloat = 13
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
        Text(started.map { EngineClock.words(now.timeIntervalSince($0)) } ?? " ")
            .font(.system(size: size))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
    }
}

/// Keyboard hint on the right of a button («⌘O»).
struct KeyHint: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(NB.t2)
    }
}
