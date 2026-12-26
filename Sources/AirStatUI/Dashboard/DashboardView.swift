import AppKit
import SwiftUI
import AirStatKit

/// Full-featured standalone macOS Frosted-Glass Bento Desktop Dashboard.
///
/// Displays all core hardware telemetry simultaneously (no accordion drawer toggling
/// needed): CPU with full per-core P/E matrix, Memory with live hoverable 5-segment
/// composition bar, GPU with dual Metal Allocated/Active VRAM bars, Power/Cost/Disk/
/// Thermal/Network hub, and a searchable 3-column interactive Process Workbench.
public struct DashboardView: View {
    let engine: MetricsEngine
    let settings: SettingsStore
    var windowState: DashboardWindowState?

    @State private var cpuRange: HistoryRange?
    @State private var memoryRange: HistoryRange?
    @State private var gpuRange: HistoryRange?

    @State private var hoveredMemSeg: CompositionSegment?
    @State private var groupByApp = false
    @State private var showExpandedProcesses = false
    @State private var searchQuery = ""
    @State private var hoveredPID: Int32?
    @State private var hoveredGroupID: String?
    @State private var inspectedTarget: ProcessInspectionTarget?
    @State private var showTariffPopover = false
    @State private var customCurrency = ""
    @State private var customRate = ""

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

    private var processLimit: Int {
        showExpandedProcesses ? 12 : 6
    }

    public var body: some View {
        ZStack {
            ambientMeshBackdrop

            VStack(spacing: 0) {
                titleBarStrip
                Divider().opacity(0.35)

                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        // Top 2x2 Rich Frosted Bento Grid
                        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                            GridRow {
                                cpuBentoCard
                                memoryBentoCard
                            }
                            GridRow {
                                gpuBentoCard
                                powerSystemBentoCard
                            }
                        }

                        // Bottom Full Interactive Process Workbench
                        processWorkbenchSection

                        if let inspectedTarget {
                            ProcessInspectorCard(
                                target: inspectedTarget,
                                snapshot: engine.processes.value,
                                onSelectChild: { child, groupID, sortKey in
                                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                                        self.inspectedTarget = .process(
                                            pid: child.pid,
                                            fallback: child,
                                            returnToGroupID: groupID,
                                            sortKey: sortKey
                                        )
                                    }
                                },
                                onBackToGroup: { groupID, sortKey in
                                    guard let snapshot = engine.processes.value,
                                          let group = ProcessInspector.group(snapshot.processes).first(where: { $0.id == groupID }) else {
                                        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                                            self.inspectedTarget = nil
                                        }
                                        return
                                    }
                                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                                        self.inspectedTarget = .group(id: groupID, fallback: group, sortKey: sortKey)
                                    }
                                },
                                onClose: {
                                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                                        self.inspectedTarget = nil
                                    }
                                }
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(14)
                }
                .scrollIndicators(.automatic)
            }
        }
        .environment(\.metricFormatter, formatter)
    }

    // MARK: - Ambient Frosted Backdrop

    private var ambientMeshBackdrop: some View {
        let dark = colorScheme == .dark
        return ZStack {
            Color(nsColor: dark ? NSColor(srgbRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.72)
                                : NSColor(srgbRed: 0.94, green: 0.96, blue: 0.99, alpha: 0.72))

            RadialGradient(
                colors: [Design.Palette.metric(.cpu).opacity(dark ? 0.16 : 0.09), .clear],
                center: UnitPoint(x: 0.14, y: 0.12),
                startRadius: 10,
                endRadius: 420
            )

            RadialGradient(
                colors: [Design.Palette.metric(.gpu).opacity(dark ? 0.14 : 0.08), .clear],
                center: UnitPoint(x: 0.86, y: 0.22),
                startRadius: 10,
                endRadius: 400
            )

            RadialGradient(
                colors: [Design.Palette.metric(.memory).opacity(dark ? 0.11 : 0.07), .clear],
                center: UnitPoint(x: 0.62, y: 0.88),
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Integrated Window Header Strip

    private var titleBarStrip: some View {
        let system = engine.system.value
        let chip = system.map { $0.chipName.isEmpty ? $0.modelName : $0.chipName } ?? "Mac"
        let memTotal = engine.memory.value.map { formatter.memory($0.totalBytes) }
        let gpuCores = engine.gpu.value?.primary?.coreCount.map { "\($0) 核 GPU" }

        return HStack(spacing: 10) {
            // Leave room for native macOS traffic lights when hosted in NSWindow
            if windowState != nil {
                Spacer().frame(width: 66)
            }

            HStack(spacing: 7) {
                Circle()
                    .fill(Design.Palette.metric(.memory))
                    .frame(width: 7, height: 7)
                    .shadow(color: Design.Palette.metric(.memory).opacity(0.6), radius: 3)
                Text("AirStats")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Design.Palette.primaryText)
                Text("·")
                    .foregroundStyle(Design.Palette.quaternaryText)
                Text([chip, memTotal.map { "\($0) 统一内存" }, gpuCores].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let uptime = system?.uptime {
                Text("已运行 \(formatter.uptime(uptime))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Design.Palette.track.opacity(0.6)))
            }

            if let windowState {
                Button {
                    windowState.togglePin?()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: windowState.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                        Text(windowState.isPinned ? "已置顶" : "置顶")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(windowState.isPinned ? Design.Palette.metric(.cpu) : Design.Palette.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(windowState.isPinned ? Design.Palette.metric(.cpu).opacity(0.18) : Design.Palette.track.opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(windowState.isPinned ? Design.Palette.metric(.cpu).opacity(0.45) : Design.Palette.cardBorder,
                                          lineWidth: Design.Space.hairline)
                    )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }

            Button {
                actions.openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Design.Palette.track.opacity(0.6))
                    )
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("打开设置")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Bento Card 1: CPU & Live Per-Core Matrix

    private var cpuBentoCard: some View {
        let cpu = engine.cpu.value
        let busy = cpu?.total.busy ?? 0
        let user = cpu.map { max(0, min(1, $0.total.user + $0.total.nice)) } ?? 0
        let sys = cpu.map { max(0, min(1 - user, $0.total.system)) } ?? 0
        let pTint = Design.Palette.metric(.cpu)
        let eTint = Design.Palette.efficiencyCore
        let activeTint = Design.Palette.loadTint(for: busy, base: pTint)

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    cardHeaderDot("处理器 CPU", tint: activeTint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(cpu.map { formatter.percent($0.total.busy) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(busy >= 0.88 ? Design.Palette.critical : Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        Text("用户 \(formatter.percent(user)) · 系统 \(formatter.percent(sys))")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.secondaryText)
                    }
                }
                Spacer(minLength: 8)
                if let cpu {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("负载 \([cpu.loadAverage.one, cpu.loadAverage.five, cpu.loadAverage.fifteen].map { formatter.fixed($0, decimals: 1) }.joined(separator: " · "))")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.secondaryText)
                        Text("\(formatter.count(cpu.threadCount)) 线程")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }
            }

            if let cpu {
                let performance = cores(cpu, of: .performance)
                let efficiency = cores(cpu, of: .efficiency)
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
                    VStack(alignment: .leading, spacing: 8) {
                        PanelCoreClusterSection(
                            title: "性能核 (P)",
                            badge: "\(performance.count) 核",
                            prefix: "P",
                            loads: performance,
                            busy: cpu.performanceBusy,
                            tint: pTint
                        )
                        PanelCoreClusterSection(
                            title: "能效核 (E)",
                            badge: "\(efficiency.count) 核",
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
                             height: 52,
                             range: $cpuRange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: activeTint, cornerRadius: 14, isInteractive: true)
    }

    // MARK: - Bento Card 2: Memory & Interactive 5-Segment Bar

    private var memoryBentoCard: some View {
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

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    cardHeaderDot("统一内存", tint: pressureTint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(memory.map { formatter.memory($0.usedBytes) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(memory?.memoryPressure == .critical ? Design.Palette.critical : Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        if let memory {
                            Text(formatter.percent(memory.usedFraction))
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(pressureTint)
                            Text("/ \(formatter.memory(memory.totalBytes))")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                        }
                    }
                }
                Spacer(minLength: 8)
                if let memory {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("压力 \(memory.memoryPressure.label)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(pressureTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(pressureTint.opacity(0.18)))
                        Text("交换 \(formatter.memory(memory.swapUsedBytes))")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }
            }

            if let memory {
                VStack(alignment: .leading, spacing: 7) {
                    StackedCompositionBar(segments,
                                          format: .memoryBytes,
                                          title: "内存分布",
                                          barHeight: 12,
                                          showsLegend: false,
                                          hoveredSegment: $hoveredMemSeg)
                        .pointingHandCursor()

                    memoryHoverReadout(memory: memory)

                    // 4 Interactive hover-linked memory segment mini-tiles
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                              spacing: 6) {
                        ForEach(segments.prefix(4)) { seg in
                            let isHover = hoveredMemSeg?.id == seg.id
                            HStack(spacing: 6) {
                                Circle().fill(seg.tint).frame(width: 6.5, height: 6.5)
                                Text(seg.label)
                                    .font(.system(size: 10.5, weight: isHover ? .semibold : .regular))
                                    .foregroundStyle(isHover ? Design.Palette.primaryText : Design.Palette.secondaryText)
                                Spacer(minLength: 4)
                                Text(formatter.memory(UInt64(seg.value)))
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(isHover ? seg.tint : Design.Palette.primaryText)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isHover ? seg.tint.opacity(0.18) : Design.Palette.track.opacity(0.45))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(isHover ? seg.tint.opacity(0.55) : Color.clear, lineWidth: 1)
                            )
                            .animation(Design.Motion.respectingAccessibility(Design.Motion.scrub), value: isHover)
                            .pointingHandCursor()
                            .onHover { hovering in
                                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.scrub)) {
                                    hoveredMemSeg = hovering ? seg : (hoveredMemSeg?.id == seg.id ? nil : hoveredMemSeg)
                                }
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
                             height: 52,
                             range: $memoryRange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: pressureTint, cornerRadius: 14, isInteractive: true)
    }

    @ViewBuilder
    private func memoryHoverReadout(memory: MemorySnapshot) -> some View {
        let total = max(Double(memory.totalBytes), 1)
        if let seg = hoveredMemSeg {
            let pct = formatter.percent(seg.value / total)
            let extra = memorySegmentHint(for: seg)
            HStack(spacing: 6) {
                Circle()
                    .fill(seg.isRemainder ? Design.Palette.secondaryText : seg.tint)
                    .frame(width: 6, height: 6)
                Text("\(seg.label) \(formatter.memory(UInt64(seg.value))) (\(pct))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(seg.isRemainder ? Design.Palette.primaryText : seg.tint)
                if let extra {
                    Text("· \(extra)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Design.Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 16)
            .transition(.opacity)
        } else {
            HStack(spacing: 6) {
                Text("悬停彩条或下方标签查看各段占比与最高占用进程")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Design.Palette.tertiaryText)
                Spacer(minLength: 0)
            }
            .frame(height: 16)
            .transition(.opacity)
        }
    }

    private func memorySegmentHint(for seg: CompositionSegment) -> String? {
        switch seg.id {
        case "app":
            if let procs = engine.processes.value?.processes,
               let topGroup = ProcessInspector.group(procs).max(by: { $0.totalMemoryBytes < $1.totalMemoryBytes }) {
                return "最高 \(topGroup.name) \(formatter.memory(topGroup.totalMemoryBytes))"
            }
            return "活跃应用程序内存"
        case "wired": return "内核与 Metal 锁定页（不可换出）"
        case "compressed": return "已压缩页面"
        case "cached": return "文件缓存（可随时回收）"
        case "free": return "立即可用物理内存"
        default: return nil
        }
    }

    // MARK: - Bento Card 3: GPU & Metal Unified VRAM

    private var gpuBentoCard: some View {
        let gpu = engine.gpu.value?.primary
        let util = gpu?.utilization ?? 0
        let baseTint = Design.Palette.metric(.gpu)
        let activeTint = Design.Palette.loadTint(for: util, base: baseTint)
        let gpuTemp = engine.thermal.value?.gpuCelsius.map { formatter.temperature($0) }

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    cardHeaderDot("显卡 GPU & Metal 显存", tint: activeTint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(gpu?.utilization.map { formatter.percent($0) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(util >= 0.88 ? Design.Palette.critical : Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        Text([gpu?.coreCount.map { "\($0) 核" }, gpuTemp].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.secondaryText)
                    }
                }
                Spacer(minLength: 8)
                if let total = gpu?.vramTotalBytes {
                    Text("Metal 上限 \(formatter.memory(total))")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(baseTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(baseTint.opacity(0.18)))
                }
            }

            if let gpu, let total = gpu.vramTotalBytes, total > 0 {
                VStack(alignment: .leading, spacing: 7) {
                    if let alloc = gpu.vramAllocatedBytes {
                        barMetricRow(
                            title: "显存分配 (Metal Alloc)",
                            value: "\(formatter.memory(alloc)) / \(formatter.memory(total))",
                            fraction: min(Double(alloc) / Double(total), 1),
                            tint: baseTint
                        )
                    }
                    if let used = gpu.vramUsedBytes {
                        barMetricRow(
                            title: "显存活跃 (In Use)",
                            value: "\(formatter.memory(used)) / \(formatter.memory(total))",
                            fraction: min(Double(used) / Double(total), 1),
                            tint: baseTint.opacity(0.68)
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
                             height: 52,
                             range: $gpuRange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: activeTint, cornerRadius: 14, isInteractive: true)
    }

    // MARK: - Bento Card 4: Power, Electricity Cost, Disk & Sensors

    private var powerSystemBentoCard: some View {
        let powerTint = Design.Palette.metric(.power)
        let general = settings.settings.general
        let watts = engine.power.value?.systemWatts
        let dayAvg = averageDaySystemWatts()
        let disk = engine.disk.value
        let thermal = engine.thermal.value
        let net = engine.network.value

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    cardHeaderDot("整机功耗 · 电费 · 存储", tint: powerTint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(watts.map { formatter.watts($0) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        if let watts {
                            Text("\(general.formattedEnergyCost(watts: watts, hours: 24))/天")
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(powerTint)
                        }
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    if let basis = dayAvg ?? watts {
                        let prefix = dayAvg != nil ? "24h 月估" : "当前月估"
                        Text("\(prefix) \(general.formattedEnergyCost(watts: basis, hours: 24 * 30))")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(powerTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(powerTint.opacity(0.18)))
                    }
                    Button {
                        customCurrency = general.electricityCurrencySymbol
                        customRate = String(format: "%.4f", general.electricityRatePerKWh)
                        showTariffPopover.toggle()
                    } label: {
                        Text("\(general.formattedTariffRate) · 调整")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.metric(.cpu))
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .popover(isPresented: $showTariffPopover, arrowEdge: .bottom) {
                        tariffPopover
                    }
                }
            }

            // Disk Volumes
            if let volumes = disk?.volumes, !volumes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(volumes.prefix(2)) { vol in
                        let usedFrac = vol.usedFraction
                        let volTint: Color = usedFrac >= 0.93 ? Design.Palette.critical
                            : (usedFrac >= 0.85 ? Design.Palette.warning : Design.Palette.metric(.disk))
                        barMetricRow(
                            title: "\(vol.name) 可用 \(formatter.storage(vol.availableBytes))",
                            value: "已用 \(formatter.percent(usedFrac)) / \(formatter.storage(vol.totalBytes))",
                            fraction: usedFrac,
                            tint: volTint
                        )
                    }
                }
            }

            // Compact live sensor mini-tiles (Thermal, Fan, Disk I/O, Network / VPN)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                      spacing: 6) {
                sensorTile(icon: "thermometer.medium",
                           tint: Design.Palette.metric(.thermal),
                           label: "温度 / 风扇",
                           value: [
                               thermal?.cpuCelsius.map { formatter.temperature($0) },
                               thermal?.fans.first.map { formatter.rpm($0.currentRPM) },
                           ].compactMap { $0 }.joined(separator: " · "))
                sensorTile(icon: "arrow.up.arrow.down",
                           tint: Design.Palette.metric(.disk),
                           label: "磁盘读写",
                           value: disk.map { "读 \(formatter.menuBarNetworkRate($0.readBytesPerSecond, compact: true)) · 写 \(formatter.menuBarNetworkRate($0.writeBytesPerSecond, compact: true))" } ?? "—")
                sensorTile(icon: "network",
                           tint: Design.Palette.metric(.network),
                           label: "实时网速",
                           value: net.map { "↓ \(formatter.menuBarNetworkRate($0.downloadBytesPerSecond, compact: true)) · ↑ \(formatter.menuBarNetworkRate($0.uploadBytesPerSecond, compact: true))" } ?? "—")
                sensorTile(icon: net?.isVPNActive == true ? "lock.shield.fill" : "wifi",
                           tint: net?.isVPNActive == true ? Design.Palette.metric(.memory) : Design.Palette.secondaryText,
                           label: net?.isVPNActive == true ? "VPN 已连接" : "局域网地址",
                           value: net?.localIPv4 ?? net?.primaryInterfaceName ?? "未连接")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: powerTint, cornerRadius: 14, isInteractive: true)
    }

    private func sensorTile(icon: String, tint: Color, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Design.Palette.tertiaryText)
            }
            Text(value.isEmpty ? MetricFormatter.unavailable : value)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Design.Palette.track.opacity(0.45))
        )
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
                            .fill(isMatch ? Design.Palette.metric(.power).opacity(0.18) : Design.Palette.track.opacity(0.4))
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

    // MARK: - Bottom Section: Searchable 3-Column Process Workbench

    private var processWorkbenchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("进程中心")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.primaryText)
                    if let snapshot = engine.processes.value {
                        Text("\(formatter.count(snapshot.totalProcessCount)) 个进程")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }

                Spacer(minLength: 8)

                // Live Process Search Box
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                    TextField("搜索进程 / PID…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 132)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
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
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Design.Palette.track.opacity(0.55))
                )

                Button {
                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                        showExpandedProcesses.toggle()
                    }
                } label: {
                    Text(showExpandedProcesses ? "Top 12" : "Top 6")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(showExpandedProcesses ? Design.Palette.primaryText : Design.Palette.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(showExpandedProcesses ? Design.Palette.metric(.cpu).opacity(0.22) : Design.Palette.track.opacity(0.55))
                        )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()

                HStack(spacing: 2) {
                    segPill("按进程", active: !groupByApp) {
                        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                            groupByApp = false
                            inspectedTarget = nil
                        }
                    }
                    segPill("按应用", active: groupByApp) {
                        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                            groupByApp = true
                            inspectedTarget = nil
                        }
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Design.Palette.track.opacity(0.55))
                )
            }

            HStack(alignment: .top, spacing: 14) {
                processColumn(title: "最耗 CPU", tint: Design.Palette.metric(.cpu), sortKey: .cpu, empty: "当前无高负载进程")
                processColumn(title: "最耗内存", tint: Design.Palette.metric(.memory), sortKey: .memory, empty: "暂无内存排行")
                processColumn(title: "最耗 GPU / Metal", tint: Design.Palette.metric(.gpu), sortKey: .gpu, empty: "当前无活跃 Metal 进程")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func segPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(active ? Design.Palette.cardFill : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    private func processColumn(title: String, tint: Color, sortKey: ProcessSortKey, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            cardHeaderDot(title, tint: tint)

            MetricContent(engine.processes) { snapshot in
                if groupByApp {
                    let ranked = filteredGroups(snapshot, by: sortKey)
                    let maxVal = max(ranked.first.map { groupNumeric($0, by: sortKey) } ?? 0, 0.001)
                    if ranked.isEmpty {
                        Text(empty)
                            .font(Design.Text.caption)
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .frame(maxWidth: .infinity, minHeight: 110, alignment: .center)
                    } else {
                        VStack(spacing: 3) {
                            ForEach(ranked) { group in
                                let share = min(max(groupNumeric(group, by: sortKey) / maxVal, 0), 1)
                                dashboardGroupRow(group, sortKey: sortKey, accent: tint, share: share)
                            }
                        }
                    }
                } else {
                    let ranked = filteredProcesses(snapshot, by: sortKey)
                    let maxVal = max(ranked.first.map { procNumeric($0, by: sortKey) } ?? 0, 0.001)
                    if ranked.isEmpty {
                        Text(empty)
                            .font(Design.Text.caption)
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .frame(maxWidth: .infinity, minHeight: 110, alignment: .center)
                    } else {
                        VStack(spacing: 3) {
                            ForEach(ranked) { proc in
                                let share = min(max(procNumeric(proc, by: sortKey) / maxVal, 0), 1)
                                dashboardProcessRow(proc, sortKey: sortKey, accent: tint, share: share)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: tint.opacity(0.65), cornerRadius: 13, isInteractive: false)
    }

    private func dashboardProcessRow(_ process: ProcessRow, sortKey: ProcessSortKey,
                                     accent: Color, share: Double) -> some View {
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
                processIcon(process)
                Text(process.name)
                    .font(.system(size: 11.5, weight: (isExact || isSelected) ? .semibold : .regular))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text(valueText)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isExact || isSelected ? accent : (isIdleMetal ? Design.Palette.tertiaryText : Design.Palette.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isExact || isSelected ? accent.opacity(0.18) : (isFamily ? Design.Palette.track.opacity(0.45) : Color.clear))
                    if share > 0.02 && !isIdleMetal {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(accent.opacity(isExact || isSelected ? 0.22 : 0.11))
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                                .animation(Design.Motion.respectingAccessibility(Design.Motion.metric), value: share)
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isExact || isSelected ? accent.opacity(0.50) : Color.clear, lineWidth: 1)
            )
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isExact)
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isFamily)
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

    private func dashboardGroupRow(_ group: ProcessAppGroup, sortKey: ProcessSortKey,
                                   accent: Color, share: Double) -> some View {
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
                processIcon(group.representative)
                Text(group.name)
                    .font(.system(size: 11.5, weight: (isHover || isSelected) ? .semibold : .regular))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if group.processes.count > 1 {
                    Text("×\(group.processes.count)")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .fixedSize()
                }
                Spacer(minLength: 6)
                Text(valueText)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isHover || isSelected ? accent : (isIdleMetal ? Design.Palette.tertiaryText : Design.Palette.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHover || isSelected ? accent.opacity(0.18) : Color.clear)
                    if share > 0.02 && !isIdleMetal {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(accent.opacity(isHover || isSelected ? 0.22 : 0.11))
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                                .animation(Design.Motion.respectingAccessibility(Design.Motion.metric), value: share)
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isHover || isSelected ? accent.opacity(0.50) : Color.clear, lineWidth: 1)
            )
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isHover)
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

    // MARK: - Helpers

    private func cardHeaderDot(_ title: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .shadow(color: tint.opacity(0.55), radius: 3)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Design.Palette.secondaryText)
        }
    }

    private func barMetricRow(title: String, value: String, fraction: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(value)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
            }
            CapacityBar(fraction: fraction, tint: tint, height: 7)
        }
    }

    @ViewBuilder
    private func processIcon(_ process: ProcessRow) -> some View {
        switch PanelAppIcon.icon(for: process) {
        case .bundle(let image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 14, height: 14)
        case .executable:
            Image(systemName: "gearshape.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(Design.Palette.tertiaryText)
                .frame(width: 14, height: 14)
        }
    }

    private func cores(_ cpu: CPUSnapshot, of kind: CoreKind) -> [CPULoad] {
        guard cpu.coreKinds.count == cpu.perCore.count else { return [] }
        return zip(cpu.perCore, cpu.coreKinds).compactMap { $0.1 == kind ? $0.0 : nil }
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

    private func matchesSearch(_ name: String, pid: Int32? = nil) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if name.lowercased().contains(q) { return true }
        if let pid, String(pid).contains(q) { return true }
        return false
    }

    private func filteredProcesses(_ snapshot: ProcessSnapshot, by sortKey: ProcessSortKey) -> [ProcessRow] {
        let base = snapshot.processes.filter { matchesSearch($0.name, pid: $0.pid) }
        if sortKey == .gpu {
            let active = base.filter { ($0.gpuPercent ?? 0) >= 0.05 }.sorted { ($0.gpuPercent ?? 0) > ($1.gpuPercent ?? 0) }
            if active.count >= processLimit { return Array(active.prefix(processLimit)) }
            let ids = Set(active.map(\.pid))
            let resident = base.filter { !ids.contains($0.pid) && $0.hasGPUContext && $0.memoryBytes >= 64 * 1024 * 1024 }
                .sorted { $0.memoryBytes > $1.memoryBytes }
            return Array((active + resident).prefix(processLimit))
        }
        let sorted = base.sorted { a, b in
            switch sortKey {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.memoryBytes > b.memoryBytes
            default: return a.cpuPercent > b.cpuPercent
            }
        }
        return Array(sorted.filter { sortKey == .memory ? $0.memoryBytes > 0 : true }.prefix(processLimit))
    }

    private func filteredGroups(_ snapshot: ProcessSnapshot, by sortKey: ProcessSortKey) -> [ProcessAppGroup] {
        let base = ProcessInspector.group(snapshot.processes).filter { matchesSearch($0.name) }
        if sortKey == .gpu {
            let active = base.filter { $0.totalGPUPercent >= 0.05 }.sorted { $0.totalGPUPercent > $1.totalGPUPercent }
            if active.count >= processLimit { return Array(active.prefix(processLimit)) }
            let ids = Set(active.map(\.id))
            let resident = base.filter { !ids.contains($0.id) && $0.hasGPUContext && $0.totalMemoryBytes >= 64 * 1024 * 1024 }
                .sorted { $0.totalMemoryBytes > $1.totalMemoryBytes }
            return Array((active + resident).prefix(processLimit))
        }
        let sorted = base.sorted { a, b in
            switch sortKey {
            case .cpu: return a.totalCPUPercent > b.totalCPUPercent
            case .memory: return a.totalMemoryBytes > b.totalMemoryBytes
            default: return a.totalCPUPercent > b.totalCPUPercent
            }
        }
        return Array(sorted.filter { sortKey == .memory ? $0.totalMemoryBytes > 0 : true }.prefix(processLimit))
    }

    private func procNumeric(_ p: ProcessRow, by sortKey: ProcessSortKey) -> Double {
        switch sortKey {
        case .cpu: return p.cpuPercent
        case .memory: return Double(p.memoryBytes)
        case .gpu: return p.gpuPercent ?? 0
        default: return 0
        }
    }

    private func groupNumeric(_ g: ProcessAppGroup, by sortKey: ProcessSortKey) -> Double {
        switch sortKey {
        case .cpu: return g.totalCPUPercent
        case .memory: return Double(g.totalMemoryBytes)
        case .gpu: return g.totalGPUPercent
        default: return 0
        }
    }
}
