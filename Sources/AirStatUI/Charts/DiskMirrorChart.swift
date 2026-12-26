import SwiftUI
import AirStatKit

/// Single-Canvas dual-direction mirror waveform for Disk I/O throughput:
/// - Upper half (above midline): Read bytes/sec in soft iris blue
/// - Lower half (below midline): Write bytes/sec in soft apricot
///
/// Zero offscreen blur passes and zero per-tick spring animations; interactive hover
/// renders a crisp crosshair + frosted readout pill with exact Read & Write rates.
public struct DiskMirrorChart: View {
    let history: MetricHistory
    let day: MinuteHistory
    let height: CGFloat
    @Binding var range: HistoryRange?

    @State private var hoverFraction: Double?
    @Environment(\.metricFormatter) private var formatter
    @Environment(\.colorScheme) private var colorScheme

    public init(history: MetricHistory,
                day: MinuteHistory,
                height: CGFloat = 62,
                range: Binding<HistoryRange?>) {
        self.history = history
        self.day = day
        self.height = height
        self._range = range
    }

    private var resolvedRange: HistoryRange {
        range ?? (day.collectedSpan(of: .diskRead) >= HistoryChart.dayDefaultThreshold ? .day : .recent)
    }

    private func samplePair() -> (reads: [Double], writes: [Double], peak: Double) {
        let rVals: [Double]
        let wVals: [Double]
        switch resolvedRange {
        case .recent:
            rVals = history[.diskRead].values.map(Double.init)
            wVals = history[.diskWrite].values.map(Double.init)
        case .day:
            let rs = day.series(.diskRead)
            let ws = day.series(.diskWrite)
            let count = min(rs.counts.count, ws.counts.count)
            // Downsample cleanly to <= 120 points for fast single-pass Canvas drawing
            let strideStep = max(1, count / 120)
            var rOut: [Double] = []
            var wOut: [Double] = []
            rOut.reserveCapacity(min(count, 120))
            wOut.reserveCapacity(min(count, 120))
            var idx = 0
            while idx < count {
                let end = min(idx + strideStep, count)
                var rMax = 0.0, wMax = 0.0
                for j in idx..<end {
                    if rs.counts[j] > 0 { rMax = max(rMax, Double(rs.maxima[j])) }
                    if ws.counts[j] > 0 { wMax = max(wMax, Double(ws.maxima[j])) }
                }
                rOut.append(rMax)
                wOut.append(wMax)
                idx = end
            }
            rVals = rOut
            wVals = wOut
        }
        let n = min(rVals.count, wVals.count)
        let rSlice = Array(rVals.prefix(n))
        let wSlice = Array(wVals.prefix(n))
        let maxVal = max(rSlice.max() ?? 0, wSlice.max() ?? 0, 1024 * 64)
        return (rSlice, wSlice, maxVal)
    }

    public var body: some View {
        let pair = samplePair()
        let readTint = Design.Palette.metric(.disk)
        let writeTint = Design.Palette.diskWrite
        let dark = colorScheme == .dark

        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Design.Palette.wellFill)

                    Canvas(rendersAsynchronously: false) { ctx, s in
                        let midY = s.height * 0.54
                        // Subtle center horizon line
                        var horizon = Path()
                        horizon.move(to: CGPoint(x: 0, y: midY))
                        horizon.addLine(to: CGPoint(x: s.width, y: midY))
                        ctx.stroke(horizon, with: .color(Design.Palette.primaryText.opacity(0.08)), lineWidth: 0.75)

                        let n = pair.reads.count
                        guard n >= 2, s.width > 4, s.height > 8 else { return }

                        let topRoom = midY - 5
                        let botRoom = s.height - midY - 5
                        var rLine = Path()
                        var wLine = Path()

                        for i in 0..<n {
                            let x = s.width * CGFloat(i) / CGFloat(n - 1)
                            let rFrac = min(max(pair.reads[i] / pair.peak, 0), 1)
                            let wFrac = min(max(pair.writes[i] / pair.peak, 0), 1)
                            let ry = midY - CGFloat(rFrac) * topRoom
                            let wy = midY + CGFloat(wFrac) * botRoom
                            if i == 0 {
                                rLine.move(to: CGPoint(x: x, y: ry))
                                wLine.move(to: CGPoint(x: x, y: wy))
                            } else {
                                rLine.addLine(to: CGPoint(x: x, y: ry))
                                wLine.addLine(to: CGPoint(x: x, y: wy))
                            }
                        }

                        var rArea = rLine
                        rArea.addLine(to: CGPoint(x: s.width, y: midY))
                        rArea.addLine(to: CGPoint(x: 0, y: midY))
                        rArea.closeSubpath()

                        var wArea = wLine
                        wArea.addLine(to: CGPoint(x: s.width, y: midY))
                        wArea.addLine(to: CGPoint(x: 0, y: midY))
                        wArea.closeSubpath()

                        let areaAlpha: Double = dark ? 0.30 : 0.24
                        ctx.fill(rArea, with: .linearGradient(
                            Gradient(colors: [readTint.opacity(areaAlpha), readTint.opacity(0.02)]),
                            startPoint: CGPoint(x: 0, y: 4),
                            endPoint: CGPoint(x: 0, y: midY)
                        ))
                        ctx.fill(wArea, with: .linearGradient(
                            Gradient(colors: [writeTint.opacity(0.02), writeTint.opacity(areaAlpha)]),
                            startPoint: CGPoint(x: 0, y: midY),
                            endPoint: CGPoint(x: 0, y: s.height - 4)
                        ))

                        ctx.stroke(rLine, with: .color(readTint.opacity(0.90)),
                                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        ctx.stroke(wLine, with: .color(writeTint.opacity(0.88)),
                                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

                        if let frac = hoverFraction {
                            let hx = s.width * CGFloat(frac)
                            var ch = Path()
                            ch.move(to: CGPoint(x: hx, y: 0))
                            ch.addLine(to: CGPoint(x: hx, y: s.height))
                            ctx.stroke(ch, with: .color(Design.Palette.primaryText.opacity(0.32)), lineWidth: 1.0)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    if let frac = hoverFraction, pair.reads.count >= 2 {
                        let idx = min(max(Int((frac * Double(pair.reads.count - 1)).rounded()), 0), pair.reads.count - 1)
                        let rText = formatter.diskRate(pair.reads[idx], compact: true)
                        let wText = formatter.diskRate(pair.writes[idx], compact: true)
                        let px = min(max(size.width * CGFloat(frac), 62), size.width - 62)
                        Text("▲ \(rText) · ▼ \(wText)")
                            .font(.system(size: 9, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(.regularMaterial, in: Capsule())
                            .position(x: px, y: 11)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .crosshairCursor()
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let pt):
                        guard size.width > 0 else { return }
                        hoverFraction = min(max(Double(pt.x / size.width), 0), 1)
                    case .ended:
                        hoverFraction = nil
                    }
                }
            }
            .frame(height: height)

            HStack(spacing: 6) {
                HistoryRangePicker(range: Binding(get: { resolvedRange }, set: { range = $0 }),
                                   recentLabel: "5m")
                Spacer(minLength: 4)
                Text("上方读取 · 下方写入")
                    .font(Design.Text.micro)
                    .foregroundStyle(Design.Palette.tertiaryText)
            }
        }
    }
}
