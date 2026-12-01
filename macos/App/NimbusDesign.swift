import AppKit
import SwiftUI

// Nimbus design system: colors, motion and small controls.
// Dark first, 1 px hairlines, 8 pt grid, one accent. Icon sources are in docs/brand.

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
    private static func c(_ key: KeyPath<ThemePalette, ThemeColor>) -> Color {
        let t = NimbusTheme.current.palette[keyPath: key]
        return Color(nsColor: .nimbus(
            light: NSColor(hex: t.light, alpha: t.lightAlpha),
            dark: NSColor(hex: t.dark, alpha: t.darkAlpha)
        ))
    }

    static var panel: Color { c(\.panel) }
    static var solid: Color { c(\.solid) }
    static var raised: Color { c(\.raised) }
    static var line: Color { c(\.line) }
    static var line2: Color { c(\.line2) }
    static var edge: Color { c(\.edge) }
    static var hover: Color { c(\.hover) }
    static var sel: Color { c(\.sel) }
    static var kbd: Color { c(\.kbd) }
    static var t1: Color { c(\.t1) }
    static var t2: Color { c(\.t2) }
    static var t3: Color { c(\.t3) }
    static var accent: Color { c(\.accent) }
    static var accentSoft: Color { c(\.accentSoft) }
    static var warn: Color { c(\.warn) }
    static var err: Color { c(\.err) }
    static var scrim: Color { c(\.scrim) }
    static let shadow = Color.black.opacity(0.35)

    static let width: CGFloat = 360
    static let panelHeight: CGFloat = 440
    static var radius: CGFloat { NimbusTheme.current.palette.radius }
    static let rowHeight: CGFloat = 32
    static let headerHeight: CGFloat = 44
    static let footerHeight: CGFloat = 40

    static let body = Font.system(size: 13)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let label = Font.system(size: 12, weight: .medium)
    static let small = Font.system(size: 12)
    static let hero = Font.system(size: 18, weight: .semibold)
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
    var font: Font = NB.mono(12.5)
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
    private static let images: [MarkState: NSImage] = {
        var loaded: [MarkState: NSImage] = [:]
        for state in MarkState.allCases {
            loaded[state] = load(state)
        }
        return loaded
    }()

    static func image(for state: MarkState) -> NSImage {
        images[state]!
    }

    private static func load(_ state: MarkState) -> NSImage {
        let name = StatusMark.assetName(for: state)
        let image: NSImage
        if let url = locate(name), let loaded = NSImage(contentsOf: url) {
            image = loaded
        } else {
            image = NSImage(size: NSSize(width: 18, height: 18))
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "Nimbus"
        return image
    }

    private static func locate(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "pdf") {
            return url
        }
        let fm = FileManager.default
        var roots = [URL(fileURLWithPath: fm.currentDirectoryPath)]
        roots.append(URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent())
        if let resources = Bundle.main.resourceURL {
            roots.append(resources)
        }
        for root in roots {
            var dir = root
            for _ in 0..<6 {
                let url = dir.appendingPathComponent("macos/Resources/\(name).pdf")
                if fm.fileExists(atPath: url.path) { return url }
                dir.deleteLastPathComponent()
            }
        }
        return nil
    }
}

final class StatusMarkController {
    private weak var button: NSStatusBarButton?
    private var state: MarkState?

    init(button: NSStatusBarButton) {
        self.button = button
        button.imagePosition = .imageOnly
        set(.off)
    }

    func set(_ next: MarkState) {
        guard next != state else { return }
        state = next
        button?.image = StatusMarkImage.image(for: next)
    }
}

struct MarkView: View {
    let state: MarkState
    var size: CGFloat = 16
    var color: Color = NB.t1

    var body: some View {
        Image(nsImage: StatusMarkImage.image(for: state))
            .resizable()
            .interpolation(.high)
            .renderingMode(.template)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .accessibilityLabel("Nimbus")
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
        Rectangle().fill(NB.line).frame(height: 1)
    }
}

struct StatusDot: View {
    let color: Color
    var pulsing = false
    @Environment(\.panelActive) private var panelActive

    private var pulse: Bool { pulsing && panelActive && !Motion.reduce }

    var body: some View {
        if pulse {
            PulsingDot(color: color)
        } else {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .animation(Motion.snappy, value: color)
        }
    }
}

private struct PulsingDot: View {
    let color: Color
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .opacity(dim ? 0.35 : 1)
            .animation(Motion.snappy, value: color)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// Track + knob switch with a critically damped glide; the knob stretches while pressed.
struct NimbusSwitch: View {
    let isOn: Bool
    var large = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        let w: CGFloat = large ? 38 : 30
        let h: CGFloat = large ? 22 : 18
        let knob: CGFloat = h - 4
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? NB.accent : NB.line2)
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                    .frame(width: knob, height: knob)
                    .padding(2)
            }
            .frame(width: w, height: h)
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
                Text(trailing).font(NB.mono(11)).foregroundStyle(NB.t3).lineLimit(1)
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

/// 40-bar latency history; bars grow in left → right, the newest bar is accented.
struct LatencyBars: View {
    let samples: [Double]
    let alert: Bool
    @State private var grown = false

    var body: some View {
        let count = 40
        let values = Array(samples.suffix(count))
        let padded = Array(repeating: Double.nan, count: max(0, count - values.count)) + values
        let finite = values.filter { $0.isFinite }
        let lo = max(0, (finite.min() ?? 0) - 20)
        let hi = max(lo + 40, finite.max() ?? 100)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                let v = padded[i]
                let last = i == count - 1
                let h: CGFloat = v.isFinite ? 3 + CGFloat((min(v, hi) - lo) / (hi - lo)) * 23 : 2
                BarShape(height: grown ? h : 2)
                    .fill(last && v.isFinite ? (alert ? NB.warn : NB.accent) : NB.line2)
                    .frame(width: 4, height: 26)
                    .animation(Motion.smooth.delay(Motion.reduce ? 0 : Double(i) * 0.014), value: grown)
                    .animation(Motion.smooth, value: h)
                if i < count - 1 { Spacer(minLength: 0) }
            }
        }
        .frame(height: 26, alignment: .bottom)
        .onAppear { grown = true }
    }
}

/// A bottom-aligned bar whose height animates as path data, so growing bars don't re-run layout every frame.
private struct BarShape: Shape {
    var height: CGFloat

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let h = min(max(height, 0), rect.height)
        return Path(roundedRect: CGRect(x: rect.minX, y: rect.maxY - h, width: rect.width, height: h), cornerRadius: min(1, h / 2), style: .continuous)
    }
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
