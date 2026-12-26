import AppKit
import SwiftUI
import AirStatKit

/// Studio-grade standalone macOS Frosted-Glass Bento Desktop Dashboard.
///
/// Asymmetric 1 + 2 + 3 + 1 Bento layout:
/// 1. Full-width Hardware Architecture Panorama & Live 4-Ring System Balance Cluster
/// 2. Major 2-column Bento: CPU (+ per-core thermal matrix) & Unified Memory (+ hoverable 5-segment bar)
/// 3. Asymmetric 3-column Bento: GPU & Metal VRAM | Visual Disk Ring & R/W Curve | Power, Tariff & Sensors
/// 4. Searchable 3-column Interactive Process Workbench + On-demand Process Inspector
public struct DashboardView: View {
    let engine: MetricsEngine
    let settings: SettingsStore
    var windowState: DashboardWindowState?

    @State private var cpuRange: HistoryRange?
    @State private var memoryRange: HistoryRange?
    @State private var gpuRange: HistoryRange?
    @State private var diskRange: HistoryRange?

    @State private var hoveredMemSeg: CompositionSegment?
    @State private var hoveredDiskSeg: CompositionSegment?
    @State private var hoveredRingID: String?
    @State private var hoveredSensorID: String?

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
        showExpandedProcesses ? 12 : 5
    }

    public var body: some View {
        ZStack {
            ambientMeshBackdrop

            VStack(spacing: 0) {
                titleBarStrip
                Divider().opacity(colorScheme == .dark ? 0.28 : 0.45)

                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 11) {
                        // Row 1: Hardware Architecture Spec Diagram + Live 4-Ring System Balance
                        hardwareShowcaseStrip

                        // Row 2: Major 2-Column Bento (CPU + Per-Core Matrix | Unified Memory)
                        Grid(horizontalSpacing: 11, verticalSpacing: 11) {
                            GridRow {
                                cpuBentoCard
                                memoryBentoCard
                            }
                        }

                        // Row 3: Asymmetric 3-Column Bento (GPU & Metal | Visual Disk | Power & Sensors)
                        HStack(alignment: .top, spacing: 11) {
                            gpuBentoCard
                                .frame(maxWidth: .infinity)
                            diskBentoCard
                                .frame(maxWidth: .infinity)
                            powerSensorsBentoCard
                                .frame(width: 326)
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        // Row 4: Full-Width Searchable 3-Column Process Workbench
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
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
            }
        }
        .environment(\.metricFormatter, formatter)
    }

    // MARK: - Deep Obsidian / Porcelain Luminous Backdrop

    private var ambientMeshBackdrop: some View {
        let dark = colorScheme == .dark
        return ZStack {
            Color(nsColor: dark ? NSColor(srgbRed: 0.035, green: 0.043, blue: 0.075, alpha: 0.84)
                                : NSColor(srgbRed: 0.925, green: 0.945, blue: 0.980, alpha: 0.80))

            RadialGradient(
                colors: [Design.Palette.metric(.cpu).opacity(dark ? 0.24 : 0.14), .clear],
                center: UnitPoint(x: 0.10, y: 0.08),
                startRadius: 12,
                endRadius: 460
            )

            RadialGradient(
                colors: [Design.Palette.metric(.gpu).opacity(dark ? 0.20 : 0.12), .clear],
                center: UnitPoint(x: 0.90, y: 0.18),
                startRadius: 12,
                endRadius: 440
            )

            RadialGradient(
                colors: [Design.Palette.metric(.memory).opacity(dark ? 0.16 : 0.10), .clear],
                center: UnitPoint(x: 0.56, y: 0.90),
                startRadius: 12,
                endRadius: 460
            )

            RadialGradient(
                colors: [Design.Palette.metric(.power).opacity(dark ? 0.12 : 0.07), .clear],
                center: UnitPoint(x: 0.92, y: 0.68),
                startRadius: 8,
                endRadius: 340
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Clean Left-Aligned Window Header Strip

    private var titleBarStrip: some View {
        let system = engine.system.value
        let osTag: String? = {
            guard let sys = system, !sys.osVersion.isEmpty else { return nil }
            return "\(sys.osName.isEmpty ? "macOS" : sys.osName) \(sys.osVersion)"
        }()

        return HStack(spacing: 10) {
            if windowState != nil {
                Spacer().frame(width: 66)
            }

            // Clean left-aligned brand & live status badge
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Design.Palette.metric(.memory).opacity(0.32))
                        .frame(width: 13, height: 13)
                    Circle()
                        .fill(Design.Palette.metric(.memory))
                        .frame(width: 6.5, height: 6.5)
                        .shadow(color: Design.Palette.metric(.memory).opacity(0.85), radius: 3)
                }
                Text("AirStats")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Design.Palette.primaryText)
                Text("实时驾驶舱")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Design.Palette.metric(.memory))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Design.Palette.metric(.memory).opacity(0.16)))
                    .overlay(Capsule().strokeBorder(Design.Palette.metric(.memory).opacity(0.35), lineWidth: 0.7))

                if let osTag {
                    Text(osTag)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .padding(.leading, 2)
                }
            }

            Spacer(minLength: 8)

            if let uptime = system?.uptime {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.metric(.cpu))
                    Text("已运行 \(formatter.uptime(uptime))")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Design.Palette.secondaryText)
                }
                .padding(.horizontal, 8.5)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Design.Palette.track.opacity(0.55)))
                .overlay(Capsule().strokeBorder(Design.Palette.cardBorder, lineWidth: 0.7))
            }

            if let windowState {
                Button {
                    windowState.togglePin?()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: windowState.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                        Text(windowState.isPinned ? "已置顶" : "置顶")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(windowState.isPinned ? Design.Palette.metric(.cpu) : Design.Palette.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(windowState.isPinned ? Design.Palette.metric(.cpu).opacity(0.22) : Design.Palette.track.opacity(0.55))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(windowState.isPinned ? Design.Palette.metric(.cpu).opacity(0.55) : Design.Palette.cardBorder,
                                          lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }

            Button {
                actions.openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Design.Palette.track.opacity(0.55))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Design.Palette.cardBorder, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("打开设置")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
    }

    // MARK: - Row 1: Visual Hardware Spec Panorama + Live 4-Ring System Balance

    private var hardwareShowcaseStrip: some View {
        let sys = engine.system.value
        let cpu = engine.cpu.value
        let mem = engine.memory.value
        let gpu = engine.gpu.value?.primary
        let disk = engine.disk.value
        let rootVol = disk?.rootVolume ?? disk?.volumes.first

        let chip = sys.map { $0.chipName.isEmpty ? $0.modelName : $0.chipName } ?? "Apple Silicon"
        let model = sys?.modelName ?? "Mac"
        let pCount = max(sys?.performanceCores ?? 0, cpu.map { cores($0, of: .performance).count } ?? 0)
        let eCount = max(sys?.efficiencyCores ?? 0, cpu.map { cores($0, of: .efficiency).count } ?? 0)
        let totalCores = max(pCount + eCount, cpu?.perCore.count ?? sys?.physicalCores ?? 0)
        let gpuCores = gpu?.coreCount ?? sys?.gpuCoreCount
        let totalRAM = mem?.totalBytes ?? sys?.totalMemoryBytes ?? 0
        let totalDisk = rootVol?.totalBytes ?? 0

        let cpuFrac = cpu?.total.busy ?? 0
        let memFrac = mem?.usedFraction ?? 0
        let gpuFrac = gpu?.utilization ?? 0
        let diskFrac = rootVol?.usedFraction ?? 0

        return HStack(spacing: 11) {
            // Left: Apple Silicon Hardware Spec Architecture Card
            HStack(spacing: 12) {
                // Visual Apple Silicon Die Emblem
                socChipEmblem(chip: chip, model: model)

                // 4 Proportional Hardware Spec Visual Tiles
                HStack(spacing: 8) {
                    // CPU Topology tile with proportional P/E bar
                    hardwareSpecTile(
                        title: "处理器架构",
                        headline: totalCores > 0 ? "\(totalCores) 核 CPU" : "—",
                        tint: Design.Palette.metric(.cpu)
                    ) {
                        if pCount > 0 && eCount > 0 {
                            VStack(alignment: .leading, spacing: 3) {
                                GeometryReader { proxy in
                                    let pFrac = CGFloat(pCount) / CGFloat(pCount + eCount)
                                    HStack(spacing: 2) {
                                        Capsule().fill(Design.Palette.metric(.cpu))
                                            .frame(width: max((proxy.size.width - 2) * pFrac, 6))
                                        Capsule().fill(Design.Palette.efficiencyCore)
                                            .frame(maxWidth: .infinity)
                                    }
                                }
                                .frame(height: 5)
                                Text("\(pCount)P + \(eCount)E 混合架构")
                                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Design.Palette.tertiaryText)
                            }
                        } else {
                            Text("Apple Silicon")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Design.Palette.tertiaryText)
                        }
                    }

                    // GPU Core tile
                    hardwareSpecTile(
                        title: "图形处理器",
                        headline: gpuCores.map { "\($0) 核 GPU" } ?? "集成 GPU",
                        tint: Design.Palette.metric(.gpu)
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            let allocFrac: Double = {
                                guard let alloc = gpu?.vramAllocatedBytes, let total = gpu?.vramTotalBytes, total > 0 else { return 0 }
                                return min(Double(alloc) / Double(total), 1)
                            }()
                            CapacityBar(fraction: allocFrac, tint: Design.Palette.metric(.gpu), height: 5)
                            Text(gpu?.vramTotalBytes.map { "Metal 上限 \(formatter.memory($0))" } ?? "统一显存架构")
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                                .lineLimit(1)
                        }
                    }

                    // Unified Memory tile
                    hardwareSpecTile(
                        title: "统一内存",
                        headline: totalRAM > 0 ? formatter.memory(totalRAM) : "—",
                        tint: Design.Palette.metric(.memory)
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            CapacityBar(fraction: memFrac, tint: Design.Palette.metric(.memory), height: 5)
                            Text(mem.map { "已用 \(formatter.memory($0.usedBytes)) · \($0.memoryPressure.label)" } ?? "高速统一内存")
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                                .lineLimit(1)
                        }
                    }

                    // Internal SSD Storage tile
                    hardwareSpecTile(
                        title: "系统固态盘",
                        headline: totalDisk > 0 ? formatter.storage(totalDisk) : "—",
                        tint: Design.Palette.metric(.disk)
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            CapacityBar(fraction: diskFrac, tint: Design.Palette.metric(.disk), height: 5)
                            Text(rootVol.map { "可用 \(formatter.storage($0.availableBytes)) · \($0.fileSystem ?? "APFS")" } ?? "APFS SSD")
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedBentoCard(accent: Design.Palette.metric(.cpu), cornerRadius: 14, isInteractive: true)

            // Right: Live 4-Ring System Balance Cluster (Graphical Telemetry Gauge Strip)
            HStack(spacing: 12) {
                miniRingGauge(
                    id: "ring-cpu",
                    label: "CPU",
                    fraction: cpuFrac,
                    sub: cpu.map { "负载 \(formatter.fixed($0.loadAverage.one, decimals: 1))" } ?? "—",
                    tint: Design.Palette.loadTint(for: cpuFrac, base: Design.Palette.metric(.cpu))
                )
                miniRingGauge(
                    id: "ring-mem",
                    label: "内存",
                    fraction: memFrac,
                    sub: mem.map { formatter.memory($0.usedBytes) } ?? "—",
                    tint: mem?.memoryPressure == .critical ? Design.Palette.critical
                        : (mem?.memoryPressure == .warning ? Design.Palette.warning : Design.Palette.metric(.memory))
                )
                miniRingGauge(
                    id: "ring-gpu",
                    label: "GPU",
                    fraction: gpuFrac,
                    sub: gpu?.vramAllocatedBytes.map { "分配 \(formatter.memory($0))" } ?? "Metal",
                    tint: Design.Palette.loadTint(for: gpuFrac, base: Design.Palette.metric(.gpu))
                )
                miniRingGauge(
                    id: "ring-disk",
                    label: "磁盘",
                    fraction: diskFrac,
                    sub: rootVol.map { "余 \(formatter.storage($0.availableBytes))" } ?? "—",
                    tint: diskFrac >= 0.90 ? Design.Palette.critical : Design.Palette.metric(.disk)
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(width: 326)
            .frostedBentoCard(accent: Design.Palette.metric(.gpu), cornerRadius: 14, isInteractive: true)
        }
    }

    private func socChipEmblem(chip: String, model: String) -> some View {
        let dark = colorScheme == .dark
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: dark
                                ? [Color(red: 0.14, green: 0.18, blue: 0.30), Color(red: 0.08, green: 0.10, blue: 0.18)]
                                : [Color(red: 0.88, green: 0.92, blue: 1.0), Color(red: 0.80, green: 0.86, blue: 0.98)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 44, height: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Design.Palette.metric(.cpu).opacity(0.85), Design.Palette.metric(.gpu).opacity(0.65)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.3
                            )
                    )
                    .shadow(color: Design.Palette.metric(.cpu).opacity(dark ? 0.35 : 0.18), radius: 8, y: 2)

                Image(systemName: "cpu.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Design.Palette.metric(.cpu), Design.Palette.metric(.gpu)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(alignment: .leading, spacing: 2.5) {
                Text(chip)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                Text(model.isEmpty ? "Mac Workstation" : model)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
            }
            .frame(minWidth: 104, alignment: .leading)
        }
    }

    private func hardwareSpecTile<Footer: View>(
        title: String,
        headline: String,
        tint: Color,
        @ViewBuilder footer: () -> Footer
    ) -> some View {
        let dark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle()
                    .fill(tint)
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: tint.opacity(0.75), radius: 2.5)
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .lineLimit(1)
            }
            Text(headline)
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
            footer()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(dark ? Color.white.opacity(0.045) : Color.black.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(tint.opacity(dark ? 0.24 : 0.18), lineWidth: 0.75)
        )
    }

    private func miniRingGauge(id: String, label: String, fraction: Double, sub: String, tint: Color) -> some View {
        let clamped = min(max(fraction, 0), 1)
        let isHover = hoveredRingID == id
        return VStack(spacing: 3.5) {
            ZStack {
                Circle()
                    .stroke(Design.Palette.track.opacity(0.9), lineWidth: 5.2)
                Circle()
                    .trim(from: 0, to: max(clamped, 0.02))
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [tint.opacity(0.65), tint, tint]),
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: isHover ? 6.0 : 5.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.opacity(isHover ? 0.65 : 0.35), radius: isHover ? 6 : 3)
                    .animation(Design.Motion.respectingAccessibility(Design.Motion.metric), value: clamped)

                VStack(spacing: 0) {
                    Text(formatter.percent(clamped))
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(isHover ? tint : Design.Palette.primaryText)
                        .contentTransition(.numericText())
                    Text(label)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }
            .frame(width: 52, height: 52)
            .scaleEffect(isHover ? 1.08 : 1.0)

            Text(sub)
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(isHover ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .animation(Design.Motion.respectingAccessibility(Design.Motion.scrub), value: isHover)
        .pointingHandCursor()
        .onHover { hovering in
            hoveredRingID = hovering ? id : (hoveredRingID == id ? nil : hoveredRingID)
        }
    }

    // MARK: - Row 2 Left: CPU & Live Per-Core Thermal Matrix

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
                VStack(alignment: .leading, spacing: 2.5) {
                    cardHeaderDot("处理器 CPU · 每核热力矩阵", tint: activeTint)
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
                    VStack(alignment: .trailing, spacing: 2.5) {
                        Text("负载 \([cpu.loadAverage.one, cpu.loadAverage.five, cpu.loadAverage.fifteen].map { formatter.fixed($0, decimals: 1) }.joined(separator: " · "))")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(activeTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(activeTint.opacity(0.16)))
                        Text("\(formatter.count(cpu.threadCount)) 线程 · 悬停单核看明细")
                            .font(.system(size: 9.5).monospacedDigit())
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
                    VStack(alignment: .leading, spacing: 7) {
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
                             band: activeTint.opacity(0.24),
                             height: 54,
                             range: $cpuRange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: activeTint, cornerRadius: 14, isInteractive: true)
    }

    // MARK: - Row 2 Right: Memory & Interactive 5-Segment Bar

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
                VStack(alignment: .leading, spacing: 2.5) {
                    cardHeaderDot("统一内存 · 分段分布", tint: pressureTint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(memory.map { formatter.memory($0.usedBytes) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(memory?.memoryPressure == .critical ? Design.Palette.critical : Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        if let memory {
                            Text(formatter.percent(memory.usedFraction))
                                .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(pressureTint)
                            Text("/ \(formatter.memory(memory.totalBytes))")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                        }
                    }
                }
                Spacer(minLength: 8)
                if let memory {
                    VStack(alignment: .trailing, spacing: 2.5) {
                        Text("压力 \(memory.memoryPressure.label)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(pressureTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(pressureTint.opacity(0.18)))
                        Text("交换 \(formatter.memory(memory.swapUsedBytes))")
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }
            }

            if let memory {
                VStack(alignment: .leading, spacing: 7) {
                    StackedCompositionBar(segments,
                                          format: .memoryBytes,
                                          title: "内存分布",
                                          barHeight: 13,
                                          showsLegend: false,
                                          hoveredSegment: $hoveredMemSeg)
                        .pointingHandCursor()

                    memoryHoverReadout(memory: memory)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                              spacing: 6) {
                        ForEach(segments.prefix(4)) { seg in
                            let isHover = hoveredMemSeg?.id == seg.id
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(seg.tint)
                                    .frame(width: 7, height: 7)
                                    .shadow(color: seg.tint.opacity(isHover ? 0.85 : 0.4), radius: isHover ? 4 : 2)
                                Text(seg.label)
                                    .font(.system(size: 10.5, weight: isHover ? .semibold : .medium))
                                    .foregroundStyle(isHover ? Design.Palette.primaryText : Design.Palette.secondaryText)
                                Spacer(minLength: 4)
                                Text(formatter.memory(UInt64(seg.value)))
                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                    .foregroundStyle(isHover ? seg.tint : Design.Palette.primaryText)
                            }
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 5.5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isHover ? seg.tint.opacity(0.22) : Design.Palette.track.opacity(0.50))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isHover ? seg.tint.opacity(0.75) : Design.Palette.cardBorder.opacity(0.5), lineWidth: isHover ? 1.15 : 0.6)
                            )
                            .scaleEffect(isHover ? 1.02 : 1.0)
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
                             band: pressureTint.opacity(0.24),
                             height: 54,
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
                    .frame(width: 6.5, height: 6.5)
                Text("\(seg.label) \(formatter.memory(UInt64(seg.value))) (\(pct))")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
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
                Text("悬停彩条或标签查看精准占比与最高占用应用")
                    .font(.system(size: 10))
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
        case "wired": return "内核与 Metal 锁定页"
        case "compressed": return "已压缩页面"
        case "cached": return "文件缓存（可随时回收）"
        case "free": return "立即可用物理内存"
        default: return nil
        }
    }

    // MARK: - Row 3 Col 1: GPU & Metal Unified VRAM

    private var gpuBentoCard: some View {
        let gpu = engine.gpu.value?.primary
        let util = gpu?.utilization ?? 0
        let baseTint = Design.Palette.metric(.gpu)
        let activeTint = Design.Palette.loadTint(for: util, base: baseTint)
        let gpuTemp = engine.thermal.value?.gpuCelsius.map { formatter.temperature($0) }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    cardHeaderDot("显卡 GPU & Metal", tint: activeTint)
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(gpu?.utilization.map { formatter.percent($0) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 26, weight: .bold).monospacedDigit())
                            .foregroundStyle(util >= 0.88 ? Design.Palette.critical : Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        Text([gpu?.coreCount.map { "\($0) 核" }, gpuTemp].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.secondaryText)
                    }
                }
                Spacer(minLength: 6)
                if let total = gpu?.vramTotalBytes {
                    Text("上限 \(formatter.memory(total))")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(baseTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(baseTint.opacity(0.18)))
                }
            }

            if let gpu, let total = gpu.vramTotalBytes, total > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    if let alloc = gpu.vramAllocatedBytes {
                        glowBarMetricRow(
                            title: "Metal 显存分配",
                            value: "\(formatter.memory(alloc)) / \(formatter.memory(total))",
                            fraction: min(Double(alloc) / Double(total), 1),
                            tint: baseTint
                        )
                    }
                    if let used = gpu.vramUsedBytes {
                        glowBarMetricRow(
                            title: "GPU 活跃显存",
                            value: "\(formatter.memory(used)) / \(formatter.memory(total))",
                            fraction: min(Double(used) / Double(total), 1),
                            tint: Design.Palette.metric(.network)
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
                             band: activeTint.opacity(0.24),
                             height: 52,
                             range: $gpuRange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: activeTint, cornerRadius: 14, isInteractive: true)
    }

    // MARK: - Row 3 Col 2: Dedicated Visual Disk Storage & Live R/W Curve Card

    private var diskBentoCard: some View {
        let disk = engine.disk.value
        let rootVol = disk?.rootVolume ?? disk?.volumes.first
        let extraVol = disk?.volumes.first(where: { $0.id != rootVol?.id })
        let diskTint = Design.Palette.metric(.disk)
        let purgeTint = Design.Palette.metric(.network)
        let usedFrac = rootVol?.usedFraction ?? 0
        let activeTint: Color = usedFrac >= 0.92 ? Design.Palette.critical
            : (usedFrac >= 0.84 ? Design.Palette.warning : diskTint)
        let segments = rootVol.map(CompositionSegment.disk) ?? []

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 11) {
                // Visual Concentric Disk Donut Ring Gauge
                ZStack {
                    Circle()
                        .stroke(Design.Palette.track.opacity(0.95), lineWidth: 7)
                    if let rootVol, rootVol.totalBytes > 0 {
                        let purgeable = min(rootVol.purgeableBytes, rootVol.usedBytes)
                        let activeUsedFrac = Double(rootVol.usedBytes - purgeable) / Double(rootVol.totalBytes)
                        let totalUsedFrac = min(max(usedFrac, 0), 1)
                        // Outer arc: purgeable tail + active used
                        Circle()
                            .trim(from: 0, to: totalUsedFrac)
                            .stroke(purgeTint.opacity(0.85), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Circle()
                            .trim(from: 0, to: max(activeUsedFrac, 0.02))
                            .stroke(
                                LinearGradient(
                                    colors: [activeTint, activeTint.opacity(0.75)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .shadow(color: activeTint.opacity(0.55), radius: 5)
                    }
                    VStack(spacing: 0) {
                        Text(formatter.percent(usedFrac))
                            .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                        Text("已用")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }
                .frame(width: 60, height: 60)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        cardHeaderDot(rootVol?.name ?? "磁盘存储", tint: activeTint)
                        if let fs = rootVol?.fileSystem {
                            Text(fs)
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(activeTint)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(activeTint.opacity(0.16)))
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(rootVol.map { "可用 \(formatter.storage($0.availableBytes))" } ?? MetricFormatter.unavailable)
                            .font(.system(size: 16, weight: .bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                        if let total = rootVol?.totalBytes {
                            Text("/ \(formatter.storage(total))")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(Design.Palette.tertiaryText)
                        }
                    }
                    if let disk {
                        HStack(spacing: 8) {
                            Label("读 \(formatter.menuBarNetworkRate(disk.readBytesPerSecond, compact: true))", systemImage: "arrow.down.circle.fill")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(diskTint)
                            Label("写 \(formatter.menuBarNetworkRate(disk.writeBytesPerSecond, compact: true))", systemImage: "arrow.up.circle.fill")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Design.Palette.metric(.power))
                        }
                    }
                }
            }

            // Hoverable 3-Segment Disk Capacity Bar (Used / Purgeable / Free)
            if let rootVol {
                VStack(alignment: .leading, spacing: 4) {
                    StackedCompositionBar(segments,
                                          format: .storageBytes,
                                          title: "磁盘容量分布",
                                          barHeight: 10,
                                          showsLegend: false,
                                          hoveredSegment: $hoveredDiskSeg)
                        .pointingHandCursor()

                    diskHoverReadout(volume: rootVol, extraVolume: extraVol)
                }
            }

            // Live Disk Read / Write Throughput History Curve
            if settings.settings.panel.showsHistoryChart, let series = PanelModule.disk.historySeries {
                HistoryChart(series,
                             history: engine.history,
                             day: engine.dayHistory,
                             settings: settings.settings.charts,
                             tint: diskTint,
                             band: diskTint.opacity(0.24),
                             height: 52,
                             range: $diskRange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: activeTint, cornerRadius: 14, isInteractive: true)
    }

    @ViewBuilder
    private func diskHoverReadout(volume: VolumeInfo, extraVolume: VolumeInfo?) -> some View {
        let total = max(Double(volume.totalBytes), 1)
        if let seg = hoveredDiskSeg {
            HStack(spacing: 5) {
                Circle()
                    .fill(seg.isRemainder ? Design.Palette.secondaryText : seg.tint)
                    .frame(width: 6, height: 6)
                Text("\(seg.label) \(formatter.storage(UInt64(seg.value))) (\(formatter.percent(seg.value / total)))")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(seg.isRemainder ? Design.Palette.primaryText : seg.tint)
                Spacer(minLength: 0)
            }
            .frame(height: 15)
        } else if let extraVolume {
            HStack(spacing: 6) {
                Image(systemName: "externaldrive.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Design.Palette.tertiaryText)
                Text("\(extraVolume.name) 余 \(formatter.storage(extraVolume.availableBytes)) / \(formatter.storage(extraVolume.totalBytes)) (\(formatter.percent(extraVolume.usedFraction)))")
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 15)
        } else {
            HStack(spacing: 5) {
                Text("悬停彩条查看已用 / 可清除 / 可用详情")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Design.Palette.tertiaryText)
                Spacer(minLength: 0)
            }
            .frame(height: 15)
        }
    }

    // MARK: - Row 3 Col 3: Power, Electricity Cost & Interactive Sensor Hub

    private var powerSensorsBentoCard: some View {
        let powerTint = Design.Palette.metric(.power)
        let general = settings.settings.general
        let watts = engine.power.value?.systemWatts
        let dayAvg = averageDaySystemWatts()
        let thermal = engine.thermal.value
        let net = engine.network.value

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    cardHeaderDot("整机功耗 · 电费", tint: powerTint)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(watts.map { formatter.watts($0) } ?? MetricFormatter.unavailable)
                            .font(.system(size: 26, weight: .bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.primaryText)
                            .contentTransition(.numericText())
                        if let watts {
                            Text("\(general.formattedEnergyCost(watts: watts, hours: 24))/天")
                                .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(powerTint)
                        }
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    if let basis = dayAvg ?? watts {
                        let prefix = dayAvg != nil ? "月估" : "当前月估"
                        Text("\(prefix) \(general.formattedEnergyCost(watts: basis, hours: 24 * 30))")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(powerTint)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(powerTint.opacity(0.18)))
                    }
                    Button {
                        customCurrency = general.electricityCurrencySymbol
                        customRate = String(format: "%.4f", general.electricityRatePerKWh)
                        showTariffPopover.toggle()
                    } label: {
                        Text("\(general.formattedTariffRate) · 调整")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Design.Palette.metric(.cpu))
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .popover(isPresented: $showTariffPopover, arrowEdge: .bottom) {
                        tariffPopover
                    }
                }
            }

            // 4 Hover-Interactive Luminous Sensor Mini-Tiles
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)],
                      spacing: 7) {
                sensorTile(id: "temp",
                           icon: "thermometer.high",
                           tint: Design.Palette.metric(.thermal),
                           label: "芯片温度",
                           value: thermal?.cpuCelsius.map { formatter.temperature($0) } ?? (thermal?.pressure.label ?? "—"),
                           sub: thermal?.gpuCelsius.map { "GPU \(formatter.temperature($0))" } ?? (thermal?.pressure.label ?? ""))
                sensorTile(id: "fan",
                           icon: "fan.fill",
                           tint: Design.Palette.metric(.cpu),
                           label: "散热风扇",
                           value: thermal?.fans.first.map { formatter.rpm($0.currentRPM) } ?? "静音待机",
                           sub: thermal?.fans.first?.loadFraction.map { "转速 \(formatter.percent($0))" } ?? "自动温控")
                sensorTile(id: "net",
                           icon: "arrow.up.arrow.down.circle.fill",
                           tint: Design.Palette.metric(.network),
                           label: "实时网速",
                           value: net.map { "↓ \(formatter.menuBarNetworkRate($0.downloadBytesPerSecond, compact: true))" } ?? "—",
                           sub: net.map { "↑ \(formatter.menuBarNetworkRate($0.uploadBytesPerSecond, compact: true))" } ?? "")
                sensorTile(id: "ip",
                           icon: net?.isVPNActive == true ? "lock.shield.fill" : "wifi",
                           tint: net?.isVPNActive == true ? Design.Palette.metric(.memory) : Design.Palette.metric(.gpu),
                           label: net?.isVPNActive == true ? "VPN 已连接" : "局域网",
                           value: net?.localIPv4 ?? net?.primaryInterfaceName ?? "未连接",
                           sub: net?.connectionType.label ?? "")
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: powerTint, cornerRadius: 14, isInteractive: true)
    }

    private func sensorTile(id: String, icon: String, tint: Color, label: String, value: String, sub: String) -> some View {
        let isHover = hoveredSensorID == id
        let dark = colorScheme == .dark
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(isHover ? 0.85 : 0.35), radius: isHover ? 4 : 2)
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isHover ? Design.Palette.primaryText : Design.Palette.tertiaryText)
            }
            Text(value.isEmpty ? MetricFormatter.unavailable : value)
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(isHover ? tint : Design.Palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            if !sub.isEmpty {
                Text(sub)
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHover ? tint.opacity(dark ? 0.20 : 0.14) : Design.Palette.track.opacity(0.48))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isHover ? tint.opacity(0.75) : Design.Palette.cardBorder.opacity(0.55), lineWidth: isHover ? 1.1 : 0.6)
        )
        .scaleEffect(isHover ? 1.03 : 1.0)
        .animation(Design.Motion.respectingAccessibility(Design.Motion.scrub), value: isHover)
        .pointingHandCursor()
        .onHover { hovering in
            hoveredSensorID = hovering ? id : (hoveredSensorID == id ? nil : hoveredSensorID)
        }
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

    // MARK: - Row 4: Searchable 3-Column Process Workbench

    private var processWorkbenchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("进程中心")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(Design.Palette.primaryText)
                    if let snapshot = engine.processes.value {
                        Text("\(formatter.count(snapshot.totalProcessCount)) 个进程 · 悬停三列联动 · 点击体检")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                    TextField("搜索进程 / PID…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 136)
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
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Design.Palette.cardBorder, lineWidth: 0.7)
                )

                Button {
                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                        showExpandedProcesses.toggle()
                    }
                } label: {
                    Text(showExpandedProcesses ? "Top 12" : "Top 5")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(showExpandedProcesses ? Design.Palette.primaryText : Design.Palette.secondaryText)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(showExpandedProcesses ? Design.Palette.metric(.cpu).opacity(0.24) : Design.Palette.track.opacity(0.55))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(showExpandedProcesses ? Design.Palette.metric(.cpu).opacity(0.55) : Design.Palette.cardBorder, lineWidth: 0.7)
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

            HStack(alignment: .top, spacing: 11) {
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
        VStack(alignment: .leading, spacing: 5.5) {
            cardHeaderDot(title, tint: tint)

            MetricContent(engine.processes) { snapshot in
                if groupByApp {
                    let ranked = filteredGroups(snapshot, by: sortKey)
                    let maxVal = max(ranked.first.map { groupNumeric($0, by: sortKey) } ?? 0, 0.001)
                    if ranked.isEmpty {
                        Text(empty)
                            .font(Design.Text.caption)
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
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
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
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
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frostedBentoCard(accent: tint.opacity(0.8), cornerRadius: 13, isInteractive: false)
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
                    .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(isExact || isSelected ? accent : (isIdleMetal ? Design.Palette.tertiaryText : Design.Palette.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.8)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isExact || isSelected ? accent.opacity(0.24) : (isFamily ? Design.Palette.track.opacity(0.5) : Color.clear))
                    if share > 0.02 && !isIdleMetal {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [accent.opacity(isExact || isSelected ? 0.34 : 0.20),
                                                 accent.opacity(isExact || isSelected ? 0.16 : 0.08)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                                .animation(Design.Motion.respectingAccessibility(Design.Motion.metric), value: share)
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isExact || isSelected ? accent.opacity(0.75) : Color.clear, lineWidth: 1.05)
            )
            .scaleEffect(isExact ? 1.015 : 1.0)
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
                    .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(isHover || isSelected ? accent : (isIdleMetal ? Design.Palette.tertiaryText : Design.Palette.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.8)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHover || isSelected ? accent.opacity(0.24) : Color.clear)
                    if share > 0.02 && !isIdleMetal {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [accent.opacity(isHover || isSelected ? 0.34 : 0.20),
                                                 accent.opacity(isHover || isSelected ? 0.16 : 0.08)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                                .animation(Design.Motion.respectingAccessibility(Design.Motion.metric), value: share)
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isHover || isSelected ? accent.opacity(0.75) : Color.clear, lineWidth: 1.05)
            )
            .scaleEffect(isHover ? 1.015 : 1.0)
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
                .shadow(color: tint.opacity(0.75), radius: 3.5)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Design.Palette.secondaryText)
        }
    }

    private func glowBarMetricRow(title: String, value: String, fraction: Double, tint: Color) -> some View {
        let clamped = min(max(fraction, 0), 1)
        return VStack(alignment: .leading, spacing: 3.5) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(value)
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Design.Palette.track.opacity(0.9))
                    if clamped > 0 {
                        Capsule(style: .continuous)
                            .fill(LinearGradient(
                                colors: [tint.opacity(0.78), tint],
                                startPoint: .leading,
                                endPoint: .trailing
                            ))
                            .frame(width: max(8, geo.size.width * clamped))
                            .shadow(color: tint.opacity(0.55), radius: 4)
                    }
                }
            }
            .frame(height: 7)
            .animation(Design.Motion.respectingAccessibility(Design.Motion.metric), value: clamped)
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
