import AppKit
import SwiftUI
import AirStatKit

/// Ultra-efficient, modular macOS Frosted-Glass Bento Desktop Dashboard (v3.0).
///
/// Performance architecture:
/// - Every Bento section is an isolated subview observing ONLY its own domain property on
///   `MetricsEngine` (`engine.cpu`, `engine.memory`, `engine.gpu`, `engine.disk`, etc.).
/// - Single hardware `NSVisualEffectView` backdrop on the window; cards use lightweight 138°
///   diagonal translucent glass gradients + isolated localized cursor ripple (zero nested blurs).
/// - Zero per-tick 120Hz spring animations on live telemetry numbers, bars, or 30-core Canvas.
/// - Strict cursor discipline: pointing-hand ONLY on clickable controls, crosshair on scrub charts,
///   standard arrow on hover-inspectable display surfaces.
public struct DashboardView: View {
    let engine: MetricsEngine
    let settings: SettingsStore
    var windowState: DashboardWindowState?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.panelActions) private var actions

    public init(engine: MetricsEngine, settings: SettingsStore) {
        self.engine = engine
        self.settings = settings
        self.windowState = nil
    }

    init(engine: MetricsEngine, settings: SettingsStore, windowState: DashboardWindowState?) {
        self.engine = engine
        self.settings = settings
        self.windowState = windowState
    }

    private var formatter: MetricFormatter {
        MetricFormatter(settings: settings.settings.general)
    }

    public var body: some View {
        ZStack {
            windowFrostedTint

            VStack(spacing: 0) {
                DashboardTitleBar(engine: engine, settings: settings, windowState: windowState, onOpenSettings: { actions.openSettings() })
                Rectangle()
                    .fill(Design.Palette.primaryText.opacity(colorScheme == .dark ? 0.065 : 0.075))
                    .frame(height: 0.75)

                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 9.5) {
                        // Row 1: SoC Hardware Architecture Topology + Live 4-Ring Balance Cluster
                        DashboardHardwareRow(engine: engine)

                        // Row 2: Major 2-Column Bento (CPU 30-Core Canvas | Unified Memory)
                        Grid(horizontalSpacing: 11, verticalSpacing: 9.5) {
                            GridRow {
                                DashboardCPUCard(engine: engine, settings: settings)
                                DashboardMemoryCard(engine: engine, settings: settings)
                            }
                        }

                        // Row 3: Asymmetric 3-Column Bento (GPU | Visual Disk & Mirror I/O | Power & Sensors)
                        HStack(alignment: .top, spacing: 11) {
                            DashboardGPUCard(engine: engine, settings: settings)
                                .frame(maxWidth: .infinity)
                            DashboardDiskCard(engine: engine, settings: settings)
                                .frame(maxWidth: .infinity)
                            DashboardPowerSensorsCard(engine: engine, settings: settings)
                                .frame(width: 318)
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        // Row 4: Full-Width Searchable 3-Column Process Workbench
                        DashboardProcessWorkbench(engine: engine)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
        .environment(\.metricFormatter, formatter)
    }

    /// Subtle translucent frost glaze over the window's hardware NSVisualEffectView.
    private var windowFrostedTint: some View {
        let dark = colorScheme == .dark
        return LinearGradient(
            stops: dark
                ? [
                    .init(color: Color(red: 0.11, green: 0.13, blue: 0.20).opacity(0.46), location: 0.0),
                    .init(color: Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.40), location: 0.55),
                    .init(color: Color(red: 0.05, green: 0.06, blue: 0.10).opacity(0.48), location: 1.0),
                ]
                : [
                    .init(color: Color.white.opacity(0.48), location: 0.0),
                    .init(color: Color(red: 0.96, green: 0.97, blue: 1.0).opacity(0.32), location: 0.55),
                    .init(color: Color(red: 0.93, green: 0.96, blue: 1.0).opacity(0.42), location: 1.0),
                ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Title Bar (Clean Left-Aligned + 3-State Appearance Switcher)

private struct DashboardTitleBar: View {
    let engine: MetricsEngine
    let settings: SettingsStore
    let windowState: DashboardWindowState?
    let onOpenSettings: () -> Void

    @Environment(\.metricFormatter) private var formatter
    @Environment(\.colorScheme) private var colorScheme

    private func appearanceIcon(for mode: AppearanceMode) -> String {
        switch mode {
        case .system: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }

    var body: some View {
        let sys = engine.system.value
        let model = sys.map { $0.modelName.isEmpty ? "Mac" : $0.modelName } ?? "Mac"
        let osTag = sys.flatMap { !$0.osVersion.isEmpty ? "\($0.osName.isEmpty ? "macOS" : $0.osName) \($0.osVersion)" : nil }
        let uptimeTag = sys.map { "已运行 \(formatter.uptime($0.uptime))" }
        let meta = [model, osTag, uptimeTag].compactMap { $0 }.joined(separator: " · ")
        let appearanceMode = settings.settings.general.appearance

        HStack(spacing: 10) {
            if windowState != nil {
                Spacer().frame(width: 66)
            }

            HStack(spacing: 7) {
                Circle()
                    .fill(Design.Palette.metric(.memory).opacity(0.90))
                    .frame(width: 6.5, height: 6.5)
                Text("airstats")
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Design.Palette.primaryText)
                Rectangle()
                    .fill(Design.Palette.primaryText.opacity(0.14))
                    .frame(width: 0.75, height: 11)
                    .padding(.horizontal, 2)
                Text(meta)
                    .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let windowState {
                titlePillButton(icon: appearanceIcon(for: appearanceMode),
                                label: appearanceMode.label,
                                active: appearanceMode != .system) {
                    windowState.cycleAppearance?()
                }
                .help("全局切换主题外观（跟随系统 / 深色 / 浅色，同步菜单栏与设置）")

                titlePillButton(icon: windowState.isPinned ? "pin.fill" : "pin",
                                label: windowState.isPinned ? "已置顶" : "置顶",
                                active: windowState.isPinned) {
                    windowState.togglePin?()
                }
            }

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .frame(width: 26, height: 23)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.065) : Color.white.opacity(0.55))
                    )
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("打开设置")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
    }

    private func titlePillButton(icon: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        let dark = colorScheme == .dark
        return Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(active ? Design.Palette.metric(.cpu) : Design.Palette.secondaryText)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(active
                          ? Design.Palette.metric(.cpu).opacity(dark ? 0.20 : 0.14)
                          : (dark ? Color.white.opacity(0.065) : Color.white.opacity(0.55)))
            )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }
}

// MARK: - Row 1: SoC Hardware Architecture Topology + Live 4-Ring System Balance

private struct DashboardHardwareRow: View {
    let engine: MetricsEngine

    @State private var hoveredNodeID: String?
    @State private var hoveredRingID: String?
    @Environment(\.metricFormatter) private var formatter
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let sys = engine.system.value
        let cpu = engine.cpu.value
        let mem = engine.memory.value
        let gpu = engine.gpu.value?.primary
        let disk = engine.disk.value
        let rootVol = disk?.rootVolume ?? disk?.volumes.first

        let chip = sys.map { $0.chipName.isEmpty ? $0.modelName : $0.chipName } ?? "Apple Silicon"
        let pCount = max(sys?.performanceCores ?? 0, cpu.map { clusterCores($0, .performance).count } ?? 0)
        let eCount = max(sys?.efficiencyCores ?? 0, cpu.map { clusterCores($0, .efficiency).count } ?? 0)
        let totalCores = max(pCount + eCount, cpu?.perCore.count ?? sys?.physicalCores ?? 0)
        let gpuCores = gpu?.coreCount ?? sys?.gpuCoreCount
        let totalRAM = mem?.totalBytes ?? sys?.totalMemoryBytes ?? 0
        let totalDisk = rootVol?.totalBytes ?? 0

        let cpuFrac = cpu?.total.busy ?? 0
        let memFrac = mem?.usedFraction ?? 0
        let gpuFrac = gpu?.utilization ?? 0
        let diskFrac = rootVol?.usedFraction ?? 0

        HStack(spacing: 11) {
            // Left: Apple Silicon Hardware Bus Topology Diagram
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(chip)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Design.Palette.primaryText)
                    Text("硬件架构拓扑 · 统一内存总线")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(Design.Palette.tertiaryText)
                    Spacer(minLength: 6)
                    Text(hwHoverReadout(cpu: cpu, mem: mem, gpu: gpu, disk: disk, rootVol: rootVol, pCount: pCount, eCount: eCount))
                        .font(.system(size: 10, weight: hoveredNodeID != nil ? .medium : .regular).monospacedDigit())
                        .foregroundStyle(hoveredNodeID != nil ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                        .lineLimit(1)
                }

                HStack(spacing: 0) {
                    hwNode(
                        id: "cpu",
                        tag: "CPU",
                        pctText: formatter.percent(cpuFrac),
                        headline: totalCores > 0 ? "\(totalCores) 核" : "—",
                        sub: (pCount > 0 && eCount > 0) ? "\(pCount)P + \(eCount)E" : "Apple Silicon",
                        tint: Design.Palette.metric(.cpu)
                    ) {
                        if pCount > 0 && eCount > 0 {
                            let pFrac = Double(pCount) / Double(pCount + eCount)
                            dualRatioBar(firstFrac: pFrac, firstTint: Design.Palette.metric(.cpu),
                                         secondFrac: 1 - pFrac, secondTint: Design.Palette.efficiencyCore)
                        } else {
                            CapacityBar(fraction: cpuFrac, tint: Design.Palette.metric(.cpu), height: 5.5)
                        }
                    }

                    hwBusConnector

                    hwNode(
                        id: "mem",
                        tag: "UNIFIED RAM",
                        pctText: formatter.percent(memFrac),
                        headline: totalRAM > 0 ? formatter.memory(totalRAM) : "—",
                        sub: mem.map { "已用 \(formatter.memory($0.usedBytes))" } ?? "统一内存",
                        tint: Design.Palette.metric(.memory)
                    ) {
                        if let mem {
                            StackedCompositionBar(CompositionSegment.memory(mem),
                                                  format: .memoryBytes,
                                                  title: "内存",
                                                  barHeight: 6,
                                                  showsLegend: false)
                        } else {
                            CapacityBar(fraction: memFrac, tint: Design.Palette.metric(.memory), height: 5.5)
                        }
                    }

                    hwBusConnector

                    hwNode(
                        id: "gpu",
                        tag: "GPU METAL",
                        pctText: formatter.percent(gpuFrac),
                        headline: gpuCores.map { "\($0) 核" } ?? "集成 GPU",
                        sub: gpu?.vramAllocatedBytes.map { "分配 \(formatter.memory($0))" } ?? "Metal",
                        tint: Design.Palette.metric(.gpu)
                    ) {
                        let allocFrac: Double = {
                            guard let a = gpu?.vramAllocatedBytes, let t = gpu?.vramTotalBytes, t > 0 else { return gpuFrac }
                            return min(Double(a) / Double(t), 1)
                        }()
                        CapacityBar(fraction: allocFrac, tint: Design.Palette.metric(.gpu), height: 5.5)
                    }

                    hwBusConnector

                    hwNode(
                        id: "disk",
                        tag: "NVMe SSD",
                        pctText: formatter.percent(diskFrac),
                        headline: totalDisk > 0 ? formatter.storage(totalDisk) : "—",
                        sub: rootVol.map { "余 \(formatter.storage($0.availableBytes)) · \($0.fileSystem ?? "APFS")" } ?? "APFS",
                        tint: Design.Palette.metric(.disk)
                    ) {
                        if let rootVol {
                            StackedCompositionBar(CompositionSegment.disk(rootVol),
                                                  format: .storageBytes,
                                                  title: "磁盘",
                                                  barHeight: 6,
                                                  showsLegend: false)
                        } else {
                            CapacityBar(fraction: diskFrac, tint: Design.Palette.metric(.disk), height: 5.5)
                        }
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedBentoCard(cornerRadius: 14, isInteractive: true)

            // Right: Live 4-Ring System Balance Cluster
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("整机实时负荷环")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 4)
                    Text(ringHoverReadout(cpu: cpu, mem: mem, gpu: gpu, rootVol: rootVol))
                        .font(.system(size: 9.5, weight: hoveredRingID != nil ? .medium : .regular).monospacedDigit())
                        .foregroundStyle(hoveredRingID != nil ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    ringGauge(id: "cpu", label: "CPU", fraction: cpuFrac,
                              sub: cpu.map { "负载 \(formatter.fixed($0.loadAverage.one, decimals: 1))" } ?? "—",
                              tint: Design.Palette.loadTint(for: cpuFrac, base: Design.Palette.metric(.cpu)))
                    ringGauge(id: "mem", label: "内存", fraction: memFrac,
                              sub: mem.map { formatter.memory($0.usedBytes) } ?? "—",
                              tint: mem?.memoryPressure == .critical ? Design.Palette.critical
                                  : (mem?.memoryPressure == .warning ? Design.Palette.warning : Design.Palette.metric(.memory)))
                    ringGauge(id: "gpu", label: "GPU", fraction: gpuFrac,
                              sub: gpu?.vramAllocatedBytes.map { "分配 \(formatter.memory($0))" } ?? "Metal",
                              tint: Design.Palette.loadTint(for: gpuFrac, base: Design.Palette.metric(.gpu)))
                    ringGauge(id: "disk", label: "磁盘", fraction: diskFrac,
                              sub: rootVol.map { "余 \(formatter.storage($0.availableBytes))" } ?? "—",
                              tint: diskFrac >= 0.90 ? Design.Palette.critical : Design.Palette.metric(.disk))
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(width: 318)
            .frostedBentoCard(cornerRadius: 14, isInteractive: true)
        }
    }

    private func hwNode<Bar: View>(
        id: String,
        tag: String,
        pctText: String,
        headline: String,
        sub: String,
        tint: Color,
        @ViewBuilder bar: () -> Bar
    ) -> some View {
        let isHover = hoveredNodeID == id
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return VStack(alignment: .leading, spacing: 4.5) {
            HStack {
                Text(tag)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Design.Palette.tertiaryText)
                Spacer(minLength: 4)
                Text(pctText)
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(tint)
            }
            Text(headline)
                .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
            bar()
            Text(sub)
                .font(.system(size: 9.5, weight: .regular).monospacedDigit())
                .foregroundStyle(Design.Palette.secondaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 9.5)
        .padding(.vertical, 7.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(isHover ? tint.opacity(0.11) : Design.Palette.wellFill))
        .overlay(shape.strokeBorder(isHover ? tint.opacity(0.42) : Color.clear, lineWidth: 0.75))
        .onHover { hovering in
            hoveredNodeID = hovering ? id : (hoveredNodeID == id ? nil : hoveredNodeID)
        }
    }

    private var hwBusConnector: some View {
        ZStack {
            Rectangle()
                .fill(Design.Palette.primaryText.opacity(0.10))
                .frame(height: 1)
            Circle()
                .fill(Design.Palette.tertiaryText.opacity(0.55))
                .frame(width: 3.5, height: 3.5)
        }
        .frame(width: 14)
    }

    private func dualRatioBar(firstFrac: Double, firstTint: Color, secondFrac: Double, secondTint: Color) -> some View {
        let dark = colorScheme == .dark
        return GeometryReader { proxy in
            let w = max(proxy.size.width - 2, 1)
            HStack(spacing: 2) {
                Capsule()
                    .fill(firstTint.opacity(dark ? 0.44 : 0.36))
                    .overlay(Capsule().strokeBorder(firstTint.opacity(0.65), lineWidth: 0.5))
                    .frame(width: max(w * firstFrac, 6))
                Capsule()
                    .fill(secondTint.opacity(dark ? 0.44 : 0.36))
                    .overlay(Capsule().strokeBorder(secondTint.opacity(0.65), lineWidth: 0.5))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 5.5)
    }

    private func ringGauge(id: String, label: String, fraction: Double, sub: String, tint: Color) -> some View {
        let clamped = min(max(fraction, 0), 1)
        let isHover = hoveredRingID == id
        let dark = colorScheme == .dark

        return VStack(spacing: 3.5) {
            ZStack {
                Circle()
                    .stroke(Design.Palette.track.opacity(0.75), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: max(clamped, 0.02))
                    .stroke(tint.opacity(dark ? 0.84 : 0.80),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(formatter.percent(clamped))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(isHover ? tint : Design.Palette.primaryText)
                    Text(label)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }
            .frame(width: 54, height: 54)

            Text(sub)
                .font(.system(size: 9, weight: .regular).monospacedDigit())
                .foregroundStyle(isHover ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHover ? Design.Palette.wellHoverFill : Color.clear)
        )
        .onHover { hovering in
            hoveredRingID = hovering ? id : (hoveredRingID == id ? nil : hoveredRingID)
        }
    }

    private func hwHoverReadout(cpu: CPUSnapshot?, mem: MemorySnapshot?, gpu: GPUDevice?,
                                disk: DiskSnapshot?, rootVol: VolumeInfo?,
                                pCount: Int, eCount: Int) -> String {
        switch hoveredNodeID {
        case "cpu":
            let busy = cpu.map { formatter.percent($0.total.busy) } ?? "—"
            let load = cpu.map { formatter.fixed($0.loadAverage.one, decimals: 1) } ?? "—"
            return "CPU \(pCount)P+\(eCount)E · 占用 \(busy) · 负载 \(load)"
        case "mem":
            guard let mem else { return "统一内存" }
            return "统一内存 \(formatter.memory(mem.usedBytes)) / \(formatter.memory(mem.totalBytes)) · 压力\(mem.memoryPressure.label)"
        case "gpu":
            let alloc = gpu?.vramAllocatedBytes.map { formatter.memory($0) } ?? "—"
            let used = gpu?.vramUsedBytes.map { formatter.memory($0) } ?? "—"
            let limit = gpu?.vramTotalBytes.map { formatter.memory($0) } ?? "—"
            return "Metal 分配 \(alloc) · 活跃 \(used) / 上限 \(limit)"
        case "disk":
            let avail = rootVol.map { formatter.storage($0.availableBytes) } ?? "—"
            let r = disk.map { formatter.diskRate($0.readBytesPerSecond, compact: true) } ?? "—"
            let w = disk.map { formatter.diskRate($0.writeBytesPerSecond, compact: true) } ?? "—"
            return "可用 \(avail) · 读 \(r) · 写 \(w)"
        default:
            return "悬停模块查看实时规格"
        }
    }

    private func ringHoverReadout(cpu: CPUSnapshot?, mem: MemorySnapshot?, gpu: GPUDevice?, rootVol: VolumeInfo?) -> String {
        switch hoveredRingID {
        case "cpu":
            let p = cpu?.performanceBusy.map { formatter.percent($0) } ?? "—"
            let e = cpu?.efficiencyBusy.map { formatter.percent($0) } ?? "—"
            return "P核 \(p) · E核 \(e)"
        case "mem":
            return mem.map { "可用 \(formatter.memory($0.freeBytes + $0.cachedBytes)) · \($0.memoryPressure.label)" } ?? "—"
        case "gpu":
            return gpu?.vramUsedBytes.map { "活跃显存 \(formatter.memory($0))" } ?? "Metal GPU"
        case "disk":
            return rootVol.map { "已用 \(formatter.storage($0.usedBytes)) / \(formatter.storage($0.totalBytes))" } ?? "—"
        default:
            return "悬停查看明细"
        }
    }
}

// MARK: - Row 2 Left: CPU 30-Core Thermal Matrix Card

private struct DashboardCPUCard: View {
    let engine: MetricsEngine
    let settings: SettingsStore

    @State private var range: HistoryRange?
    @Environment(\.metricFormatter) private var formatter

    var body: some View {
        let cpu = engine.cpu.value
        let busy = cpu?.total.busy ?? 0
        let user = cpu.map { max(0, min(1, $0.total.user + $0.total.nice)) } ?? 0
        let sys = cpu.map { max(0, min(1 - user, $0.total.system)) } ?? 0
        let pTint = Design.Palette.metric(.cpu)
        let eTint = Design.Palette.efficiencyCore
        let activeTint = Design.Palette.loadTint(for: busy, base: pTint)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                dashboardCardTitle("处理器 CPU · 每核热力矩阵", tint: activeTint)
                Spacer(minLength: 6)
                if let cpu {
                    Text("负载 \([cpu.loadAverage.one, cpu.loadAverage.five, cpu.loadAverage.fifteen].map { formatter.fixed($0, decimals: 1) }.joined(separator: " · ")) · \(formatter.count(cpu.threadCount)) 线程")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(cpu.map { formatter.percent($0.total.busy) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(busy >= 0.90 ? Design.Palette.critical : Design.Palette.primaryText)
                Text("用户 \(formatter.percent(user)) · 系统 \(formatter.percent(sys))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Design.Palette.secondaryText)
                Spacer(minLength: 4)
                Text("悬停单核看明细")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Design.Palette.tertiaryText)
            }

            if let cpu {
                let performance = clusterCores(cpu, .performance)
                let efficiency = clusterCores(cpu, .efficiency)
                if efficiency.isEmpty || performance.isEmpty {
                    if !cpu.perCore.isEmpty {
                        PanelCoreClusterSection(
                            title: "全部核心",
                            badge: "\(cpu.perCore.count) 核",
                            prefix: "C",
                            loads: cpu.perCore,
                            busy: cpu.total.busy,
                            tint: pTint
                        )
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        PanelCoreClusterSection(
                            title: "性能核 P",
                            badge: "\(performance.count)",
                            prefix: "P",
                            loads: performance,
                            busy: cpu.performanceBusy,
                            tint: pTint
                        )
                        PanelCoreClusterSection(
                            title: "能效核 E",
                            badge: "\(efficiency.count)",
                            prefix: "E",
                            loads: efficiency,
                            busy: cpu.efficiencyBusy,
                            tint: eTint
                        )
                    }
                }
            }

            if settings.settings.panel.showsHistoryChart, let series = PanelModule.cpu.historySeries {
                HistoryChart(series,
                             history: engine.history,
                             day: engine.dayHistory,
                             settings: settings.settings.charts,
                             tint: activeTint,
                             band: activeTint.opacity(0.20),
                             height: 58,
                             range: $range)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(cornerRadius: 14, isInteractive: true)
    }
}

// MARK: - Row 2 Right: Unified Memory Card

private struct DashboardMemoryCard: View {
    let engine: MetricsEngine
    let settings: SettingsStore

    @State private var range: HistoryRange?
    @State private var hoveredSeg: CompositionSegment?
    @Environment(\.metricFormatter) private var formatter

    var body: some View {
        let memory = engine.memory.value
        let baseTint = Design.Palette.metric(.memory)
        let pressureTint: Color = {
            guard let level = memory?.memoryPressure else { return baseTint }
            switch level {
            case .normal: return baseTint
            case .warning: return Design.Palette.warning
            case .critical: return Design.Palette.critical
            }
        }()
        let segments = memory.map(CompositionSegment.memory) ?? []
        let gpuAlloc = engine.gpu.value?.primary?.vramAllocatedBytes

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                dashboardCardTitle("统一内存 · 五段分布", tint: pressureTint)
                Spacer(minLength: 6)
                if let gpuAlloc, gpuAlloc >= 256 * 1024 * 1024 {
                    Text("含 GPU \(formatter.memory(gpuAlloc))")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Design.Palette.metric(.gpu))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Design.Palette.metric(.gpu).opacity(0.14)))
                }
                if let memory {
                    Text("压力 \(memory.memoryPressure.label) · 交换 \(formatter.memory(memory.swapUsedBytes))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(memory.map { formatter.memory($0.usedBytes) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(memory?.memoryPressure == .critical ? Design.Palette.critical : Design.Palette.primaryText)
                if let memory {
                    Text(formatter.percent(memory.usedFraction))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(pressureTint)
                    Text("/ \(formatter.memory(memory.totalBytes))")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                    Spacer(minLength: 4)
                    Text("可用 \(formatter.memory(memory.freeBytes + memory.cachedBytes))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }

            if let memory {
                VStack(alignment: .leading, spacing: 6) {
                    StackedCompositionBar(segments,
                                          format: .memoryBytes,
                                          title: "内存分布",
                                          barHeight: 15,
                                          showsLegend: false,
                                          hoveredSegment: $hoveredSeg)

                    memoryHoverReadout(memory: memory)

                    HStack(spacing: 6) {
                        ForEach(segments.prefix(4)) { seg in
                            let isHover = hoveredSeg?.id == seg.id
                            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 5) {
                                    translucentDot(seg.tint)
                                    Text(seg.label)
                                        .font(.system(size: 9.5, weight: isHover ? .semibold : .regular))
                                        .foregroundStyle(isHover ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                                }
                                Text(formatter.memory(UInt64(seg.value)))
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(isHover ? seg.tint : Design.Palette.primaryText)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(shape.fill(isHover ? seg.tint.opacity(0.12) : Design.Palette.wellFill))
                            .overlay(shape.strokeBorder(isHover ? seg.tint.opacity(0.45) : Color.clear, lineWidth: 0.75))
                            .onHover { hovering in
                                hoveredSeg = hovering ? seg : (hoveredSeg?.id == seg.id ? nil : hoveredSeg)
                            }
                        }
                    }
                }
            }

            if settings.settings.panel.showsHistoryChart, let series = PanelModule.memory.historySeries {
                HistoryChart(series,
                             history: engine.history,
                             day: engine.dayHistory,
                             settings: settings.settings.charts,
                             tint: pressureTint,
                             band: pressureTint.opacity(0.20),
                             height: 76,
                             range: $range)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(cornerRadius: 14, isInteractive: true)
    }

    @ViewBuilder
    private func memoryHoverReadout(memory: MemorySnapshot) -> some View {
        let total = max(Double(memory.totalBytes), 1)
        if let seg = hoveredSeg {
            let pct = formatter.percent(seg.value / total)
            let extra = segmentHint(for: seg)
            HStack(spacing: 5) {
                translucentDot(seg.isRemainder ? Design.Palette.secondaryText : seg.tint)
                Text("\(seg.label) \(formatter.memory(UInt64(seg.value))) (\(pct))")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(seg.isRemainder ? Design.Palette.primaryText : seg.tint)
                if let extra {
                    Text("· \(extra)")
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 16)
        } else {
            Text("悬停彩条或下方分项查看精准占比与最高占用应用")
                .font(.system(size: 10))
                .foregroundStyle(Design.Palette.tertiaryText)
                .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
        }
    }

    private func segmentHint(for seg: CompositionSegment) -> String? {
        switch seg.id {
        case "app":
            var parts: [String] = []
            if let gpuAlloc = engine.gpu.value?.primary?.vramAllocatedBytes, gpuAlloc >= 256 * 1024 * 1024 {
                parts.append("含 GPU Metal \(formatter.memory(gpuAlloc))")
            }
            if let procs = engine.processes.value?.processes,
               let top = ProcessInspector.group(procs).max(by: { $0.totalMemoryBytes < $1.totalMemoryBytes }) {
                parts.append("最高 \(top.name) \(formatter.memory(top.totalMemoryBytes))")
            }
            return parts.isEmpty ? "活跃应用程序内存" : parts.joined(separator: " · ")
        case "wired": return "内核与 Metal 驱动锁定页"
        case "compressed": return "已压缩内存页"
        case "cached": return "文件缓存（可随时回收）"
        case "free": return "立即可用物理内存"
        default: return nil
        }
    }
}

// MARK: - Row 3 Col 1: GPU & Metal VRAM Card

private struct DashboardGPUCard: View {
    let engine: MetricsEngine
    let settings: SettingsStore

    @State private var range: HistoryRange?
    @Environment(\.metricFormatter) private var formatter

    var body: some View {
        let gpu = engine.gpu.value?.primary
        let util = gpu?.utilization ?? 0
        let baseTint = Design.Palette.metric(.gpu)
        let activeTint = Design.Palette.loadTint(for: util, base: baseTint)
        let gpuTemp = engine.thermal.value?.gpuCelsius.map { formatter.temperature($0) }
        let localLLM = engine.processes.value.flatMap { ProcessInspector.detectLocalLLM(in: $0.processes) }

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                dashboardCardTitle("显卡 GPU & Metal", tint: activeTint)
                if let localLLM {
                    Text("\(localLLM.name) · \(formatter.memory(localLLM.memoryBytes))")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(baseTint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(baseTint.opacity(0.15)))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text([gpu?.coreCount.map { "\($0) 核" }, gpuTemp].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(Design.Palette.tertiaryText)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(gpu?.utilization.map { formatter.percent($0) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(util >= 0.90 ? Design.Palette.critical : Design.Palette.primaryText)
                if let r = gpu?.rendererUtilization, let t = gpu?.tilerUtilization {
                    Text("渲染 \(formatter.percent(r)) · 平铺 \(formatter.percent(t))")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(Design.Palette.secondaryText)
                }
            }

            if let gpu, let total = gpu.vramTotalBytes, total > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    if let alloc = gpu.vramAllocatedBytes {
                        meterBarRow(
                            title: "Metal 显存分配（含模型权重）",
                            value: "\(formatter.memory(alloc)) / \(formatter.memory(total))",
                            fraction: min(Double(alloc) / Double(total), 1),
                            tint: baseTint
                        )
                    }
                    if let used = gpu.vramUsedBytes {
                        meterBarRow(
                            title: "GPU 活跃工作集",
                            value: "\(formatter.memory(used)) / \(formatter.memory(total))",
                            fraction: min(Double(used) / Double(total), 1),
                            tint: Design.Palette.efficiencyCore
                        )
                    }
                }
            }

            if settings.settings.panel.showsHistoryChart,
               gpu?.utilization != nil,
               let series = PanelModule.gpu.historySeries {
                HistoryChart(series,
                             history: engine.history,
                             day: engine.dayHistory,
                             settings: settings.settings.charts,
                             tint: activeTint,
                             band: activeTint.opacity(0.20),
                             height: 58,
                             range: $range)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(cornerRadius: 14, isInteractive: true)
    }

    private func meterBarRow(title: String, value: String, fraction: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(value)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
            }
            CapacityBar(fraction: fraction, tint: tint, height: 7)
        }
    }
}

// MARK: - Row 3 Col 2: Visual Disk Storage & Dual-Direction Mirror Waveform Card

private struct DashboardDiskCard: View {
    let engine: MetricsEngine
    let settings: SettingsStore

    @State private var range: HistoryRange?
    @State private var hoveredSeg: CompositionSegment?
    @Environment(\.metricFormatter) private var formatter

    var body: some View {
        let disk = engine.disk.value
        let rootVol = disk?.rootVolume ?? disk?.volumes.first
        let extraVol = disk?.volumes.first(where: { $0.id != rootVol?.id })
        let diskTint = Design.Palette.metric(.disk)
        let purgeTint = Design.Palette.metric(.network)
        let writeTint = Design.Palette.diskWrite
        let usedFrac = rootVol?.usedFraction ?? 0
        let activeTint: Color = usedFrac >= 0.92 ? Design.Palette.critical
            : (usedFrac >= 0.84 ? Design.Palette.warning : diskTint)
        let segments = rootVol.map(CompositionSegment.disk) ?? []

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                dashboardCardTitle("磁盘存储 & 双向读写波", tint: activeTint)
                Spacer(minLength: 4)
                Text([rootVol?.name, rootVol?.fileSystem].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .lineLimit(1)
            }

            HStack(alignment: .center, spacing: 11) {
                // Translucent Concentric Disk Ring Gauge
                ZStack {
                    Circle()
                        .stroke(Design.Palette.track.opacity(0.75), lineWidth: 5.5)
                    if let rootVol, rootVol.totalBytes > 0 {
                        let purgeable = min(rootVol.purgeableBytes, rootVol.usedBytes)
                        let activeFrac = Double(rootVol.usedBytes - purgeable) / Double(rootVol.totalBytes)
                        let totalFrac = min(max(usedFrac, 0), 1)
                        Circle()
                            .trim(from: 0, to: totalFrac)
                            .stroke(purgeTint.opacity(0.50), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Circle()
                            .trim(from: 0, to: max(activeFrac, 0.02))
                            .stroke(activeTint.opacity(0.82), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    VStack(spacing: 0) {
                        Text(formatter.percent(usedFrac))
                            .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                        Text("已用")
                            .font(.system(size: 8))
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(rootVol.map { "可用 \(formatter.storage($0.availableBytes))" } ?? MetricFormatter.unavailable)
                            .font(.system(size: 16.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                        if let total = rootVol?.totalBytes {
                            Text("/ \(formatter.storage(total))")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                        }
                    }

                    diskHoverLine(volume: rootVol, extraVolume: extraVol)

                    if let disk {
                        HStack(spacing: 10) {
                            Text("▲ 读 \(formatter.diskRate(disk.readBytesPerSecond, compact: true))")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(diskTint)
                            Text("▼ 写 \(formatter.diskRate(disk.writeBytesPerSecond, compact: true))")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(writeTint)
                        }
                    }
                }
            }

            if rootVol != nil {
                StackedCompositionBar(segments,
                                      format: .storageBytes,
                                      title: "磁盘容量分布",
                                      barHeight: 11,
                                      showsLegend: false,
                                      hoveredSegment: $hoveredSeg)
            }

            if settings.settings.panel.showsHistoryChart {
                DiskMirrorChart(history: engine.history,
                                day: engine.dayHistory,
                                height: 58,
                                range: $range)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(cornerRadius: 14, isInteractive: true)
    }

    @ViewBuilder
    private func diskHoverLine(volume: VolumeInfo?, extraVolume: VolumeInfo?) -> some View {
        if let seg = hoveredSeg, let volume {
            let pct = formatter.percent(seg.value / max(Double(volume.totalBytes), 1))
            Text("\(seg.label) \(formatter.storage(UInt64(seg.value))) (\(pct))")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(seg.isRemainder ? Design.Palette.primaryText : seg.tint)
                .lineLimit(1)
        } else if let volume {
            let extra = extraVolume.map { " · \($0.name) 余 \(formatter.storage($0.availableBytes))" } ?? ""
            Text("已用 \(formatter.storage(volume.usedBytes)) · 可清除 \(formatter.storage(volume.purgeableBytes))\(extra)")
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(Design.Palette.tertiaryText)
                .lineLimit(1)
        }
    }
}

// MARK: - Row 3 Col 3: Power, Tariff & Borderless Frosted Sensors Card

private struct DashboardPowerSensorsCard: View {
    let engine: MetricsEngine
    let settings: SettingsStore

    @State private var hoveredSensorID: String?
    @State private var showTariffPopover = false
    @State private var customCurrency = ""
    @State private var customRate = ""
    @Environment(\.metricFormatter) private var formatter

    var body: some View {
        let powerTint = Design.Palette.metric(.power)
        let general = settings.settings.general
        let watts = engine.power.value?.systemWatts
        let dayAvg = averageDaySystemWatts()
        let thermal = engine.thermal.value
        let net = engine.network.value

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                dashboardCardTitle("整机功耗 · 电费 · 传感", tint: powerTint)
                Spacer(minLength: 4)
                Button {
                    customCurrency = general.electricityCurrencySymbol
                    customRate = String(format: "%.4f", general.electricityRatePerKWh)
                    showTariffPopover.toggle()
                } label: {
                    Text(general.formattedTariffRate)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(Design.Palette.metric(.cpu))
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("点击切换电价预设或自定义单价")
                .popover(isPresented: $showTariffPopover, arrowEdge: .bottom) {
                    tariffPopover
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(watts.map { formatter.watts($0) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Design.Palette.primaryText)
                if let watts {
                    Text("\(general.formattedEnergyCost(watts: watts, hours: 24))/天")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(powerTint)
                }
                Spacer(minLength: 4)
                if let basis = dayAvg ?? watts {
                    Text("月估 \(general.formattedEnergyCost(watts: basis, hours: 24 * 30))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                      spacing: 6) {
                sensorWell(id: "temp", label: "芯片温度",
                           value: thermal?.cpuCelsius.map { formatter.temperature($0) } ?? (thermal?.pressure.label ?? "—"),
                           sub: thermal?.gpuCelsius.map { "GPU \(formatter.temperature($0)) · \(thermal?.pressure.label ?? "")" } ?? (thermal?.pressure.label ?? ""),
                           subTint: Design.Palette.tertiaryText)
                sensorWell(id: "fan", label: "散热风扇",
                           value: thermal?.fans.first.map { formatter.rpm($0.currentRPM) } ?? "静音待机",
                           sub: thermal?.fans.first?.loadFraction.map { "\(formatter.percent($0)) 静音运转" } ?? "自动温控",
                           subTint: Design.Palette.tertiaryText)
                sensorWell(id: "net", label: "实时网速",
                           value: net.map { "↓ \(formatter.menuBarNetworkRate($0.downloadBytesPerSecond, compact: true))" } ?? "—",
                           sub: net.map { "↑ \(formatter.menuBarNetworkRate($0.uploadBytesPerSecond, compact: true))" } ?? "",
                           subTint: Design.Palette.tertiaryText)
                sensorWell(id: "ip", label: net?.isVPNActive == true ? "VPN · 局域网" : "局域网",
                           value: net?.localIPv4 ?? net?.primaryInterfaceName ?? "未连接",
                           sub: net?.isVPNActive == true ? "VPN 已连接" : (net?.connectionType.label ?? ""),
                           subTint: net?.isVPNActive == true ? Design.Palette.metric(.memory) : Design.Palette.tertiaryText)
            }

            Text(sensorHoverDetail(thermal: thermal, net: net))
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(hoveredSensorID != nil ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .lineLimit(1)
                .frame(height: 14, alignment: .leading)
        }
        .padding(13)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(cornerRadius: 14, isInteractive: true)
    }

    private func sensorWell(id: String, label: String, value: String, sub: String, subTint: Color) -> some View {
        let isHover = hoveredSensorID == id
        return VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Design.Palette.tertiaryText)
            Text(value.isEmpty ? MetricFormatter.unavailable : value)
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Text(sub.isEmpty ? " " : sub)
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(subTint)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHover ? Design.Palette.wellHoverFill : Design.Palette.wellFill)
        )
        .onHover { hovering in
            hoveredSensorID = hovering ? id : (hoveredSensorID == id ? nil : hoveredSensorID)
        }
    }

    private func sensorHoverDetail(thermal: ThermalSnapshot?, net: NetworkSnapshot?) -> String {
        switch hoveredSensorID {
        case "temp":
            let cpu = thermal?.cpuCelsius.map { "CPU \(formatter.temperature($0))" } ?? "CPU —"
            let gpu = thermal?.gpuCelsius.map { "GPU \(formatter.temperature($0))" } ?? ""
            return [cpu, gpu, "热压力\(thermal?.pressure.label ?? "正常")"].filter { !$0.isEmpty }.joined(separator: " · ")
        case "fan":
            if let f = thermal?.fans.first {
                let minR = f.minRPM.map { "\(Int($0))" } ?? "—"
                let maxR = f.maxRPM.map { "\(Int($0))" } ?? "—"
                return "\(f.name) \(formatter.rpm(f.currentRPM))（范围 \(minR)–\(maxR) RPM）"
            }
            return "无活跃风扇读数"
        case "net":
            if let net {
                return "本次开机累计 ↓ \(formatter.storage(net.totalDownloadBytes)) · ↑ \(formatter.storage(net.totalUploadBytes))"
            }
            return "网络未连接"
        case "ip":
            if let net {
                let iface = net.primaryInterfaceName ?? "—"
                return "主接口 \(iface) (\(net.connectionType.label)) · \(net.isVPNActive ? "VPN 隧道已开启" : "直连")"
            }
            return "无网络接口"
        default:
            return "悬停传感卡片查看完整读数"
        }
    }

    private func averageDaySystemWatts() -> Double? {
        let series = engine.dayHistory.series(.systemWatts)
        var sum = 0.0
        var count = 0
        for idx in series.counts.indices where series.counts[idx] > 0 {
            sum += Double(series.averages[idx])
            count += 1
        }
        guard count > 0 else { return nil }
        return sum / Double(count)
    }

    private var tariffPopover: some View {
        let general = settings.settings.general
        return VStack(alignment: .leading, spacing: 8) {
            Text("调整电费单价")
                .font(.system(size: 12, weight: .semibold))
            ForEach(ElectricityTariffPreset.all) { preset in
                let isMatch = abs(general.electricityRatePerKWh - preset.ratePerKWh) < 0.0005
                    && general.electricityCurrencySymbol == preset.currencySymbol
                Button {
                    settings.update {
                        $0.general.electricityRatePerKWh = preset.ratePerKWh
                        $0.general.electricityCurrencySymbol = preset.currencySymbol
                    }
                    customCurrency = preset.currencySymbol
                    customRate = String(format: "%.4f", preset.ratePerKWh)
                } label: {
                    HStack {
                        Text(preset.name)
                            .font(.system(size: 11, weight: isMatch ? .semibold : .regular))
                        Spacer()
                        Text("\(preset.currencySymbol)\(String(format: preset.ratePerKWh >= 10 ? "%.1f" : "%.4f", preset.ratePerKWh))/kWh")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(isMatch ? Design.Palette.metric(.power) : Design.Palette.secondaryText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isMatch ? Design.Palette.metric(.power).opacity(0.18) : Design.Palette.wellFill)
                    )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
            Divider()
            HStack(spacing: 6) {
                TextField("S$", text: $customCurrency)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 48)
                TextField("0.3116", text: $customRate)
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                    .frame(width: 78)
                Button("应用") {
                    if let parsed = Double(customRate.trimmingCharacters(in: .whitespaces)),
                       parsed >= 0, parsed <= 1000 {
                        let sym = customCurrency.trimmingCharacters(in: .whitespaces)
                        settings.update {
                            $0.general.electricityRatePerKWh = parsed
                            if !sym.isEmpty { $0.general.electricityCurrencySymbol = String(sym.prefix(6)) }
                        }
                        showTariffPopover = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 248)
    }
}

// MARK: - Row 4: Searchable 3-Column Process Workbench (Grouped ONCE per render)

private struct DashboardProcessWorkbench: View {
    let engine: MetricsEngine

    @State private var groupByApp = false
    @State private var showExpanded = false
    @State private var searchQuery = ""
    @State private var hoveredPID: Int32?
    @State private var hoveredGroupID: String?
    @State private var inspectedTarget: ProcessInspectionTarget?

    @Environment(\.metricFormatter) private var formatter
    @Environment(\.colorScheme) private var colorScheme

    private var limit: Int { showExpanded ? 12 : 5 }

    var body: some View {
        let snapshot = engine.processes.value
        // Compute app grouping ONCE per render rather than 3x across columns
        let allGroups: [ProcessAppGroup] = (groupByApp && snapshot != nil)
            ? ProcessInspector.group(snapshot!.processes) : []

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("进程中心")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Design.Palette.primaryText)
                if let snapshot {
                    Text("\(formatter.count(snapshot.totalProcessCount)) 进程 · 悬停三列联动 · 点击体检")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                    TextField("搜索进程 / PID…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5))
                        .frame(width: 136)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Design.Palette.tertiaryText)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Design.Palette.wellFill))

                Button {
                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                        showExpanded.toggle()
                    }
                } label: {
                    Text(showExpanded ? "Top 12" : "Top 5")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(showExpanded ? Design.Palette.primaryText : Design.Palette.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(showExpanded ? Design.Palette.wellHoverFill : Design.Palette.wellFill)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()

                HStack(spacing: 2) {
                    segPill("按进程", active: !groupByApp) {
                        groupByApp = false
                        inspectedTarget = nil
                    }
                    segPill("按应用", active: groupByApp) {
                        groupByApp = true
                        inspectedTarget = nil
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Design.Palette.wellFill))
            }

            HStack(alignment: .top, spacing: 11) {
                processColumn(title: "最耗 CPU", tint: Design.Palette.metric(.cpu), sortKey: .cpu,
                              empty: "当前无高负载进程", snapshot: snapshot, allGroups: allGroups)
                processColumn(title: "最耗内存", tint: Design.Palette.metric(.memory), sortKey: .memory,
                              empty: "暂无内存排行", snapshot: snapshot, allGroups: allGroups)
                processColumn(title: "最耗 GPU / Metal", tint: Design.Palette.metric(.gpu), sortKey: .gpu,
                              empty: "当前无活跃 Metal 进程", snapshot: snapshot, allGroups: allGroups)
            }
            .fixedSize(horizontal: false, vertical: true)

            if let inspectedTarget {
                ProcessInspectorCard(
                    target: inspectedTarget,
                    snapshot: snapshot,
                    onSelectChild: { child, groupID, sortKey in
                        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                            self.inspectedTarget = .process(pid: child.pid, fallback: child,
                                                            returnToGroupID: groupID, sortKey: sortKey)
                        }
                    },
                    onBackToGroup: { groupID, sortKey in
                        guard let snapshot,
                              let group = ProcessInspector.group(snapshot.processes).first(where: { $0.id == groupID }) else {
                            self.inspectedTarget = nil
                            return
                        }
                        self.inspectedTarget = .group(id: groupID, fallback: group, sortKey: sortKey)
                    },
                    onClose: {
                        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                            self.inspectedTarget = nil
                        }
                    }
                )
                .transition(.opacity)
            }
        }
    }

    private func segPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        let dark = colorScheme == .dark
        return Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(active ? (dark ? Color.white.opacity(0.11) : Color.white.opacity(0.80)) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    private func processColumn(title: String, tint: Color, sortKey: ProcessSortKey, empty: String,
                               snapshot: ProcessSnapshot?, allGroups: [ProcessAppGroup]) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            dashboardCardTitle(title, tint: tint)

            if let snapshot {
                if groupByApp {
                    let ranked = rankGroups(allGroups, by: sortKey)
                    let maxVal = max(ranked.first.map { groupMetric($0, by: sortKey) } ?? 0, 0.001)
                    if ranked.isEmpty {
                        Text(empty)
                            .font(Design.Text.caption)
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .frame(maxWidth: .infinity, minHeight: 112, alignment: .center)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(ranked) { group in
                                let share = min(max(groupMetric(group, by: sortKey) / maxVal, 0), 1)
                                groupRow(group, sortKey: sortKey, accent: tint, share: share)
                            }
                        }
                    }
                } else {
                    let ranked = rankProcesses(snapshot.processes, by: sortKey)
                    let maxVal = max(ranked.first.map { procMetric($0, by: sortKey) } ?? 0, 0.001)
                    if ranked.isEmpty {
                        Text(empty)
                            .font(Design.Text.caption)
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .frame(maxWidth: .infinity, minHeight: 112, alignment: .center)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(ranked) { proc in
                                let share = min(max(procMetric(proc, by: sortKey) / maxVal, 0), 1)
                                processRow(proc, sortKey: sortKey, accent: tint, share: share)
                            }
                        }
                    }
                }
            } else {
                Text("正在初始化进程列表…")
                    .font(Design.Text.caption)
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .center)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(cornerRadius: 13, isInteractive: true)
    }

    private func processRow(_ process: ProcessRow, sortKey: ProcessSortKey, accent: Color, share: Double) -> some View {
        let groupID = ProcessInspector.appGroupKey(for: process)
        let isExact = hoveredPID == process.pid
        let isFamily = !isExact && hoveredGroupID == groupID
        let isSelected: Bool = {
            if case .process(let pid, _, _, _) = inspectedTarget { return pid == process.pid }
            return false
        }()
        let isIdleMetal = sortKey == .gpu && (process.gpuPercent ?? 0) < 0.05 && process.hasGPUContext
        let valueText: String = {
            switch sortKey {
            case .cpu, .name, .pid: return formatter.unclampedPercent(process.cpuPercent)
            case .memory: return formatter.memory(process.memoryBytes)
            case .gpu:
                if let pct = process.gpuPercent, pct >= 0.05 { return formatter.unclampedPercent(pct) }
                if process.hasGPUContext && process.memoryBytes > 0 { return "常驻 \(formatter.memory(process.memoryBytes))" }
                return MetricFormatter.unavailable
            default: return MetricFormatter.unavailable
            }
        }()

        return Button {
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                inspectedTarget = isSelected ? nil : .process(pid: process.pid, fallback: process,
                                                              returnToGroupID: nil, sortKey: sortKey)
            }
        } label: {
            HStack(spacing: 6) {
                rowIcon(process)
                Text(process.name)
                    .font(.system(size: 11, weight: (isExact || isSelected) ? .semibold : .regular))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isExact || isSelected ? accent : (isIdleMetal ? Design.Palette.tertiaryText : Design.Palette.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isExact || isSelected ? accent.opacity(0.14) : (isFamily ? Design.Palette.wellHoverFill : Color.clear))
                    if share > 0.02 && !isIdleMetal {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [accent.opacity(isExact || isSelected ? 0.26 : 0.14),
                                             accent.opacity(isExact || isSelected ? 0.08 : 0.03)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                        }
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .onHover { hovering in
            if hovering {
                hoveredPID = process.pid
                hoveredGroupID = groupID
            } else if hoveredPID == process.pid {
                hoveredPID = nil
                hoveredGroupID = nil
            }
        }
    }

    private func groupRow(_ group: ProcessAppGroup, sortKey: ProcessSortKey, accent: Color, share: Double) -> some View {
        let isHover = hoveredGroupID == group.id
        let isSelected: Bool = {
            if case .group(let id, _, _) = inspectedTarget { return id == group.id }
            return false
        }()
        let isIdleMetal = sortKey == .gpu && group.totalGPUPercent < 0.05 && group.hasGPUContext
        let valueText: String = {
            switch sortKey {
            case .cpu, .name, .pid: return formatter.unclampedPercent(group.totalCPUPercent)
            case .memory: return formatter.memory(group.totalMemoryBytes)
            case .gpu:
                if group.totalGPUPercent >= 0.05 { return formatter.unclampedPercent(group.totalGPUPercent) }
                if group.hasGPUContext && group.totalMemoryBytes > 0 { return "常驻 \(formatter.memory(group.totalMemoryBytes))" }
                return MetricFormatter.unavailable
            default: return MetricFormatter.unavailable
            }
        }()

        return Button {
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                inspectedTarget = isSelected ? nil : .group(id: group.id, fallback: group, sortKey: sortKey)
            }
        } label: {
            HStack(spacing: 6) {
                rowIcon(group.representative)
                Text(group.name)
                    .font(.system(size: 11, weight: (isHover || isSelected) ? .semibold : .regular))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if group.processes.count > 1 {
                    Text("×\(group.processes.count)")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .fixedSize()
                }
                Spacer(minLength: 6)
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isHover || isSelected ? accent : (isIdleMetal ? Design.Palette.tertiaryText : Design.Palette.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHover || isSelected ? accent.opacity(0.14) : Color.clear)
                    if share > 0.02 && !isIdleMetal {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [accent.opacity(isHover || isSelected ? 0.26 : 0.14),
                                             accent.opacity(isHover || isSelected ? 0.08 : 0.03)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                        }
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .onHover { hovering in
            if hovering {
                hoveredGroupID = group.id
                hoveredPID = nil
            } else if hoveredGroupID == group.id {
                hoveredGroupID = nil
            }
        }
    }

    @ViewBuilder
    private func rowIcon(_ process: ProcessRow) -> some View {
        switch PanelAppIcon.icon(for: process) {
        case .bundle(let image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 13.5, height: 13.5)
        case .executable:
            Image(systemName: "gearshape.fill")
                .font(.system(size: 10))
                .foregroundStyle(Design.Palette.tertiaryText)
                .frame(width: 13.5, height: 13.5)
        }
    }

    private func matchesSearch(_ name: String, pid: Int32? = nil) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if name.lowercased().contains(q) { return true }
        if let pid, String(pid).contains(q) { return true }
        return false
    }

    private func rankProcesses(_ rows: [ProcessRow], by sortKey: ProcessSortKey) -> [ProcessRow] {
        let base = rows.filter { matchesSearch($0.name, pid: $0.pid) }
        if sortKey == .gpu {
            let active = base.filter { ($0.gpuPercent ?? 0) >= 0.05 }.sorted { ($0.gpuPercent ?? 0) > ($1.gpuPercent ?? 0) }
            if active.count >= limit { return Array(active.prefix(limit)) }
            let ids = Set(active.map(\.pid))
            let resident = base.filter { !ids.contains($0.pid) && $0.hasGPUContext && $0.memoryBytes >= 64 * 1024 * 1024 }
                .sorted { $0.memoryBytes > $1.memoryBytes }
            return Array((active + resident).prefix(limit))
        }
        let sorted = base.sorted { a, b in
            switch sortKey {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.memoryBytes > b.memoryBytes
            default: return a.cpuPercent > b.cpuPercent
            }
        }
        return Array(sorted.filter { sortKey == .memory ? $0.memoryBytes > 0 : true }.prefix(limit))
    }

    private func rankGroups(_ groups: [ProcessAppGroup], by sortKey: ProcessSortKey) -> [ProcessAppGroup] {
        let base = groups.filter { matchesSearch($0.name) }
        if sortKey == .gpu {
            let active = base.filter { $0.totalGPUPercent >= 0.05 }.sorted { $0.totalGPUPercent > $1.totalGPUPercent }
            if active.count >= limit { return Array(active.prefix(limit)) }
            let ids = Set(active.map(\.id))
            let resident = base.filter { !ids.contains($0.id) && $0.hasGPUContext && $0.totalMemoryBytes >= 64 * 1024 * 1024 }
                .sorted { $0.totalMemoryBytes > $1.totalMemoryBytes }
            return Array((active + resident).prefix(limit))
        }
        let sorted = base.sorted { a, b in
            switch sortKey {
            case .cpu: return a.totalCPUPercent > b.totalCPUPercent
            case .memory: return a.totalMemoryBytes > b.totalMemoryBytes
            default: return a.totalCPUPercent > b.totalCPUPercent
            }
        }
        return Array(sorted.filter { sortKey == .memory ? $0.totalMemoryBytes > 0 : true }.prefix(limit))
    }

    private func procMetric(_ p: ProcessRow, by key: ProcessSortKey) -> Double {
        switch key {
        case .cpu: return p.cpuPercent
        case .memory: return Double(p.memoryBytes)
        case .gpu: return p.gpuPercent ?? 0
        default: return 0
        }
    }

    private func groupMetric(_ g: ProcessAppGroup, by key: ProcessSortKey) -> Double {
        switch key {
        case .cpu: return g.totalCPUPercent
        case .memory: return Double(g.totalMemoryBytes)
        case .gpu: return g.totalGPUPercent
        default: return 0
        }
    }
}

// MARK: - Shared Private Helpers

private func translucentDot(_ tint: Color) -> some View {
    Circle()
        .fill(tint.opacity(0.50))
        .overlay(Circle().strokeBorder(tint.opacity(0.88), lineWidth: 1))
        .frame(width: 7, height: 7)
}

private func dashboardCardTitle(_ title: String, tint: Color) -> some View {
    HStack(spacing: 6) {
        translucentDot(tint)
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Design.Palette.secondaryText)
    }
}

private func clusterCores(_ cpu: CPUSnapshot, _ kind: CoreKind) -> [CPULoad] {
    guard cpu.coreKinds.count == cpu.perCore.count else { return [] }
    return zip(cpu.perCore, cpu.coreKinds).compactMap { $0.1 == kind ? $0.0 : nil }
}
