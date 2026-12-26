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

        public static func defaultMetricNSColor(_ id: CollectorID) -> NSColor {
            switch id {
            case .cpu:
                return dynamicColor(dark: (0.290, 0.565, 1.000), light: (0.114, 0.306, 0.847)) // #4A90FF / #1D4ED8
            case .memory:
                return dynamicColor(dark: (0.063, 0.824, 0.576), light: (0.020, 0.588, 0.412)) // #10D293 / #059669
            case .gpu:
                return dynamicColor(dark: (0.718, 0.388, 1.000), light: (0.486, 0.227, 0.929)) // #B763FF / #7C3AED
            case .network:
                return dynamicColor(dark: (0.055, 0.808, 0.933), light: (0.031, 0.569, 0.698)) // #0ECEEE / #0891B2
            case .disk:
                return dynamicColor(dark: (0.451, 0.471, 1.000), light: (0.310, 0.275, 0.898)) // #7378FF / #4F46E5
            case .power:
                return dynamicColor(dark: (1.000, 0.686, 0.118), light: (0.851, 0.467, 0.024)) // #FFAF1E / #D97706
            case .thermal:
                return dynamicColor(dark: (1.000, 0.490, 0.145), light: (0.918, 0.345, 0.047)) // #FF7D25 / #EA580C
            case .processes, .system:
                return .secondaryLabelColor
            }
        }

        /// Luminous electric-cyan sibling tone for Efficiency cores so P-cores and E-cores pop clearly.
        public static let efficiencyCore = Color(nsColor: dynamicColor(
            dark: (0.180, 0.820, 0.996),   // #2ED1FE
            light: (0.008, 0.518, 0.780)   // #0284C7
        ))

        /// Vivid solar amber & crimson-rose alert tones.
        public static let warning = Color(nsColor: warningNSColor)
        public static let critical = Color(nsColor: criticalNSColor)

        public static let warningNSColor = dynamicColor(
            dark: (1.000, 0.686, 0.118),   // #FFAF1E
            light: (0.851, 0.467, 0.024)   // #D97706
        )

        public static let criticalNSColor = dynamicColor(
            dark: (1.000, 0.278, 0.424),   // #FF476C
            light: (0.882, 0.114, 0.282)   // #E11D48
        )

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

        /// Subtle accent colour shift under heavy load for bars and core cells.
        public static func loadTint(for fraction: Double, base: Color) -> Color {
            if fraction >= 0.88 { return critical }
            if fraction >= 0.70 { return warning }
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

/// Horizontal capacity bar. Used for anything with a real 0...1 maximum, and never
/// for a rate, which has none.
public struct CapacityBar: View {
    private let fraction: Double
    private let tint: Color
    private let height: CGFloat

    public init(fraction: Double, tint: Color, height: CGFloat = 5) {
        self.fraction = min(max(fraction, 0), 1)
        self.tint = tint
        self.height = height
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Design.Palette.track)
                Capsule(style: .continuous)
                    .fill(tint)
                    // Never let a non-zero value render as an invisible sliver; the
                    // minimum width keeps 0.4% readable as "a little" rather than "none".
                    .frame(width: max(fraction > 0 ? height : 0, geometry.size.width * fraction))
            }
        }
        .frame(height: height)
        .animation(Design.Motion.respectingAccessibility(Design.Motion.value), value: fraction)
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

// MARK: - Pointing-hand hover cursor (safe in non-activating NSPanels)

/// AppKit tracking-area view that sets `NSCursor.pointingHand` while hovered, even
/// when hosted inside a `.nonactivatingPanel` where SwiftUI's cursor APIs or
/// `resetCursorRects` do not fire until the app activates.
private final class PointingHandTrackingNSView: NSView {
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
        NSCursor.pointingHand.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        if isInside { NSCursor.pointingHand.set() }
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

private struct PointingHandOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> PointingHandTrackingNSView {
        PointingHandTrackingNSView()
    }

    func updateNSView(_ nsView: PointingHandTrackingNSView, context: Context) {}
}

extension View {
    /// Shows the macOS pointing-hand cursor on hover without intercepting clicks or
    /// leaking cursor stack state if the view disappears while hovered.
    public func pointingHandCursor(_ enabled: Bool = true) -> some View {
        overlay {
            if enabled {
                PointingHandOverlay()
                    .allowsHitTesting(false)
            }
        }
    }

    /// Rich macOS frosted-glass Bento card surface with colored top-left ambient bloom,
    /// luminous top specular rim, and fluid spring hover illumination.
    public func frostedBentoCard(accent: Color? = nil,
                                 cornerRadius: CGFloat = 14,
                                 isSelected: Bool = false,
                                 isInteractive: Bool = true) -> some View {
        modifier(FrostedBentoCardModifier(accent: accent,
                                          cornerRadius: cornerRadius,
                                          isSelected: isSelected,
                                          isInteractive: isInteractive))
    }
}

private struct FrostedBentoCardModifier: ViewModifier {
    let accent: Color?
    let cornerRadius: CGFloat
    let isSelected: Bool
    let isInteractive: Bool

    @State private var isHovering = false
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark
        let bloomOpacity: Double = {
            if dark { return isSelected ? 0.34 : (isHovering ? 0.30 : 0.19) }
            return isSelected ? 0.20 : (isHovering ? 0.17 : 0.10)
        }()
        let topRim: Color = {
            if let accent, (isSelected || isHovering) {
                return accent.opacity(dark ? 0.88 : 0.65)
            }
            if let accent {
                return accent.opacity(dark ? 0.32 : 0.26)
            }
            return dark ? Color.white.opacity(0.22) : Color.white.opacity(0.90)
        }()
        let bottomRim: Color = {
            if let accent, (isSelected || isHovering) {
                return accent.opacity(dark ? 0.42 : 0.30)
            }
            return dark ? Color.white.opacity(0.08) : Color.black.opacity(0.09)
        }()

        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(dark
                               ? Color(red: 0.075, green: 0.090, blue: 0.135, opacity: isHovering ? 0.56 : 0.66)
                               : Color.white.opacity(isHovering ? 0.78 : 0.66))
                    if let accent {
                        shape.fill(
                            RadialGradient(
                                colors: [accent.opacity(bloomOpacity), accent.opacity(bloomOpacity * 0.25), Color.clear],
                                center: .topLeading,
                                startRadius: 6,
                                endRadius: 260
                            )
                        )
                    }
                    // Subtle overhead specular sheen across the upper glass pane
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(dark ? (isHovering ? 0.10 : 0.06) : 0.45), location: 0),
                                .init(color: Color.clear, location: 0.28),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [topRim, bottomRim],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: (isSelected || (isInteractive && isHovering)) ? 1.2 : Design.Space.hairline
                )
            )
            .shadow(
                color: (accent ?? Color.black).opacity(
                    dark
                        ? (isHovering ? 0.28 : 0.10)
                        : (isHovering ? 0.16 : 0.05)
                ),
                radius: isHovering ? 18 : 7,
                x: 0,
                y: isHovering ? 6 : 2
            )
            .offset(y: isInteractive && isHovering ? -1.5 : 0)
            .scaleEffect(isInteractive && isHovering ? 1.007 : 1.0)
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isHovering)
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isSelected)
            .onHover { hovering in
                guard isInteractive else { return }
                isHovering = hovering
            }
    }
}
