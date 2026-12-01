import AppKit
import QuartzCore
import SwiftUI
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// Nimbus design system: colors, the offset-N mark, motion and small controls.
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

struct ThemeColor {
    let light: UInt32
    let dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1
}

struct ThemePalette {
    var panel: ThemeColor
    var solid: ThemeColor
    var raised: ThemeColor
    var line: ThemeColor
    var line2: ThemeColor
    var edge: ThemeColor
    var hover: ThemeColor
    var sel: ThemeColor
    var kbd: ThemeColor
    var t1: ThemeColor
    var t2: ThemeColor
    var t3: ThemeColor
    var accent: ThemeColor
    var accentSoft: ThemeColor
    var warn: ThemeColor
    var err: ThemeColor
    var scrim: ThemeColor
    var radius: CGFloat
}

enum NimbusTheme: String, CaseIterable {
    case raycast, minimalGlow

    static let defaultsKey = "NimbusPanelTheme"

    static var current: NimbusTheme = resolved()

    static func resolved(in defaults: UserDefaults = .standard) -> NimbusTheme {
        defaults.string(forKey: defaultsKey).flatMap(NimbusTheme.init(rawValue:)) ?? .minimalGlow
    }

    static func select(_ theme: NimbusTheme) {
        current = theme
        UserDefaults.standard.set(theme.rawValue, forKey: defaultsKey)
    }

    var title: String {
        switch self {
        case .raycast: return "Raycast"
        case .minimalGlow: return "Minimal Glow"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .raycast:
            return ThemePalette(
                panel: ThemeColor(light: 0xFBFBFC, dark: 0x161618, lightAlpha: 0.95, darkAlpha: 0.86),
                solid: ThemeColor(light: 0xFBFBFC, dark: 0x161618),
                raised: ThemeColor(light: 0xF4F4F6, dark: 0x121214),
                line: ThemeColor(light: 0xE6E6EA, dark: 0x26262B),
                line2: ThemeColor(light: 0xE7E7EC, dark: 0x26262C),
                edge: ThemeColor(light: 0xD4D4DA, dark: 0x2C2C31),
                hover: ThemeColor(light: 0xEDEDF1, dark: 0x232328),
                sel: ThemeColor(light: 0xE4E4E9, dark: 0x2A2A30),
                kbd: ThemeColor(light: 0xF1F1F4, dark: 0x202024),
                t1: ThemeColor(light: 0x1B1B1F, dark: 0xEDEDF0),
                t2: ThemeColor(light: 0x5F5F6A, dark: 0x9A9AA5),
                t3: ThemeColor(light: 0x6A6A74, dark: 0x8A8A95),
                accent: ThemeColor(light: 0x007AFF, dark: 0x0A84FF),
                accentSoft: ThemeColor(light: 0xE6F0FF, dark: 0x17263D),
                warn: ThemeColor(light: 0xC9801A, dark: 0xE2A33E),
                err: ThemeColor(light: 0xFF3B30, dark: 0xFF453A),
                scrim: ThemeColor(light: 0xFAFAFB, dark: 0x08090A, lightAlpha: 0.55, darkAlpha: 0.55),
                radius: 12
            )
        case .minimalGlow:
            return ThemePalette(
                panel: ThemeColor(light: 0xFBFBFB, dark: 0x0E0E0F, lightAlpha: 0.97, darkAlpha: 0.94),
                solid: ThemeColor(light: 0xFBFBFB, dark: 0x0E0E0F),
                raised: ThemeColor(light: 0xF1F1F2, dark: 0x171718),
                line: ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.09),
                line2: ThemeColor(light: 0xE4E4E6, dark: 0x262628),
                edge: ThemeColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.10),
                hover: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0, lightAlpha: 0.07, darkAlpha: 0.07),
                sel: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0, lightAlpha: 0.12, darkAlpha: 0.12),
                kbd: ThemeColor(light: 0xEDEDEF, dark: 0x1F1F21),
                t1: ThemeColor(light: 0x101012, dark: 0xEDEDEE),
                t2: ThemeColor(light: 0x55555B, dark: 0xA3A3A8),
                t3: ThemeColor(light: 0x66666D, dark: 0x8C8C92),
                accent: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0),
                accentSoft: ThemeColor(light: 0x0C7F8C, dark: 0x2EE0F0, lightAlpha: 0.12, darkAlpha: 0.16),
                warn: ThemeColor(light: 0xC9801A, dark: 0xE2A33E),
                err: ThemeColor(light: 0xFF3B30, dark: 0xFF453A),
                scrim: ThemeColor(light: 0xFBFBFB, dark: 0x0E0E0F, lightAlpha: 0.55, darkAlpha: 0.55),
                radius: 14
            )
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

enum MarkState: Equatable {
    case off, checking, on, problem
}

/// Morph parameters of the mark on its 16-unit grid.
struct MarkParams: Equatable {
    var fill: CGFloat      // 0…16, width of the solid fill wiped in from the left
    var outline: CGFloat   // 0…1, outline opacity
    var gap: CGFloat       // 0…1, break across the diagonal
    var band: CGFloat?     // left edge of the 6-unit sweep band while checking

    static func target(_ state: MarkState) -> MarkParams {
        switch state {
        case .off: return MarkParams(fill: 0, outline: 1, gap: 0, band: nil)
        case .checking: return MarkParams(fill: 0, outline: 1, gap: 0, band: nil)
        case .on: return MarkParams(fill: 16, outline: 0, gap: 0, band: nil)
        case .problem: return MarkParams(fill: 16, outline: 0, gap: 1, band: nil)
        }
    }
}

enum MarkGeometry {
    /// M2 4H5L11 9.333V2H14V12H11L5 6.667V14H2Z (y down)
    static let points: [CGPoint] = [
        CGPoint(x: 2, y: 4), CGPoint(x: 5, y: 4), CGPoint(x: 11, y: 9.333), CGPoint(x: 11, y: 2),
        CGPoint(x: 14, y: 2), CGPoint(x: 14, y: 12), CGPoint(x: 11, y: 12), CGPoint(x: 5, y: 6.667),
        CGPoint(x: 5, y: 14), CGPoint(x: 2, y: 14),
    ]
    static let diagonalAngle: CGFloat = 41.63 * .pi / 180
    static let sweepPeriod: Double = 1.15

    static func path() -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: points)
        p.closeSubpath()
        return p
    }

    /// Band position for a sweep that started at `start`; eased left → right, repeating.
    static func band(at time: TimeInterval, start: TimeInterval) -> CGFloat {
        let u = ((time - start).truncatingRemainder(dividingBy: sweepPeriod)) / sweepPeriod
        return CGFloat(-6 + 22 * ease(u))
    }

    static let sweepFrames = 12

    /// Band position of one prerendered sweep frame, 0 ..< `sweepFrames`.
    static func band(frame: Int) -> CGFloat {
        CGFloat(-6 + 22 * ease(Double(frame) / Double(sweepFrames)))
    }

    private static func ease(_ u: Double) -> Double {
        u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
    }

    /// Draws the mark into a y-down context whose 16×16 grid maps to `rect`.
    static func draw(in ctx: CGContext, rect: CGRect, color: CGColor, params: MarkParams) {
        let s = rect.width / 16
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: s, y: s)
        let shape = path()
        if params.outline > 0.001 {
            ctx.saveGState()
            ctx.setAlpha(min(1, params.outline))
            ctx.setStrokeColor(color)
            ctx.setLineWidth(1.2)
            ctx.setLineJoin(.miter)
            ctx.addPath(shape)
            ctx.strokePath()
            ctx.restoreGState()
        }
        var regions: [CGRect] = []
        if params.fill > 0.001 { regions.append(CGRect(x: 0, y: 0, width: min(16, params.fill), height: 16)) }
        if let band = params.band { regions.append(CGRect(x: band, y: 0, width: 6, height: 16)) }
        if !regions.isEmpty {
            ctx.saveGState()
            if params.gap > 0.001 {
                // even-odd clip: everything except a rotated slot across the diagonal
                let clip = CGMutablePath()
                clip.addRect(CGRect(x: -2, y: -2, width: 20, height: 20))
                let w = 2.2 * params.gap
                let slot = CGRect(x: -w / 2, y: -1.75, width: w, height: 3.5)
                let t = CGAffineTransform(translationX: 8, y: 8).rotated(by: diagonalAngle)
                clip.addRect(slot, transform: t)
                ctx.addPath(clip)
                ctx.clip(using: .evenOdd)
            }
            ctx.clip(to: regions)
            ctx.setFillColor(color)
            ctx.addPath(shape)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    /// Template image for the menu bar (macOS tints it for light/dark/highlighted bars).
    static func templateImage(_ params: MarkParams, pointSize: CGFloat = 16) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize))
        for scale in [1, 2] as [CGFloat] {
            if let rep = bitmapRep(params, pointSize: pointSize, scale: scale) { image.addRepresentation(rep) }
        }
        image.isTemplate = true
        image.accessibilityDescription = "Nimbus"
        return image
    }

    private static func bitmapRep(_ params: MarkParams, pointSize: CGFloat, scale: CGFloat) -> NSBitmapImageRep? {
        let pixels = Int((pointSize * scale).rounded())
        guard let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(pixels))
        ctx.scaleBy(x: 1, y: -1)
        let rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        ArcGlyph.draw(in: ctx, rect: rect.insetBy(dx: rect.width * 0.03, dy: rect.height * 0.03), color: CGColor(gray: 0, alpha: 1), params: params)
        guard let cgImage = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: pointSize, height: pointSize)
        return rep
    }
}

enum ArcGlyph {
    static func params(_ state: MarkState) -> MarkParams {
        switch state {
        case .off: return MarkParams(fill: 0, outline: 1, gap: 0, band: nil)
        case .checking: return MarkParams(fill: 16, outline: 0, gap: 0, band: nil)
        case .on: return MarkParams(fill: 16, outline: 0, gap: 0, band: nil)
        case .problem: return MarkParams(fill: 16, outline: 0, gap: 1, band: nil)
        }
    }

    static func dot(forBand band: CGFloat) -> (x: CGFloat, alpha: CGFloat) {
        let e = min(1, max(0, Double(band + 6) / 22))
        let u = e < 0.5 ? cbrt(e / 4) : 1 - cbrt(2 * (1 - e)) / 2
        let p = min(1, u * 12 / 11)
        let edge = min(p, 1 - p)
        return (CGFloat(3.5 + 9 * p), CGFloat(0.3 + 0.7 * min(1, edge * 11)))
    }

    static func draw(in ctx: CGContext, rect: CGRect, color: CGColor, params: MarkParams) {
        let s = rect.width / 16
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: s, y: s)
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let t = min(1, max(0, params.fill / 16))
        let reach = 4 * t * 4 / 3
        ctx.setLineWidth(1.9)
        ctx.move(to: CGPoint(x: 1.5, y: 10.5))
        ctx.addLine(to: CGPoint(x: 4, y: 10.5))
        ctx.addCurve(to: CGPoint(x: 12, y: 10.5), control1: CGPoint(x: 4, y: 10.5 - reach), control2: CGPoint(x: 12, y: 10.5 - reach))
        ctx.addLine(to: CGPoint(x: 14.5, y: 10.5))
        ctx.strokePath()
        let drop = 3.5 * min(1, max(0, params.gap))
        if let band = params.band {
            let d = dot(forBand: band)
            ctx.setAlpha(d.alpha)
            ctx.fillEllipse(in: CGRect(x: d.x - 1.45, y: 10.5 + drop - 1.45, width: 2.9, height: 2.9))
        } else {
            let y = 6.2 + 4.3 * t + drop
            if params.outline > 0.001 {
                ctx.saveGState()
                ctx.setAlpha(min(1, params.outline))
                ctx.setLineWidth(1.3)
                ctx.strokeEllipse(in: CGRect(x: 8 - 1.75, y: y - 1.75, width: 3.5, height: 3.5))
                ctx.restoreGState()
            }
            if t > 0.001 {
                let r = 1.75 - 0.3 * t
                ctx.setAlpha(t)
                ctx.fillEllipse(in: CGRect(x: 8 - r, y: y - r, width: 2 * r, height: 2 * r))
            }
        }
        ctx.restoreGState()
    }
}

/// Animatable SwiftUI mark; `checking` sweeps continuously, other morphs spring.
struct MarkView: View {
    let state: MarkState
    var size: CGFloat = 16
    var color: Color = NB.t1

    @State private var sweepStart = Date().timeIntervalSinceReferenceDate
    @Environment(\.panelActive) private var panelActive

    var body: some View {
        let target = MarkParams.target(state)
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: state != .checking || Motion.reduce || !panelActive)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let band: CGFloat? = state == .checking ? (Motion.reduce ? 5 : MarkGeometry.band(at: now, start: sweepStart)) : nil
            MarkShapeView(fill: target.fill, outline: target.outline, gap: target.gap, band: band, color: color)
                .frame(width: size, height: size)
        }
        .animation(Motion.smooth, value: state)
        .onChange(of: state) { _, newValue in
            if newValue == .checking { sweepStart = Date().timeIntervalSinceReferenceDate }
        }
        .accessibilityLabel("Nimbus")
    }
}

private struct MarkShapeView: View, Animatable {
    var fill: CGFloat
    var outline: CGFloat
    var gap: CGFloat
    var band: CGFloat?
    let color: Color

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(fill, AnimatablePair(outline, gap)) }
        set {
            fill = newValue.first
            outline = newValue.second.first
            gap = newValue.second.second
        }
    }

    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width / 16, y: size.height / 16)
            let shape = Path(MarkGeometry.path())
            if outline > 0.001 {
                var stroke = ctx
                stroke.opacity = Double(min(1, outline))
                stroke.stroke(shape, with: .color(color), style: StrokeStyle(lineWidth: 1.2, lineJoin: .miter))
            }
            var regions = Path()
            if fill > 0.001 { regions.addRect(CGRect(x: 0, y: 0, width: min(16, fill), height: 16)) }
            if let band { regions.addRect(CGRect(x: band, y: 0, width: 6, height: 16)) }
            guard !regions.isEmpty else { return }
            var solid = ctx
            if gap > 0.001 {
                var clip = Path(CGRect(x: -2, y: -2, width: 20, height: 20))
                let w = 2.2 * min(1, gap)
                let slot = Path(CGRect(x: -w / 2, y: -1.75, width: w, height: 3.5))
                    .applying(CGAffineTransform(translationX: 8, y: 8).rotated(by: MarkGeometry.diagonalAngle))
                clip.addPath(slot)
                solid.clip(to: clip, style: FillStyle(eoFill: true))
            }
            solid.clip(to: regions)
            solid.fill(shape, with: .color(color))
        }
    }
}

enum MotionClock {
    static var now: () -> TimeInterval = continuousSeconds
    static var cap: TimeInterval = 20

    static func continuousSeconds() -> TimeInterval {
        #if canImport(Darwin)
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        let nanos = mach_continuous_time() * UInt64(info.numer) / UInt64(info.denom)
        return TimeInterval(nanos) / 1_000_000_000
        #else
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
        return TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000
        #endif
    }
}

/// Drives the menu-bar glyph from prerendered frames: an 8-frame morph between states and a
/// 12-frame sweep while checking. A timer only exists while a morph or the sweep is running.
final class StatusGlyphAnimator: NSObject {
    private enum Timing {
        static let sweepInterval: TimeInterval = 0.1
        static let sweepLeeway: TimeInterval = 0.001
        static let morphFrames = 8
        static let morphInterval: TimeInterval = 0.03
        static let morphLeeway: TimeInterval = 0.001
        static let morphResponse: CGFloat = 0.30
        static var closedPanelCeiling: TimeInterval { MotionClock.cap }
        static let checkingDebounce: TimeInterval = 0.25
    }

    private weak var button: NSStatusBarButton?
    private var timer: DispatchSourceTimer?
    private var current = ArcGlyph.params(.off)
    private var state: MarkState = .off
    private var morphFrames: [(params: MarkParams, image: NSImage)] = []
    private var morphIndex = 0
    private var sweepIndex = 0
    private var sweepOrigin: TimeInterval = 0
    private var shownSweep = -1
    private var sweepImages = [NSImage?](repeating: nil, count: MarkGeometry.sweepFrames)
    private var restImages: [MarkState: NSImage] = [:]
    private var panelActive = false
    private var screenAsleep = false
    private var systemAsleep = false
    private var sessionInactive = false
    private var wasAnimating = true
    private var ceilingWork: DispatchWorkItem?
    private var checkingStarted: TimeInterval?
    private var debounceWork: DispatchWorkItem?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var windowObservation: NSKeyValueObservation?
    private var occlusionToken: NSObjectProtocol?
    private weak var occlusionWindow: NSWindow?

    private var occluded: Bool {
        button?.window?.occlusionState.contains(.visible) == false
    }

    private var animates: Bool {
        !Motion.reduce && !screenAsleep && !systemAsleep && !sessionInactive && !ProcessInfo.processInfo.isLowPowerModeEnabled && !occluded
    }

    init(button: NSStatusBarButton) {
        self.button = button
        super.init()
        button.image = restImage(.off)
        button.imagePosition = .imageOnly
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.screenAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.screenAsleep = false }
        observe(workspace, NSWorkspace.willSleepNotification) { $0.systemAsleep = true }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.systemAsleep = false }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false }
        observe(workspace, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { _ in }
        observe(.default, .NSProcessInfoPowerStateDidChange) { _ in }
        watchButtonWindow()
    }

    deinit {
        timer?.cancel()
        ceilingWork?.cancel()
        debounceWork?.cancel()
        windowObservation?.invalidate()
        unbindOcclusion()
        for observer in observers { observer.center.removeObserver(observer.token) }
    }

    private func watchButtonWindow() {
        windowObservation?.invalidate()
        windowObservation = button?.observe(\.window, options: [.new, .initial]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.bindOcclusion() }
        }
    }

    private func bindOcclusion() {
        let window = button?.window
        if window === occlusionWindow { return }
        unbindOcclusion()
        occlusionWindow = window
        if let window {
            occlusionToken = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.syncAnimation()
            }
        }
        syncAnimation()
    }

    private func unbindOcclusion() {
        if let token = occlusionToken {
            NotificationCenter.default.removeObserver(token)
            occlusionToken = nil
        }
        occlusionWindow = nil
    }

    private func syncAnimation() {
        let now = animates
        guard now != wasAnimating else { return }
        wasAnimating = now
        begin()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping (StatusGlyphAnimator) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            change(self)
            let now = self.animates
            guard now != self.wasAnimating else { return }
            self.wasAnimating = now
            self.begin()
        }
        observers.append((center, token))
    }

    /// The 20 s cap is counted from the start of `checking`. Opening the panel runs the sweep;
    /// closing it after the cap freezes the glyph immediately.
    func setPanelActive(_ active: Bool) {
        bindOcclusion()
        guard active != panelActive else { return }
        panelActive = active
        guard state == .checking else { return }
        if active {
            cancelCeiling()
            if shouldSweep, timer == nil { startSweep() }
        } else {
            armCeiling()
        }
    }

    /// With `debounceChecking`, a switch into `checking` only shows if it is still current after 250 ms.
    /// Repeating the current state does not restart the sweep or the 20 s cap; call `userRestartedChecking()` for that.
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
                DispatchQueue.main.asyncAfter(deadline: .now() + Timing.checkingDebounce, execute: work)
            }
            return
        }
        cancelDebounce()
        apply(next)
    }

    private func cancelDebounce() {
        debounceWork?.cancel()
        debounceWork = nil
    }

    /// Starts a new 20 s cap and, if already checking, restarts the sweep. For explicit user actions only.
    func userRestartedChecking() {
        cancelDebounce()
        markCheckingStart()
        if state == .checking {
            begin()
        }
    }

    private func apply(_ next: MarkState) {
        let previous = state
        state = next
        if next == .checking {
            markCheckingStart()
        } else {
            checkingStarted = nil
            cancelCeiling()
        }
        if previous == .checking, let band = current.band {
            // continue the wipe from where the sweep band currently is
            current.fill = max(current.fill, min(16, band + 6))
        }
        current.band = nil
        begin()
    }

    private func begin() {
        bindOcclusion()
        cancelTimer()
        if !animates {
            current = staticParams(state)
            button?.image = restImage(state)
            return
        }
        let target = ArcGlyph.params(state)
        if isSettled(current, at: target) {
            current = target
            if shouldSweep {
                startSweep()
            } else if state == .checking {
                current = staticParams(.checking)
                button?.image = restImage(.checking)
            } else {
                button?.image = restImage(state)
            }
        } else {
            startMorph(to: target)
        }
    }

    private func isSettled(_ a: MarkParams, at b: MarkParams) -> Bool {
        abs(a.fill - b.fill) < 0.02 && abs(a.outline - b.outline) < 0.005 && abs(a.gap - b.gap) < 0.005
    }

    private func staticParams(_ state: MarkState) -> MarkParams {
        var params = ArcGlyph.params(state)
        if state == .checking { params.band = 5 }
        return params
    }

    private func restImage(_ state: MarkState) -> NSImage {
        if let image = restImages[state] { return image }
        let image = MarkGeometry.templateImage(staticParams(state))
        restImages[state] = image
        return image
    }

    private func sweepImage(_ index: Int) -> NSImage {
        if let image = sweepImages[index] { return image }
        var params = ArcGlyph.params(.checking)
        params.band = MarkGeometry.band(frame: index)
        let image = MarkGeometry.templateImage(params)
        sweepImages[index] = image
        return image
    }

    private func startMorph(to target: MarkParams) {
        let from = current
        let omega = 2 * CGFloat.pi / Timing.morphResponse
        let last = Timing.morphFrames
        var frames: [(params: MarkParams, image: NSImage)] = []
        for k in 1...last {
            // evaluate the spring further along its curve so frame 7 is already ≈ 99.8 % of the way
            let t = CGFloat(k) / CGFloat(last) * Timing.morphResponse * 1.5
            let s = k == last ? 1 : 1 - (1 + omega * t) * exp(-omega * t)
            var params = MarkParams(
                fill: from.fill + (target.fill - from.fill) * s,
                outline: from.outline + (target.outline - from.outline) * s,
                gap: from.gap + (target.gap - from.gap) * s,
                band: nil
            )
            if k == last, state == .checking {
                if isCapped, !panelActive {
                    params.band = 5
                    frames.append((params, restImage(.checking)))
                } else {
                    params.band = MarkGeometry.band(frame: 0)
                    frames.append((params, sweepImage(0)))
                }
            } else if k == last {
                frames.append((params, restImage(state)))
            } else {
                frames.append((params, MarkGeometry.templateImage(params)))
            }
        }
        morphFrames = frames
        morphIndex = 0
        schedule(after: Timing.morphInterval, every: Timing.morphInterval, leeway: Timing.morphLeeway) { [weak self] in
            self?.morphTick()
        }
    }

    private func morphTick() {
        guard morphIndex < morphFrames.count else { return }
        let frame = morphFrames[morphIndex]
        morphIndex += 1
        current = frame.params
        button?.image = frame.image
        guard morphIndex == morphFrames.count else { return }
        morphFrames = []
        cancelTimer()
        if shouldSweep {
            startSweep(from: 1, after: Timing.sweepInterval)
        }
    }

    private var isCapped: Bool {
        guard state == .checking, let start = checkingStarted else { return false }
        return now() - start >= Timing.closedPanelCeiling
    }

    private var shouldSweep: Bool {
        state == .checking && animates && (panelActive || !isCapped)
    }

    private func now() -> TimeInterval {
        MotionClock.now()
    }

    private func markCheckingStart() {
        checkingStarted = now()
        cancelCeiling()
    }

    private func startSweep(from index: Int = 0, after delay: TimeInterval = 0) {
        guard shouldSweep else { return }
        sweepIndex = index
        shownSweep = -1
        // origin is on the monotonic clock, so a late tick shows the frame that is due
        // instead of stalling and then stepping one bitmap at a time
        sweepOrigin = now() + delay - Double(index) * Timing.sweepInterval
        schedule(after: delay, every: Timing.sweepInterval, leeway: Timing.sweepLeeway) { [weak self] in
            self?.sweepTick()
        }
        armCeiling()
    }

    private func armCeiling() {
        cancelCeiling()
        guard !panelActive, state == .checking else { return }
        let remaining = Timing.closedPanelCeiling - (now() - (checkingStarted ?? now()))
        if remaining <= 0 {
            holdSweep()
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.holdSweep() }
        ceilingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: work)
    }

    private func cancelCeiling() {
        ceilingWork?.cancel()
        ceilingWork = nil
    }

    private func holdSweep() {
        guard state == .checking, !panelActive else { return }
        cancelTimer()
        current = staticParams(.checking)
        button?.image = restImage(.checking)
    }

    private func sweepTick() {
        let elapsed = max(0, now() - sweepOrigin)
        let index = Int(elapsed / Timing.sweepInterval) % MarkGeometry.sweepFrames
        sweepIndex = index
        guard index != shownSweep else { return }
        shownSweep = index
        current.band = MarkGeometry.band(frame: index)
        button?.image = sweepImage(index)
    }

    private func schedule(after delay: TimeInterval, every interval: TimeInterval, leeway: TimeInterval, _ handler: @escaping () -> Void) {
        cancelTimer()
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + delay, repeating: interval, leeway: .milliseconds(Int(leeway * 1000)))
        source.setEventHandler(handler: handler)
        timer = source
        source.resume()
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
        cancelCeiling()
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
