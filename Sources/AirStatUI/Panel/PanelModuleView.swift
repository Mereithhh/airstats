import SwiftUI
import AppKit
import AirStatKit

/// The one-glance answer for a module, shown on its header line.
///
/// Everything below the header is detail the user reads second; this is what they
/// read first, so each module contributes exactly one of them.
struct PanelSummary {
    enum Emphasis { case measurement, state }

    var value: String?
    var caption: String?
    var icon: String?
    var symbol: String?
    var fraction: Double?
    var emphasis: Emphasis = .measurement
}

/// One module of the panel: a header that carries the headline value, and detail
/// that the user can collapse away.
struct PanelModuleView: View {
    let module: PanelModule
    let engine: MetricsEngine
    let settings: SettingsStore
    var layout: PanelLayoutState?
    /// Width of the qualifier column beside the headline value, shared by every row so
    /// the numbers keep one right edge. See `PanelSummary.captionColumnWidth(for:)`.
    var captionColumnWidth: CGFloat

    @State private var isHovering = false
    /// Which window the module's history chart shows, once the user has picked one.
    /// View state rather than a setting: it is a glance choice, and it resets with
    /// the panel. Nil lets the chart choose by how much of the day exists.
    @State var historyRange: HistoryRange?

    /// Derived from the store rather than read from the environment so a module is
    /// correct wherever it is hosted, and injected below so the primitives it draws
    /// cannot disagree with it.
    var formatter: MetricFormatter {
        MetricFormatter(settings: settings.settings.general)
    }

    var isExpanded: Bool {
        let collapsed = layout?.collapsedModulesOverride
            ?? settings.settings.panel.collapsedModules
        return !collapsed.contains(module)
    }

    static let barTint = Design.Palette.metric(.cpu)

    var tint: Color { Design.Palette.metric(module.requiredSource) }

    var chartTint: Color { tint }

    var bandTint: Color { tint.opacity(0.16) }

    private var iconColor: Color { tint }

    /// Reserved width for the process list's value column, sized for the widest
    /// reading it can hold ("412.6%", "4.3 GB") so the column never reflows as
    /// processes come and go.
    static let processValueWidth: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if isExpanded || detailShowsFailure {
                detail
                    .padding(.horizontal, Design.Space.l)
                    .padding(.top, Design.Space.xs)
                    .padding(.bottom, Design.Space.m)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                .fill(Design.Palette.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                .strokeBorder(Design.Palette.cardBorder, lineWidth: Design.Space.hairline)
        )
        .environment(\.metricFormatter, formatter)
        .environment(\.isDisclosureInProgress, layout?.isDisclosureTransitionActive == true)
    }

    private var detailShowsFailure: Bool {
        switch module {
        case .cpu: return engine.cpu.failure != nil
        case .memory: return engine.memory.failure != nil
        case .gpu: return engine.gpu.failure != nil
        case .network: return engine.network.failure != nil
        case .disk: return engine.disk.failure != nil
        case .battery: return engine.power.failure != nil
        case .thermal: return engine.thermal.failure != nil
        case .processes: return engine.processes.failure != nil
        case .system: return engine.system.failure != nil
        }
    }

    // MARK: Header

    private var header: some View {
        Button(action: toggleCollapsed) {
            HStack(spacing: Design.Space.m) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(iconColor.opacity(0.16))
                    Image(systemName: summary.icon ?? module.symbolName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(iconColor)
                }
                .frame(width: 21, height: 21)

                Text(module.label)
                    .font(Design.Text.sectionHeader)
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)

                Spacer(minLength: Design.Space.s)

                if !isExpanded, let fraction = summary.fraction {
                    let barColor: Color = {
                        if module == .battery {
                            if fraction <= 0.20 { return Color(nsColor: .systemRed) }
                            if fraction <= 0.30 { return Color(nsColor: .systemOrange) }
                            return tint
                        }
                        return Design.Palette.loadTint(for: fraction, base: tint)
                    }()
                    CapacityBar(fraction: fraction, tint: barColor, height: 4)
                        .frame(width: 44)
                }

                headlineValue
                    .layoutPriority(1)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 10)
            }
            .padding(.horizontal, Design.Space.l)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(hoverHighlight)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                isHovering = hovering
            }
        }
        .accessibilityLabel(module.label)
        .accessibilityValue(summary.value ?? "")
        .accessibilityHint(isExpanded ? "收起" : "展开")
    }

    @ViewBuilder
    private var hoverHighlight: some View {
        RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
            .fill(isHovering && layout?.isDisclosureTransitionActive != true
                  ? Design.Palette.track.opacity(0.5) : .clear)
    }

    @ViewBuilder
    private var headlineValue: some View {
        if let value = summary.value {
            HStack(alignment: .firstTextBaseline, spacing: Design.Space.xs) {
                if let symbol = summary.symbol {
                    Image(systemName: symbol)
                        .font(Design.Text.caption.weight(.semibold))
                        .foregroundStyle(tint)
                }
                Text(value)
                    .font(summary.emphasis == .measurement ? Design.Text.headline : Design.Text.value)
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                if let caption = summary.caption {
                    Text(caption)
                        .font(Design.Text.caption)
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                }
            }
        }
    }

    private func toggleCollapsed() {
        if let coordinate = layout?.toggleModule {
            coordinate(module)
            return
        }
        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
            settings.update { s in
                s.panel.collapsedModules = s.panel.collapsedModules(toggling: module)
            }
        }
    }

    // MARK: Summary

    private var summary: PanelSummary {
        .make(for: module, engine: engine, formatter: formatter)
    }

}

extension PanelSummary {
    /// The one-glance answer for `module`, or an empty summary while it has nothing yet.
    @MainActor
    static func make(for module: PanelModule, engine: MetricsEngine,
                     formatter: MetricFormatter) -> PanelSummary {
        switch module {
        case .cpu:
            guard let cpu = engine.cpu.value else { return PanelSummary() }
            return PanelSummary(value: formatter.percent(cpu.total.busy),
                                fraction: cpu.total.busy)
        case .memory:
            guard let memory = engine.memory.value else { return PanelSummary() }
            return PanelSummary(value: formatter.memory(memory.usedBytes),
                                caption: "/ \(formatter.memory(memory.totalBytes))",
                                fraction: memory.usedFraction)
        case .gpu:
            guard let gpu = engine.gpu.value, let device = gpu.primary else { return PanelSummary() }
            guard let utilization = device.utilization else {
                return PanelSummary(value: device.name, emphasis: .state)
            }
            return PanelSummary(value: formatter.percent(utilization),
                                caption: nil,
                                fraction: utilization)
        case .network:
            guard let network = engine.network.value else { return PanelSummary() }
            return PanelSummary(value: "↓ \(formatter.networkRate(network.downloadBytesPerSecond))",
                                caption: "↑ \(formatter.networkRate(network.uploadBytesPerSecond))")
        case .disk:
            guard let disk = engine.disk.value, let root = disk.rootVolume else { return PanelSummary() }
            return PanelSummary(value: formatter.storage(root.availableBytes),
                                caption: "可用",
                                fraction: root.usedFraction)
        case .battery:
            guard let power = engine.power.value else { return PanelSummary() }
            guard power.hasBattery, let percentage = power.percentage else {
                return PanelSummary(value: power.isPluggedIn ? "电源供电" : MetricFormatter.unavailable,
                                    icon: "powerplug",
                                    emphasis: .state)
            }
            return PanelSummary(value: formatter.percentValue(percentage),
                                caption: power.isCharging ? "充电中" : nil,
                                fraction: percentage / 100)
        case .thermal:
            guard let thermal = engine.thermal.value else { return PanelSummary() }
            guard let celsius = thermal.cpuCelsius else {
                return PanelSummary(value: thermal.pressure.label,
                                    emphasis: .state)
            }
            return PanelSummary(value: formatter.temperature(celsius),
                                caption: thermal.pressure.label,
                                fraction: min(max((celsius - 30) / 70, 0), 1))
        case .processes:
            guard let processes = engine.processes.value else { return PanelSummary() }
            return PanelSummary(value: formatter.count(processes.totalProcessCount),
                                caption: "运行中")
        case .system:
            guard let system = engine.system.value else { return PanelSummary() }
            return PanelSummary(value: formatter.uptime(system.uptime), caption: "已运行")
        }
    }

    /// The width the qualifier column needs to hold the widest caption in `summaries`.
    ///
    /// Measured from what is on screen rather than reserved for the longest caption the
    /// panel can ever show: sized for "charging", the column stood mostly empty on any
    /// Mac that was not charging and the whole right edge read as a gap. Every row still
    /// takes the same width, so the numbers keep their shared right edge; that edge
    /// just sits where the captions actually end.
    static func captionColumnWidth(for summaries: [PanelSummary]) -> CGFloat {
        let font = NSFont.systemFont(ofSize: Design.Text.captionSize)
        let widest = summaries.compactMap(\.caption).map {
            ($0 as NSString).size(withAttributes: [.font: font]).width
        }.max() ?? 0
        return ceil(widest)
    }
}
