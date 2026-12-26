import SwiftUI
import AirStatKit

/// One labelled slice of a whole.
public struct CompositionSegment: Equatable, Identifiable {
    public let id: String
    public let label: String
    /// The abbreviation used when the legend has to fit on one line. Defaults to
    /// `label`; supply something shorter for the words that are the reason it does
    /// not fit ("Compressed" is 60pt of a 340pt panel on its own).
    public let shortLabel: String
    /// In whatever unit `StackedCompositionBar`'s format expects — bytes, for both
    /// the memory and disk breakdowns.
    public let value: Double
    public let tint: Color
    /// Free space, purgeable space: real parts of the total, but not *consumption*.
    /// Drawn as track rather than colour so the eye reads the bar as "how much is
    /// taken" without the app having to hide anything.
    public let isRemainder: Bool

    public init(id: String, label: String, shortLabel: String? = nil,
                value: Double, tint: Color, isRemainder: Bool = false) {
        self.id = id
        self.label = label
        self.shortLabel = shortLabel ?? label
        self.value = max(0, value)
        self.tint = tint
        self.isRemainder = isRemainder
    }
}

/// A single horizontal bar split into labelled segments, with a legend beneath.
///
/// Memory (app / wired / compressed / cached / free) and disk (used / purgeable /
/// free) are the same picture: a fixed total, divided. Both get the same component so
/// they read as the same kind of fact.
public struct StackedCompositionBar: View {
    private let segments: [CompositionSegment]
    private let format: ChartValueFormat
    private let barHeight: CGFloat
    private let showsLegend: Bool
    private let accessibilityTitle: String
    private let hoveredSegment: Binding<CompositionSegment?>?

    @State private var internalHoveredID: String?
    @Environment(\.metricFormatter) private var formatter
    @Environment(\.colorScheme) private var colorScheme

    public init(_ segments: [CompositionSegment],
                format: ChartValueFormat,
                title: String,
                barHeight: CGFloat = 10,
                showsLegend: Bool = true,
                hoveredSegment: Binding<CompositionSegment?>? = nil) {
        self.segments = segments
        self.format = format
        self.accessibilityTitle = title
        self.barHeight = barHeight
        self.showsLegend = showsLegend
        self.hoveredSegment = hoveredSegment
    }

    private var activeHoverID: String? {
        hoveredSegment?.wrappedValue?.id ?? internalHoveredID
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Design.Space.s) {
            GeometryReader { proxy in
                bar(in: proxy.size)
            }
            .frame(height: barHeight)
            if showsLegend { legend }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(accessibilityValue)
    }

    private var total: Double { segments.reduce(0) { $0 + $1.value } }

    @ViewBuilder
    private func bar(in size: CGSize) -> some View {
        let dark = colorScheme == .dark
        let radius = min(size.height / 2.2, 6)
        let outline = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let inset: CGFloat = size.height >= 10 ? 2 : 1
        let innerSize = CGSize(width: max(0, size.width - inset * 2), height: max(0, size.height - inset * 2))
        let rects = segmentRects(in: innerSize)
        let hoverID = activeHoverID
        let sliceRadius = max(2, min(innerSize.height / 2.4, 4.5))

        ZStack(alignment: .leading) {
            outline.fill(Design.Palette.wellFill)
            if total > 0, innerSize.width > 0 {
                ZStack(alignment: .leading) {
                    ForEach(rects) { item in
                        let isHovered = hoverID == item.segment.id
                        let isDimmed = hoverID != nil && !isHovered
                        let sliceShape = RoundedRectangle(cornerRadius: sliceRadius, style: .continuous)
                        if item.segment.isRemainder {
                            sliceShape
                                .fill(isHovered ? Design.Palette.wellHoverFill : Design.Palette.track.opacity(0.45))
                                .opacity(isDimmed ? 0.30 : 1.0)
                                .frame(width: item.width, height: innerSize.height)
                                .offset(x: item.x)
                        } else {
                            let topAlpha: Double = isHovered ? (dark ? 0.66 : 0.56) : (dark ? 0.44 : 0.36)
                            let botAlpha: Double = isHovered ? (dark ? 0.34 : 0.28) : (dark ? 0.18 : 0.16)
                            let edgeAlpha: Double = isHovered ? 0.88 : (dark ? 0.56 : 0.48)
                            sliceShape
                                .fill(LinearGradient(
                                    colors: [item.segment.tint.opacity(topAlpha), item.segment.tint.opacity(botAlpha)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ))
                                .overlay(
                                    sliceShape.strokeBorder(item.segment.tint.opacity(edgeAlpha), lineWidth: isHovered ? 1.0 : 0.65)
                                )
                                .opacity(isDimmed ? 0.26 : 1.0)
                                .frame(width: item.width, height: innerSize.height)
                                .offset(x: item.x)
                        }
                    }
                }
                .frame(width: innerSize.width, height: innerSize.height, alignment: .leading)
                .offset(x: inset)
                .animation(.easeOut(duration: 0.10), value: hoverID)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard hoveredSegment != nil else { return }
            switch phase {
            case .active(let location):
                let lx = location.x - inset
                let hit = rects.first { lx >= $0.x && lx <= $0.x + $0.width }?.segment
                    ?? rects.last?.segment
                if internalHoveredID != hit?.id {
                    internalHoveredID = hit?.id
                    hoveredSegment?.wrappedValue = hit
                }
            case .ended:
                internalHoveredID = nil
                hoveredSegment?.wrappedValue = nil
            }
        }
    }

    private struct SegmentRect: Identifiable {
        let segment: CompositionSegment
        let x: CGFloat
        let width: CGFloat
        var id: String { segment.id }
    }

    private func segmentRects(in size: CGSize) -> [SegmentRect] {
        guard total > 0, size.width > 0 else { return [] }
        let gap: CGFloat = size.height >= 8 ? 2.5 : 1.5
        var result: [SegmentRect] = []
        var x: CGFloat = 0
        for (idx, segment) in segments.enumerated() {
            let rawWidth = CGFloat(segment.value / total) * size.width
            let drawn = segment.value > 0 ? max(rawWidth, 3) : 0
            defer { x += rawWidth }
            guard drawn > 0 else { continue }
            let trimmed = (idx < segments.count - 1 && drawn > gap + 2) ? drawn - gap : drawn
            result.append(SegmentRect(segment: segment, x: x, width: trimmed))
        }
        return result
    }

    // MARK: Legend

    /// Widest form first: one line with full words, one line with abbreviations, then
    /// two columns over as many rows as it takes.
    ///
    /// The two-column grid costs about 47pt for five segments where a single line costs
    /// 12pt, and in a 340pt panel that difference is the module. So the single line is
    /// tried first and only genuinely gives way when the words will not fit.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            inlineLegend(abbreviated: false)
            inlineLegend(abbreviated: true)
            gridLegend
        }
        .accessibilityHidden(true)
    }

    private func inlineLegend(abbreviated: Bool) -> some View {
        HStack(spacing: Design.Space.m) {
            ForEach(segments) { segment in
                entry(segment, abbreviated: abbreviated).fixedSize()
            }
            Spacer(minLength: 0)
        }
    }

    private var gridLegend: some View {
        VStack(alignment: .leading, spacing: Design.Space.xs) {
            ForEach(Array(legendRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: Design.Space.l) {
                    ForEach(row) { segment in
                        entry(segment, abbreviated: false)
                    }
                    if row.count == 1 { Spacer(minLength: 0) }
                }
            }
        }
    }

    private var legendRows: [[CompositionSegment]] {
        stride(from: 0, to: segments.count, by: 2).map { start in
            Array(segments[start..<min(start + 2, segments.count)])
        }
    }

    private func entry(_ segment: CompositionSegment, abbreviated: Bool) -> some View {
        HStack(spacing: Design.Space.s) {
            // The remainder swatch gets an outline: filled with the track colour alone
            // it reads as a missing swatch rather than as "this part is empty".
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(segment.isRemainder ? Design.Palette.track : segment.tint)
                .overlay {
                    if segment.isRemainder {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .strokeBorder(Design.Palette.separator, lineWidth: Design.Space.hairline)
                    }
                }
                .frame(width: 6, height: 6)
            SwiftUI.Text(abbreviated ? segment.shortLabel : segment.label)
                .font(Design.Text.caption)
                .foregroundStyle(Design.Palette.secondaryText)
                .lineLimit(1)
            SwiftUI.Text(format.string(segment.value, using: formatter))
                .font(Design.Text.micro.monospacedDigit())
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessibilityValue: String {
        guard total > 0 else { return "No data" }
        let parts = segments.map { segment in
            let share = formatter.percent(segment.value / total)
            return "\(segment.label) \(format.string(segment.value, using: formatter)), \(share)"
        }
        return "Total \(format.string(total, using: formatter)). " + parts.joined(separator: ". ")
    }
}

extension CompositionSegment {
    /// Harmonised 4-colour memory breakdown matching the Pro Instrument palette.
    public static func memory(_ memory: MemorySnapshot) -> [CompositionSegment] {
        [
            CompositionSegment(id: "app", label: "应用", shortLabel: "应用",
                               value: Double(memory.appBytes), tint: Design.Palette.defaultMetric(.cpu)),
            CompositionSegment(id: "wired", label: "联动", shortLabel: "联动",
                               value: Double(memory.wiredBytes), tint: Design.Palette.warning),
            CompositionSegment(id: "compressed", label: "压缩", shortLabel: "压缩",
                               value: Double(memory.compressedBytes), tint: Design.Palette.defaultMetric(.gpu)),
            CompositionSegment(id: "cached", label: "缓存", shortLabel: "缓存",
                               value: Double(memory.cachedBytes), tint: Design.Palette.defaultMetric(.memory)),
            CompositionSegment(id: "free", label: "空闲", shortLabel: "空闲",
                               value: Double(memory.freeBytes),
                               tint: Design.Palette.track, isRemainder: true),
        ]
    }

    /// 3-segment disk capacity breakdown: truly used, macOS purgeable cache, and free space.
    public static func disk(_ volume: VolumeInfo) -> [CompositionSegment] {
        let purgeable = min(volume.purgeableBytes, volume.availableBytes > volume.freeBytes ? volume.availableBytes - volume.freeBytes : volume.purgeableBytes)
        let activeUsed = volume.usedBytes > purgeable ? volume.usedBytes - purgeable : volume.usedBytes
        let free = volume.freeBytes
        return [
            CompositionSegment(id: "used", label: "已用", shortLabel: "已用",
                               value: Double(activeUsed), tint: Design.Palette.defaultMetric(.disk)),
            CompositionSegment(id: "purgeable", label: "可清除", shortLabel: "可清除",
                               value: Double(purgeable), tint: Design.Palette.defaultMetric(.network)),
            CompositionSegment(id: "free", label: "可用", shortLabel: "可用",
                               value: Double(free), tint: Design.Palette.track, isRemainder: true),
        ]
    }
}
