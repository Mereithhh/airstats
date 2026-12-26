import SwiftUI
import AppKit
import AirStatKit

/// AirStat's visual language.
///
/// The governing idea: this app sits inside macOS, not beside it. Every value here
/// is either lifted from an Apple semantic token or measured against a system
/// surface (the menu bar, a Control Center tile, an Activity Monitor row). Nothing
/// is invented for its own sake, because anything invented is what makes a Mac app
/// read as "not quite native".
public enum Design {

    // MARK: - Spacing

    /// A 4pt base grid. Every margin, gap and inset in the app is a multiple of it,
    /// so vertical rhythm holds even as modules are reordered.
    public enum Space {
        public static let hairline: CGFloat = 1
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 6
        public static let m: CGFloat = 8
        public static let l: CGFloat = 12
        public static let xl: CGFloat = 16

        /// Horizontal inset for panel content. Matches the leading inset macOS uses
        /// for menu item text, so labels line up with the system menus above them.
        public static let panelInset: CGFloat = 14
        /// Gap between a label and its value in a readout row.
        public static let rowGap: CGFloat = 12
    }

    // MARK: - Typography

    /// Type scale built from `NSFont` system faces so it tracks the user's Dynamic
    /// Type and accessibility text settings rather than freezing point sizes.
    public enum Text {
        /// Module headings: "处理器", "内存".
        public static let sectionHeader = Font.system(size: 12, weight: .semibold)
        /// Row labels: "负载", "压力".
        public static let label = Font.system(size: 11, weight: .regular)
        /// Row values. Monospaced digits so a column of numbers does not shimmer as
        /// digits change width — the single most visible cheapness tell in a stats app.
        public static let value = Font.system(size: 11, weight: .medium).monospacedDigit()
        /// Restrained, crisp module summary value (iStat Menus / Stats proportion).
        public static let headline = Font.system(size: 13.5, weight: .semibold).monospacedDigit()
        /// The desktop widget's headline. The panel's 20pt does not fit a 220pt window that
        /// stacks nine of these, but a module whose reading is set at the same size as
        /// its own detail rows has no headline at all: at 11pt a fan speed shouted as
        /// loudly as the temperature above it. This is the smallest step that still
        /// reads as the thing you look at first.
        public static let desktopWidgetValue = Font.system(size: 14, weight: .medium).monospacedDigit()
        /// The value on a desktop widget supporting row. Its label is `caption`: the panel
        /// sets its detail at the same size as its labels because a 20pt headline is
        /// already three steps above them, and at 14 there is not that much room, so
        /// the rows below drop a size as well as a weight. What the user reads at a
        /// glance is the header, and these are the lines they read only if the header
        /// made them want to.
        public static let desktopWidgetDetailValue = Font.system(size: 10, weight: .medium).monospacedDigit()
        /// Secondary detail under a headline.
        public static let captionSize: CGFloat = 10
        public static let caption = Font.system(size: captionSize, weight: .regular)
        /// Smallest legible tier — axis ticks, units, footnotes.
        public static let micro = Font.system(size: 9, weight: .regular)
        /// Process names and other user-supplied strings.
        public static let body = Font.system(size: 11, weight: .regular)
    }

    // MARK: - Colour

    /// Semantic colours. Everything resolves through AppKit's dynamic colours so
    /// light, dark, increased-contrast and vibrancy all follow the system for free.
    public enum Palette {
        public static let primaryText = Color(nsColor: .labelColor)
        public static let secondaryText = Color(nsColor: .secondaryLabelColor)
        public static let tertiaryText = Color(nsColor: .tertiaryLabelColor)
        public static let quaternaryText = Color(nsColor: .quaternaryLabelColor)
        public static let separator = Color(nsColor: .separatorColor)

        /// Selection and the desktop widget's grab handle. The user's system accent, always:
        /// this is the colour every other Mac app on their screen is selecting with,
        /// and it is not AirStat's to reassign.
        public static var accent: Color { Color(nsColor: .controlAccentColor) }

        /// Per-metric identity colours, used sparingly: in charts, and in the panel
        /// only as a small glyph tint.
        ///
        /// The shipped values are Apple's system palette rather than custom hexes, so
        /// they shift correctly in dark mode and increased contrast. A user override
        /// is a fixed sRGB triple and cannot do that — which is the trade the user
        /// makes by picking one, and the reason nothing is stored until they do.
        public static func metric(_ id: CollectorID) -> Color {
            if let custom = SettingsStore.currentTheme.color(for: id) {
                return Color(themeColor: custom)
            }
            return defaultMetric(id)
        }

        /// Pro Instrument semantic palette — calibrated for dark & light translucent glass
        /// with matched perceptual luminance and restrained saturation.
        public static func defaultMetric(_ id: CollectorID) -> Color {
            Color(nsColor: defaultMetricNSColor(id))
        }

        /// B1 Aurora Translucent Glass palette — soft luminous pastel-jewel tones calibrated
        /// separately for dark smoked frosted glass and light morning-frost glass.
        public static func defaultMetricNSColor(_ id: CollectorID) -> NSColor {
            switch id {
            case .cpu:
                return dynamicColor(dark: (0.494, 0.729, 1.000), light: (0.188, 0.478, 0.925)) // #7EBAFF / #307AEC
            case .memory:
                return dynamicColor(dark: (0.400, 0.878, 0.722), light: (0.071, 0.659, 0.486)) // #66E0B8 / #12A87C
            case .gpu:
                return dynamicColor(dark: (0.737, 0.612, 1.000), light: (0.541, 0.361, 0.933)) // #BC9CFF / #8A5CEE
            case .network:
                return dynamicColor(dark: (0.455, 0.855, 0.957), light: (0.094, 0.635, 0.839)) // #74DAF4 / #18A2D6
            case .disk:
                return dynamicColor(dark: (0.573, 0.659, 1.000), light: (0.329, 0.424, 0.925)) // #92A8FF / #546CEC
            case .power:
                return dynamicColor(dark: (0.957, 0.808, 0.525), light: (0.847, 0.557, 0.133)) // #F4CE86 / #D88E22
            case .thermal:
                return dynamicColor(dark: (0.949, 0.729, 0.580), light: (0.871, 0.502, 0.298)) // #F2BA94 / #DE804C
            case .processes, .system:
                return .secondaryLabelColor
            }
        }

        /// Soft glacier-cyan sibling tone for Efficiency cores.
        public static let efficiencyCore = Color(nsColor: dynamicColor(
            dark: (0.455, 0.855, 0.957),   // #74DAF4
            light: (0.094, 0.635, 0.839)   // #18A2D6
        ))

        /// Soft champagne-gold & velvet-rose tones (harmonious under frosted glass, no harsh neon clash).
        public static let warning = Color(nsColor: warningNSColor)
        public static let critical = Color(nsColor: criticalNSColor)
        public static let diskWrite = Color(nsColor: dynamicColor(
            dark: (0.949, 0.729, 0.580),   // #F2BA94
            light: (0.871, 0.502, 0.298)   // #DE804C
        ))

        public static let warningNSColor = dynamicColor(
            dark: (0.949, 0.784, 0.533),   // #F2C888
            light: (0.839, 0.573, 0.204)   // #D69234
        )

        public static let criticalNSColor = dynamicColor(
            dark: (0.973, 0.518, 0.596),   // #F88498
            light: (0.878, 0.267, 0.384)   // #E04462
        )

        /// Borderless soft recessed glass well inside frosted Bento cards.
        public static let wellFill = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark
                ? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.21)
                : NSColor(srgbRed: 0.059, green: 0.110, blue: 0.220, alpha: 0.044)
        })

        public static let wellHoverFill = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark
                ? NSColor(white: 1, alpha: 0.068)
                : NSColor(srgbRed: 0.059, green: 0.110, blue: 0.220, alpha: 0.075)
        })

        private static func dynamicColor(dark: (CGFloat, CGFloat, CGFloat),
                                         light: (CGFloat, CGFloat, CGFloat)) -> NSColor {
            NSColor(name: nil) { appearance in
                let c = appearance.isDark ? dark : light
                return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
            }
        }

        public static let track = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark
                ? NSColor(white: 1, alpha: 0.13)
                : NSColor(white: 0, alpha: 0.095)
        })

        /// Translucent frosted card fill inside the glass panel & desktop dashboard.
        public static let cardFill = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark
                ? NSColor(white: 1, alpha: 0.068)
                : NSColor(white: 1, alpha: 0.64)
        })

        /// Crisp frosted rim around each Bento card.
        public static let cardBorder = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark
                ? NSColor(white: 1, alpha: 0.12)
                : NSColor(white: 0, alpha: 0.085)
        })

        /// Subtle accent colour shift only at truly heavy load for bars and core cells.
        public static func loadTint(for fraction: Double, base: Color) -> Color {
            if fraction >= 0.90 { return critical }
            if fraction >= 0.78 { return warning }
            return base
        }
    }

    // MARK: - Shape

    public enum Radius {
        /// Panel and desktop widget corners. 14 matches modern macOS popovers.
        public static let panel: CGFloat = 14
        public static let card: CGFloat = 10
        public static let control: CGFloat = 6
        public static let bar: CGFloat = 2.5
    }

    // MARK: - Motion

    /// Animation is used only where it carries meaning: a value changing, a module
    /// expanding. Never decoratively, and never long enough to make the app feel slow.
    public enum Motion {
        /// Numeric readouts smoothly rolling to a new value.
        public static let value = Animation.spring(response: 0.28, dampingFraction: 0.86)
        /// A module or inspector smoothly revealing or collapsing.
        public static let disclosureDuration: TimeInterval = 0.24
        public static let disclosure = Animation.spring(response: 0.30, dampingFraction: 0.84)
        /// A history plot arriving once the rows above it have finished unfolding.
        public static let chartReveal = Animation.easeOut(duration: 0.16)
        /// Panel present/dismiss.
        public static let present = Animation.easeOut(duration: 0.16)
        /// Fluid spring hover illumination & elevation.
        public static let hover = Animation.spring(response: 0.24, dampingFraction: 0.80)
        /// Tight spring for bar scrubbing, memory segment hover, and core focus.
        public static let scrub = Animation.spring(response: 0.20, dampingFraction: 0.82)
        /// Smooth telemetry bar/core height updates.
        public static let metric = Animation.spring(response: 0.34, dampingFraction: 0.86)

        /// Honours "Reduce Motion". Call this instead of using the constants directly
        /// anywhere a position or size changes.
        public static func respectingAccessibility(_ animation: Animation) -> Animation? {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : animation
        }
    }

    // MARK: - Chart geometry

    public enum Chart {
        public static let sparklineHeight: CGFloat = 28
        public static let detailHeight: CGFloat = 64
        public static let lineWidth: CGFloat = 1.85
        public static let fillOpacity: Double = 0.24
        public static let gridOpacity: Double = 0.10
        /// Points below which a series is drawn as a flat baseline rather than a line,
        /// so a chart with two samples does not imply a trend it cannot support.
        public static let minimumPoints = 3
    }

    // MARK: - Menu bar

    /// Constants for the status item. Separated because the menu bar has its own
    /// rules: it is a fixed-height monochrome surface owned by the system.
    public enum MenuBar {
        public static let valueFontSize: CGFloat = 12
        public static let captionFontSize: CGFloat = 9
        /// Type for an item that stacks its caption above its number.
        ///
        /// Smaller than the single-line sizes because two rows have to share the bar's
        /// ~22pt. At the full sizes the two cap-height boxes plus a gap come to 16pt
        /// before any breathing room, which leaves the pair crowding the menu bar's
        /// edges; at these, 12.6pt, which sits comfortably.
        public static let stackedValueFontSize: CGFloat = 10
        public static let stackedCaptionFontSize: CGFloat = 7.5
        /// The letters stacked beside a bar, one to a row. One size below the stacked
        /// caption because three rows of it plus the air between them have to fit a
        /// 22-point item: at 8 the rows touched, and the only room to make was in the
        /// letters.
        public static let sideLabelFontSize: CGFloat = 7
        /// Vertical gap between the two rows, between their cap-height boxes rather
        /// than their line boxes.
        public static let stackedRowGap: CGFloat = 2.5
        public static let graphWidth: CGFloat = 34
        public static let graphHeight: CGFloat = 14
        public static let horizontalInset: CGFloat = 5
    }
}

// MARK: - Environment

/// The formatter, threaded through the view tree so no view constructs its own and
/// unit preferences can never diverge between two readouts on the same screen.
private struct FormatterKey: EnvironmentKey {
    static let defaultValue = MetricFormatter()
}

extension EnvironmentValues {
    public var metricFormatter: MetricFormatter {
        get { self[FormatterKey.self] }
        set { self[FormatterKey.self] = newValue }
    }
}

// MARK: - Shared primitives

/// A label/value line — the atom the whole panel is built from.
///
/// Values are trailing-aligned with monospaced digits so every row in a module forms
/// a clean right edge, which is what lets the eye scan a column of numbers.
///
/// A row used to turn yellow, orange and red as its value climbed. It does not any
/// more: a number that changes colour as you watch it is the app editorialising about
/// data the user is perfectly able to read, and nine modules each deciding on their
/// own when to shout left the panel with no quiet state at all. Colour in AirStat now
/// means one thing — which metric this is — and the user chooses it.
public struct ReadoutRow: View {
    private let label: String
    private let value: String
    private let isDimmed: Bool

    public init(_ label: String, _ value: String, isDimmed: Bool = false) {
        self.label = label
        self.value = value
        self.isDimmed = isDimmed
    }

    public var body: some View {
        HStack(spacing: Design.Space.rowGap) {
            SwiftUI.Text(label)
                .font(Design.Text.label)
                .foregroundStyle(Design.Palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Design.Space.m)
            SwiftUI.Text(value)
                .font(Design.Text.value)
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .opacity(isDimmed ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// Horizontal translucent glass capacity bar. Zero per-tick animation churn.
public struct CapacityBar: View {
    private let fraction: Double
    private let tint: Color
    private let height: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(fraction: Double, tint: Color, height: CGFloat = 6) {
        self.fraction = min(max(fraction, 0), 1)
        self.tint = tint
        self.height = height
    }

    public var body: some View {
        let dark = colorScheme == .dark
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Design.Palette.wellFill)
                if fraction > 0 {
                    let w = max(height, geometry.size.width * fraction)
                    Capsule(style: .continuous)
                        .fill(LinearGradient(
                            colors: [tint.opacity(dark ? 0.20 : 0.18), tint.opacity(dark ? 0.46 : 0.38)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(tint.opacity(dark ? 0.62 : 0.52), lineWidth: 0.65)
                        )
                        .frame(width: w)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A value that is genuinely unavailable, rendered as an explanation rather than a
/// number. Central so every module fails the same way.
public struct UnavailableNote: View {
    private let failure: MetricFailure

    public init(_ failure: MetricFailure) { self.failure = failure }

    public var body: some View {
        HStack(spacing: Design.Space.s) {
            Image(systemName: symbol)
                .font(.system(size: 10))
                .foregroundStyle(Design.Palette.tertiaryText)
            SwiftUI.Text(failure.message)
                .font(Design.Text.caption)
                .foregroundStyle(Design.Palette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Unavailable. \(failure.message)")
    }

    private var symbol: String {
        switch failure {
        case .unsupported: return "minus.circle"
        case .denied: return "lock"
        case .failed: return "exclamationmark.triangle"
        case .pending: return "clock"
        }
    }
}

/// Renders a metric's content when it is available and an explanation when it is not.
/// Every module routes through this so no code path can accidentally show a zero for
/// a value the app does not actually have.
public struct MetricContent<Value: Sendable & Equatable, Content: View>: View {
    private let state: MetricState<Value>
    private let content: (Value) -> Content

    public init(_ state: MetricState<Value>, @ViewBuilder content: @escaping (Value) -> Content) {
        self.state = state
        self.content = content
    }

    public var body: some View {
        switch state {
        case .value(let value):
            content(value)
        case .failure(let failure):
            UnavailableNote(failure)
        }
    }
}

// MARK: - Surfaces

extension View {
    /// Background for a surface that floats above content the app does not own.
    ///
    /// Liquid Glass on macOS 26 and later. Before that, and in the offscreen renderer
    /// where Liquid Glass draws nothing, a blurred material plus `GlassSheen`: see that
    /// type for why the sheen is what separates "translucent" from "glass".
    ///
    /// Reduce Transparency needs no handling at the call site: the system substitutes
    /// an opaque fill for either surface, and the sheen is faint enough over it to read
    /// as a bevel rather than as a smear.
    func floatingSurface<S: InsettableShape>(in shape: S) -> some View {
        modifier(FloatingSurface(shape: shape))
    }
}

private struct FloatingSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.rendersOffscreen) private var rendersOffscreen

    func body(content: Content) -> some View {
        // The deployment guard handles older macOS releases. The compiler guard is
        // also needed because earlier SDKs do not declare the Glass API at all.
#if compiler(>=6.2)
        if #available(macOS 26.0, *), !rendersOffscreen {
            content.glassEffect(.regular, in: shape)
        } else {
            legacySurface(content)
        }
#else
        legacySurface(content)
#endif
    }

    private func legacySurface(_ content: Content) -> some View {
        content
            .background(.regularMaterial, in: shape)
            .overlay { GlassSheen(shape: shape) }
    }
}

private struct RendersOffscreenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by the offscreen renderer, whose snapshots capture no Liquid Glass.
    var rendersOffscreen: Bool {
        get { self[RendersOffscreenKey.self] }
        set { self[RendersOffscreenKey.self] = newValue }
    }
}

/// The specular pass that makes a blurred material read as glass.
///
/// Blur alone gives frosted plastic. What the eye actually reads as a pane of glass is
/// its *edges*: light gathering along the top rim and falling away down the face. So
/// this is two things and no more — a vertical highlight strongest at the top edge,
/// and a hairline rim around the whole shape.
///
/// Deliberately faint. The surface under it is the content; a sheen you can point to
/// is a sheen that is too strong, and at these values it survives being drawn over a
/// white document and a black one.
public struct GlassSheen<S: InsettableShape>: View {
    private let shape: S

    public init(shape: S) { self.shape = shape }

    public var body: some View {
        shape
            .fill(LinearGradient(stops: [
                .init(color: .white.opacity(0.20), location: 0),
                .init(color: .white.opacity(0.04), location: 0.35),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35),
                                                           .white.opacity(0.08)],
                                                  startPoint: .top, endPoint: .bottom),
                                   lineWidth: Design.Space.hairline)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - AppKit glass

/// The sheet of glass a window's whole content sits on: the panel and the settings
/// window.
///
/// `NSGlassEffectView` on macOS 26 and later, which owns the rounding and the rim
/// light itself. Earlier releases get `GlassBackdropView`, the material and sheen that
/// stood in for it. `content` is pinned edge to edge either way.
@MainActor
public func glassWindowBackdrop(around content: NSView, cornerRadius: CGFloat) -> NSView {
    content.translatesAutoresizingMaskIntoConstraints = false
    // Keep the SDK-specific type out of builds made before the Glass API was declared.
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = cornerRadius
        glass.contentView = content
        return WindowGlassView(glass: glass, cornerRadius: cornerRadius)
    }
#endif
    // `.hudWindow` rather than `.menu`: neither surface is a menu, and the menu
    // material is nearly opaque. `.active` rather than following the window,
    // because both are routinely looked at while another app is frontmost and a
    // backdrop that goes flat the moment it opens defeats the point of having one.
    let effect = GlassBackdropView(material: .hudWindow, cornerRadius: cornerRadius,
                                   state: .active)
    effect.addSubview(content)
    NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
        content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
        content.topAnchor.constraint(equalTo: effect.topAnchor),
        content.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
    ])
    return effect
}

/// Clips the glass to its own rounded shape and reports its content's fitting size.
///
/// `NSGlassEffectView` rounds what it draws but leaves near-transparent pixels in its
/// square corners. The window shadow is traced from them, so in Dark Mode the panel
/// carried a black, square-cornered rim around its rounded glass.
///
/// It also reports a fixed 10 by 10 fitting size whatever its content needs. The panel
/// takes its window's size from that figure, so it opened as a 10 point square.
#if compiler(>=6.2)
@available(macOS 26.0, *)
private final class WindowGlassView: NSView {
    private let glass: NSGlassEffectView

    init(glass: NSGlassEffectView, cornerRadius: CGFloat) {
        self.glass = glass
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        glass.frame = bounds
        glass.autoresizingMask = [.width, .height]
        addSubview(glass)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override var fittingSize: NSSize { glass.contentView?.fittingSize ?? super.fittingSize }
}
#endif

/// An `NSVisualEffectView` carrying the same sheen, for the surfaces whose background
/// is a window's content view rather than a SwiftUI modifier, on releases before
/// Liquid Glass. See `glassWindowBackdrop`.
///
/// The sheen is a subview rather than a sublayer of the effect view's own layer:
/// `NSVisualEffectView` owns that layer tree and rebuilds it when the material or the
/// window's active state changes, which would bury the sheen under the backdrop it is
/// supposed to sit on. A subview added before the content is above the material and
/// below everything drawn into the view, whatever AppKit does underneath.
public final class GlassBackdropView: NSVisualEffectView {

    private let sheen = CAGradientLayer()
    private let sheenView = NSView()

    public init(material: Material, cornerRadius: CGFloat = 0,
                state: NSVisualEffectView.State = .followsWindowActiveState) {
        super.init(frame: .zero)
        self.material = material
        self.state = state
        blendingMode = .behindWindow
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = cornerRadius > 0
        // The layer rounds what is drawn, but the window's shadow follows the mask.
        if cornerRadius > 0 { maskImage = Self.roundedMask(radius: cornerRadius) }

        // A layer's origin is bottom-left in an unflipped view, so the gradient runs
        // from 1 to 0 to be brightest at the top.
        sheen.startPoint = CGPoint(x: 0.5, y: 1)
        sheen.endPoint = CGPoint(x: 0.5, y: 0)
        // A rounded surface is a pane, and light runs a good way down its face. A
        // square-cornered one is an edge of something larger, where the same gradient
        // is a wash rather than a rim — so there the highlight is held near the top.
        sheen.locations = cornerRadius > 0 ? [0, 0.35, 1] : [0, 0.05, 0.22]
        sheen.cornerRadius = cornerRadius
        sheen.cornerCurve = .continuous
        sheen.borderWidth = cornerRadius > 0 ? 1 : 0
        sheen.actions = ["position": NSNull(), "bounds": NSNull(), "colors": NSNull()]

        sheenView.wantsLayer = true
        sheenView.layer = sheen
        sheenView.autoresizingMask = [.width, .height]
        addSubview(sheenView)
        applySheenColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    public override func layout() {
        super.layout()
        sheenView.frame = bounds
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applySheenColors()
    }

    /// Lighter in dark appearance than a naive reading suggests, and much lighter in
    /// light appearance: the light material is already close to white, so a highlight
    /// that reads at all there has to be nearly opaque at the very top and gone by a
    /// third of the way down.
    private func applySheenColors() {
        let isDark = effectiveAppearance.isDark
        let top = isDark ? 0.16 : 0.55
        let mid = isDark ? 0.03 : 0.10
        sheen.colors = [
            NSColor(white: 1, alpha: top).cgColor,
            NSColor(white: 1, alpha: mid).cgColor,
            NSColor(white: 1, alpha: 0).cgColor,
        ]
        sheen.borderColor = NSColor(white: 1, alpha: isDark ? 0.14 : 0.5).cgColor
    }
}

// MARK: - Theme colour bridging

extension Color {
    /// A stored override, as a drawable colour. Built in sRGB because that is the
    /// space the components were captured in.
    public init(themeColor: ThemeColor) {
        self.init(.sRGB, red: themeColor.red, green: themeColor.green, blue: themeColor.blue)
    }

    /// This colour as storable components, or nil if it cannot be resolved into sRGB.
    ///
    /// A dynamic system colour resolves against whatever appearance is current when
    /// this is called, which is exactly right here: the user is looking at the swatch
    /// they are about to replace, and what they saw is what gets written down.
    public var themeColor: ThemeColor? {
        guard let srgb = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        return ThemeColor(red: Double(srgb.redComponent),
                          green: Double(srgb.greenComponent),
                          blue: Double(srgb.blueComponent))
    }
}

extension NSColor {
    /// A stored override as an AppKit colour. The menu bar draws in Core Graphics and
    /// never sees a SwiftUI `Color`, so it resolves overrides through here.
    public convenience init(themeColor: ThemeColor) {
        self.init(srgbRed: themeColor.red, green: themeColor.green, blue: themeColor.blue,
                  alpha: 1)
    }
}

extension NSAppearance {
    /// True when this appearance resolves to a dark variant. Used by the dynamic
    /// colours above, which must pick different values per appearance rather than
    /// relying on a single static colour that only works in one of them.
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

// MARK: - Precision hover cursors (safe in non-activating NSPanels)

/// AppKit tracking-area view that sets a custom `NSCursor` while hovered, even
/// inside a `.nonactivatingPanel` where SwiftUI's cursor APIs do not fire until activated.
private final class CustomCursorTrackingNSView: NSView {
    var cursor: NSCursor = .pointingHand
    private var trackingArea: NSTrackingArea?
    private var isInside = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isInside = true
        cursor.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        if isInside { cursor.set() }
    }

    override func mouseExited(with event: NSEvent) {
        if isInside {
            isInside = false
            NSCursor.arrow.set()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, isInside {
            isInside = false
            NSCursor.arrow.set()
        }
        super.viewWillMove(toWindow: newWindow)
    }
}

private struct CustomCursorOverlay: NSViewRepresentable {
    let cursor: NSCursor

    func makeNSView(context: Context) -> CustomCursorTrackingNSView {
        let view = CustomCursorTrackingNSView()
        view.cursor = cursor
        return view
    }

    func updateNSView(_ nsView: CustomCursorTrackingNSView, context: Context) {
        nsView.cursor = cursor
    }
}

extension View {
    /// Shows the macOS pointing-hand cursor strictly on clickable controls.
    public func pointingHandCursor(_ enabled: Bool = true) -> some View {
        overlay {
            if enabled {
                CustomCursorOverlay(cursor: .pointingHand)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Shows the precision crosshair cursor strictly on scrubbable time-series charts.
    public func crosshairCursor(_ enabled: Bool = true) -> some View {
        overlay {
            if enabled {
                CustomCursorOverlay(cursor: .crosshair)
                    .allowsHitTesting(false)
            }
        }
    }

    /// True single-pass frosted-glass Bento card with a 138° diagonal frost refraction
    /// gradient, fading diagonal optical rim (zero heavy uniform outline), and an isolated
    /// localized cursor ripple that NEVER changes whole-card color or floats the card.
    ///
    /// Performance: zero nested `.ultraThinMaterial` blurs (relies on the window's single
    /// hardware `NSVisualEffectView` / `NSGlassEffectView`), and the localized pointer ripple
    /// lives in its own leaf overlay so pointer movement never re-evaluates card content.
    public func frostedBentoCard(accent: Color? = nil,
                                 cornerRadius: CGFloat = 14,
                                 isSelected: Bool = false,
                                 isInteractive: Bool = true) -> some View {
        modifier(FrostedBentoCardModifier(accent: accent,
                                          cornerRadius: cornerRadius,
                                          isSelected: isSelected,
                                          showsCursorRipple: isInteractive))
    }
}

/// Isolated leaf view holding pointer state so moving the cursor across a card updates
/// ONLY this single radial sheen layer without invalidating the card's child telemetry tree.
private struct LocalizedCursorRippleLayer: View {
    let cornerRadius: CGFloat
    @State private var point: CGPoint?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                if let p = point, size.width > 0, size.height > 0 {
                    let center = UnitPoint(x: p.x / size.width, y: p.y / size.height)
                    // Soft localized frost pool (~140pt) rippling smoothly outward to transparent
                    shape.fill(
                        RadialGradient(
                            stops: [
                                .init(color: dark ? Color.white.opacity(0.115) : Color(red: 0.09, green: 0.20, blue: 0.42).opacity(0.075), location: 0.0),
                                .init(color: dark ? Color.white.opacity(0.042) : Color(red: 0.09, green: 0.20, blue: 0.42).opacity(0.028), location: 0.36),
                                .init(color: .clear, location: 1.0),
                            ],
                            center: center,
                            startRadius: 2,
                            endRadius: 138
                        )
                    )
                    // Whisper-light local edge catch when pointer glides near the card rim
                    shape.strokeBorder(
                        RadialGradient(
                            colors: [
                                dark ? Color.white.opacity(0.28) : Color.white.opacity(0.95),
                                .clear
                            ],
                            center: center,
                            startRadius: 2,
                            endRadius: 110
                        ),
                        lineWidth: 0.85
                    )
                }
            }
            .animation(.easeOut(duration: 0.18), value: point == nil)
        }
        .allowsHitTesting(false)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let loc):
                point = loc
            case .ended:
                point = nil
            }
        }
    }
}

private struct FrostedBentoCardModifier: ViewModifier {
    let accent: Color?
    let cornerRadius: CGFloat
    let isSelected: Bool
    let showsCursorRipple: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark

        content
            .background {
                // Single-pass 138° diagonal frosted-glass surface gradient (NO nested blur!)
                shape.fill(
                    LinearGradient(
                        stops: dark
                            ? [
                                .init(color: Color.white.opacity(isSelected ? 0.155 : 0.120), location: 0.0),
                                .init(color: Color.white.opacity(isSelected ? 0.070 : 0.052), location: 0.44),
                                .init(color: Color.white.opacity(0.020), location: 1.0),
                            ]
                            : [
                                .init(color: Color.white.opacity(isSelected ? 0.86 : 0.78), location: 0.0),
                                .init(color: Color.white.opacity(isSelected ? 0.56 : 0.48), location: 0.48),
                                .init(color: Color.white.opacity(0.28), location: 1.0),
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                if showsCursorRipple {
                    LocalizedCursorRippleLayer(cornerRadius: cornerRadius)
                }
            }
            .overlay {
                // Diagonal fading optical rim (upper-left catches light -> bottom-right fades out)
                shape.strokeBorder(
                    LinearGradient(
                        stops: isSelected && accent != nil
                            ? [
                                .init(color: accent!.opacity(dark ? 0.65 : 0.55), location: 0.0),
                                .init(color: accent!.opacity(dark ? 0.22 : 0.18), location: 0.55),
                                .init(color: Color.clear, location: 1.0),
                            ]
                            : (dark
                                ? [
                                    .init(color: Color.white.opacity(0.23), location: 0.0),
                                    .init(color: Color.white.opacity(0.07), location: 0.45),
                                    .init(color: Color.white.opacity(0.015), location: 1.0),
                                ]
                                : [
                                    .init(color: Color.white.opacity(0.95), location: 0.0),
                                    .init(color: Color.white.opacity(0.45), location: 0.48),
                                    .init(color: Color.white.opacity(0.14), location: 1.0),
                                ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isSelected ? 1.0 : 0.8
                )
                .allowsHitTesting(false)
            }
            .shadow(
                color: dark ? Color.black.opacity(0.18) : Color(red: 0.10, green: 0.18, blue: 0.34).opacity(0.055),
                radius: dark ? 10 : 8,
                x: 0,
                y: 3
            )
    }
}
