import SwiftUI
import AppKit
import AirStatKit

/// Widescreen 660pt Bento Cockpit designed for large macOS displays:
/// - Row 1: 4-Column Symmetric Hero Bento (`CPU` | `内存` | `GPU` | `磁盘`)
/// - Row 2: On-demand Widescreen 2-Column Detail Drawers (CPU cores live INSIDE `处理器详情`)
/// - Row 3: 3-Column Live Process Leaderboard (`最耗 CPU` | `最耗内存` | `最耗 GPU`, zero clicks)
/// - Row 4: Quiet Bottom Auxiliary Strip (`温度` · `网络` · `电池`)
struct PanelCockpitView: View {
    let engine: MetricsEngine
    let settings: SettingsStore
    var layout: PanelLayoutState?

    @State private var cpuRange: HistoryRange?
    @State private var memoryRange: HistoryRange?
    @State private var gpuRange: HistoryRange?
    @State private var networkRange: HistoryRange?
    @State private var diskRange: HistoryRange?
    @State private var thermalRange: HistoryRange?
    @State private var batteryRange: HistoryRange?

    // Progressive-disclosure interaction state (zero background overhead)
    @State private var groupByApp = false
    @State private var showMoreProcesses = false
    @State private var hoveredPID: Int32?
    @State private var hoveredGroupID: String?
    @State private var inspectedTarget: ProcessInspectionTarget?
    @State private var cpuScrub: SparklineScrub?
    @State private var gpuScrub: SparklineScrub?
    @State private var hoveredMemSeg: CompositionSegment?
    @State private var showPowerCostDrawer = false
    @State private var showPillPicker = false
    @State private var editingTariffInline = false
    @State private var inlineRateText = ""
    @State private var inlineCurrencyText = ""
    @State private var powerCostRange: HistoryRange?

    @Environment(\.panelActions) private var actions

    private var activeProcessRowLimit: Int {
        showMoreProcesses ? PanelSettings.expandedProcessRowCount : PanelSettings.processRowCount
    }

    private var formatter: MetricFormatter {
        MetricFormatter(settings: settings.settings.general)
    }

    private func isExpanded(_ module: PanelModule) -> Bool {
        let collapsed = layout?.collapsedModulesOverride ?? settings.settings.panel.collapsedModules
        return !collapsed.contains(module)
    }

    private func toggle(_ module: PanelModule) {
        let exclusive = !NSEvent.modifierFlags.contains(.shift)
        if PanelSettings.auxiliaryModules.contains(module), exclusive, showPowerCostDrawer {
            showPowerCostDrawer = false
            editingTariffInline = false
        }
        if let coordinate = layout?.toggleModule {
            coordinate(module)
            return
        }
        withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
            settings.update { s in
                s.panel.collapsedModules = s.panel.collapsedModules(toggling: module, exclusive: exclusive)
            }
        }
    }

    private func collapseAuxiliaryModuleDrawers() {
        let current = settings.settings.panel.collapsedModules
        let next = current.union(PanelSettings.auxiliaryModules)
        guard next != current else { return }
        settings.update { $0.panel.collapsedModules = next }
    }

    private var showsBattery: Bool {
        guard let power = engine.power.value else { return false }
        return power.hasBattery || !power.accessories.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Space.m) {
            headerStrip

            // Row 1: 4-Column Hero Bento (CPU | Memory | GPU | Disk)
            HStack(alignment: .top, spacing: Design.Space.m) {
                cpuHeroCard
                memoryHeroCard
                gpuHeroCard
                diskHeroCard
            }
            .fixedSize(horizontal: false, vertical: true)

            // Row 2: On-Demand Widescreen 2-Column Detail Drawers
            if isExpanded(.cpu) { cpuDetailDrawer.transition(.disclosure) }
            if isExpanded(.memory) { memoryDetailDrawer.transition(.disclosure) }
            if isExpanded(.gpu) { gpuDetailDrawer.transition(.disclosure) }
            if isExpanded(.disk) { diskDetailDrawer.transition(.disclosure) }

            // Row 3: 3-Column Live Process Leaderboard (CPU | Memory | GPU side-by-side)
            processLeaderboardSection

            // Row 3.5: Progressive-Disclosure Process / App Inspector Drawer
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
                .transition(.disclosure)
            }

            // Row 4: Quiet Auxiliary Strip (Thermal / Network / Battery on demand)
            auxiliaryStrip

            if isExpanded(.thermal) { thermalDetailDrawer.transition(.disclosure) }
            if isExpanded(.network) { networkDetailDrawer.transition(.disclosure) }
            if showPowerCostDrawer { powerCostDetailDrawer.transition(.disclosure) }
            if showsBattery && isExpanded(.battery) { batteryDetailDrawer.transition(.disclosure) }
            if isExpanded(.system) { systemDetailDrawer.transition(.disclosure) }
        }
        .environment(\.metricFormatter, formatter)
        .environment(\.isDisclosureInProgress, layout?.isDisclosureTransitionActive == true)
        .onAppear { wireKeyboardHandlers() }
        .onChange(of: layout?.isPresented) { _, presented in
            if presented == false {
                hoveredPID = nil
                hoveredGroupID = nil
                inspectedTarget = nil
                cpuScrub = nil
                gpuScrub = nil
                hoveredMemSeg = nil
                editingTariffInline = false
                showPillPicker = false
            } else {
                wireKeyboardHandlers()
            }
        }
    }

    private func wireKeyboardHandlers() {
        layout?.handleEscape = {
            if showPillPicker {
                showPillPicker = false
                return true
            }
            if editingTariffInline {
                editingTariffInline = false
                return true
            }
            if inspectedTarget != nil {
                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                    inspectedTarget = nil
                }
                return true
            }
            if showPowerCostDrawer {
                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                    showPowerCostDrawer = false
                }
                return true
            }
            let openModules: [PanelModule] = [.cpu, .memory, .gpu, .disk, .thermal, .network, .battery, .system]
            if let open = openModules.first(where: { isExpanded($0) }) {
                toggle(open)
                return true
            }
            return false
        }
        layout?.handleShortcutKey = { key in
            switch key {
            case "1": toggle(.cpu); return true
            case "2": toggle(.memory); return true
            case "3": toggle(.gpu); return true
            case "4": toggle(.disk); return true
            case "g":
                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                    groupByApp.toggle()
                    inspectedTarget = nil
                }
                return true
            case "e":
                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                    showMoreProcesses.toggle()
                }
                return true
            default:
                return false
            }
        }
    }

    // MARK: - Top Header Strip

    @ViewBuilder
    private var headerStrip: some View {
        if let system = engine.system.value {
            HStack(spacing: Design.Space.s) {
                Text(system.chipName.isEmpty ? system.modelName : system.chipName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: Design.Space.s)
                Button { actions.openDashboard() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "macwindow.on.rectangle")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("桌面视图")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(Design.Palette.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Design.Palette.track.opacity(0.55)))
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("打开独立毛玻璃桌面仪表盘（⌘D）")
                Button { toggle(.system) } label: {
                    HStack(spacing: 4) {
                        Text("已运行 \(formatter.uptime(system.uptime))")
                            .font(Design.Text.caption.monospacedDigit())
                        Image(systemName: isExpanded(.system) ? "info.circle.fill" : "info.circle")
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(isExpanded(.system) ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("点击查看本机详细信息")
            }
            .padding(.horizontal, Design.Space.xs)
        }
    }

    // MARK: - Row 1: 4-Column Hero Bento (CPU | Memory | GPU | Disk)

    private var cpuHeroCard: some View {
        let cpu = engine.cpu.value
        let busy = cpu?.total.busy ?? 0
        let user = cpu.map { max(0, min(1, $0.total.user + $0.total.nice)) } ?? 0
        let sys = cpu.map { max(0, min(1 - user, $0.total.system)) } ?? 0
        let baseTint = Design.Palette.metric(.cpu)
        let activeTint = Design.Palette.loadTint(for: busy, base: baseTint)
        let expanded = isExpanded(.cpu)

        return CockpitCardButton(isSelected: expanded, accent: activeTint,
                                 ambientGlow: activeTint, shortcutHint: "1",
                                 action: { toggle(.cpu) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(activeTint).frame(width: 6.5, height: 6.5)
                    Text("CPU")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(cpu.map { formatter.percent($0.total.busy) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 23.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(busy >= 0.90 ? Design.Palette.critical : Design.Palette.primaryText)
                    .lineLimit(1)

                HeroSparkline(
                    samples: engine.history[.cpuTotal],
                    sampleInterval: engine.history.sampleInterval,
                    tint: activeTint,
                    height: 22,
                    scrub: $cpuScrub
                )

                if let scrub = cpuScrub {
                    Text("\(scrubAgeLabel(scrub.ageSeconds)) · \(formatter.percent(scrub.value))")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(activeTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text("用户 \(formatter.percent(user)) · 系统 \(formatter.percent(sys))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var memoryHeroCard: some View {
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
        let expanded = isExpanded(.memory)

        return CockpitCardButton(isSelected: expanded, accent: pressureTint,
                                 ambientGlow: pressureTint, shortcutHint: "2",
                                 action: { toggle(.memory) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(pressureTint).frame(width: 6.5, height: 6.5)
                    Text("内存")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    if let memory {
                        Text(formatter.percent(memory.usedFraction))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(memory.map { formatter.memory($0.usedBytes) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 23.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(memory?.memoryPressure == .critical
                                     ? Design.Palette.critical : Design.Palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                VStack(alignment: .leading, spacing: 0) {
                    if let memory {
                        StackedCompositionBar(CompositionSegment.memory(memory),
                                              format: .memoryBytes,
                                              title: "内存分布",
                                              barHeight: 10,
                                              showsLegend: false,
                                              hoveredSegment: $hoveredMemSeg)
                    } else {
                        Color.clear.frame(height: 10)
                    }
                }
                .frame(height: 22, alignment: .center)

                if let memory {
                    let gpuAlloc = engine.gpu.value?.primary?.vramAllocatedBytes
                    if let seg = hoveredMemSeg {
                        let pct = formatter.percent(seg.value / max(Double(memory.totalBytes), 1))
                        let suffix: String = {
                            if seg.id == "app" {
                                if let gpuAlloc, gpuAlloc >= 256 * 1024 * 1024 {
                                    return " · 含 GPU \(formatter.memory(gpuAlloc))"
                                }
                                if let procs = engine.processes.value?.processes,
                                   let top = ProcessInspector.group(procs).max(by: { $0.totalMemoryBytes < $1.totalMemoryBytes }) {
                                    return " · 最高 \(top.name)"
                                }
                            }
                            return " (\(pct))"
                        }()
                        Text("\(seg.label) \(formatter.memory(UInt64(seg.value)))\(suffix)")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(seg.isRemainder ? Design.Palette.secondaryText : seg.tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else if let gpuAlloc, gpuAlloc >= 256 * 1024 * 1024 {
                        Text("共 \(formatter.memory(memory.totalBytes)) · 含 GPU \(formatter.memory(gpuAlloc))")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(memory.memoryPressure == .normal
                                             ? Design.Palette.tertiaryText : pressureTint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text("共 \(formatter.memory(memory.totalBytes)) · \(memory.memoryPressure.label)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(memory.memoryPressure == .normal
                                             ? Design.Palette.tertiaryText : pressureTint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                } else {
                    Text(MetricFormatter.unavailable)
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var gpuHeroCard: some View {
        let gpu = engine.gpu.value?.primary
        let util = gpu?.utilization ?? 0
        let baseTint = Design.Palette.metric(.gpu)
        let activeTint = Design.Palette.loadTint(for: util, base: baseTint)
        let expanded = isExpanded(.gpu)
        let localLLM = engine.processes.value.flatMap { ProcessInspector.detectLocalLLM(in: $0.processes) }

        return CockpitCardButton(isSelected: expanded, accent: activeTint,
                                 ambientGlow: activeTint, shortcutHint: "3",
                                 action: { toggle(.gpu) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(activeTint).frame(width: 6.5, height: 6.5)
                    Text("GPU")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    if let localLLM {
                        Text(localLLM.name)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(baseTint)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(baseTint.opacity(0.15)))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(gpu?.utilization.map { formatter.percent($0) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 23.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(util >= 0.90 ? Design.Palette.critical : Design.Palette.primaryText)
                    .lineLimit(1)

                HeroSparkline(
                    samples: engine.history[.gpuUtilization],
                    sampleInterval: engine.history.sampleInterval,
                    tint: activeTint,
                    height: 22,
                    scrub: $gpuScrub
                )

                if let scrub = gpuScrub {
                    Text("\(scrubAgeLabel(scrub.ageSeconds)) · \(formatter.percent(scrub.value))")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(activeTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else if let alloc = gpu?.vramAllocatedBytes,
                          let used = gpu?.vramUsedBytes,
                          alloc > used + 64 * 1024 * 1024 {
                    Text("分配 \(formatter.memory(alloc)) · 活跃 \(formatter.memory(used))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else if let alloc = gpu?.vramAllocatedBytes, alloc > 0 {
                    Text("分配 \(formatter.memory(alloc))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else if let used = gpu?.vramUsedBytes {
                    Text("占用 \(formatter.memory(used))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text(gpu?.name ?? MetricFormatter.unavailable)
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var diskHeroCard: some View {
        let root = engine.disk.value?.rootVolume
        let usedFrac = root?.usedFraction ?? 0
        let alertTint: Color? = {
            if usedFrac >= 0.93 { return Design.Palette.critical }
            if usedFrac >= 0.85 { return Design.Palette.warning }
            return nil
        }()
        let barTint = alertTint ?? Design.Palette.secondaryText.opacity(0.75)
        let expanded = isExpanded(.disk)

        return CockpitCardButton(isSelected: expanded, accent: alertTint ?? Design.Palette.secondaryText,
                                 ambientGlow: alertTint, shortcutHint: "4",
                                 action: { toggle(.disk) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(alertTint ?? Design.Palette.secondaryText)
                    Text("磁盘可用")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(root.map { formatter.storage($0.availableBytes) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 23.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(alertTint ?? Design.Palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                VStack(alignment: .leading, spacing: 0) {
                    CapacityBar(fraction: usedFrac, tint: barTint, height: 7)
                }
                .frame(height: 22, alignment: .center)

                if let root {
                    Text("已用 \(formatter.percent(root.usedFraction)) · 共 \(formatter.storage(root.totalBytes))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(alertTint ?? Design.Palette.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text(MetricFormatter.unavailable)
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Row 3: 3-Column Live Process Leaderboard (CPU | Memory | GPU)

    private var processLeaderboardSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Design.Space.s) {
                Text("热门排行")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Design.Palette.secondaryText)
                if let snapshot = engine.processes.value {
                    if groupByApp {
                        let appCount = ProcessInspector.group(snapshot.processes).count
                        Text("\(appCount) 个活跃应用 · \(formatter.count(snapshot.totalProcessCount)) 进程")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    } else {
                        Text("\(formatter.count(snapshot.totalProcessCount)) 个进程")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                }
                Spacer(minLength: 4)
                processCountToggle
                processModeToggle
            }
            .padding(.horizontal, Design.Space.xs)

            HStack(alignment: .top, spacing: Design.Space.m) {
                processColumnCard(
                    title: "最耗 CPU",
                    dotTint: Design.Palette.metric(.cpu),
                    sortKey: .cpu,
                    emptyText: "当前无高负载进程"
                )
                processColumnCard(
                    title: "最耗内存",
                    dotTint: Design.Palette.metric(.memory),
                    sortKey: .memory,
                    emptyText: "暂无内存排行"
                )
                processColumnCard(
                    title: "最耗 GPU",
                    dotTint: Design.Palette.metric(.gpu),
                    sortKey: .gpu,
                    emptyText: "当前无活跃 GPU 进程"
                )
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var processCountToggle: some View {
        Button {
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                showMoreProcesses.toggle()
            }
        } label: {
            Text(showMoreProcesses ? "Top 10" : "Top 5")
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(showMoreProcesses ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(showMoreProcesses ? Design.Palette.cardFill : Design.Palette.track.opacity(0.45))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help("切换显示前 5 / 前 10 名（快捷键 E）")
    }

    private var processModeToggle: some View {
        HStack(spacing: 1) {
            modeChip(title: "按进程", isActive: !groupByApp) {
                guard groupByApp else { return }
                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                    groupByApp = false
                    inspectedTarget = nil
                }
            }
            modeChip(title: "按应用", isActive: groupByApp) {
                guard !groupByApp else { return }
                withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                    groupByApp = true
                    inspectedTarget = nil
                }
            }
        }
        .padding(1.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Design.Palette.track.opacity(0.55))
        )
        .help("切换单进程视图 / 按应用聚合视图（快捷键 G）")
    }

    private func modeChip(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(isActive ? Design.Palette.cardFill : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    private func processColumnCard(title: String, dotTint: Color,
                                   sortKey: ProcessSortKey, emptyText: String) -> some View {
        CockpitStaticCard {
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                HStack(spacing: 5) {
                    Circle().fill(dotTint).frame(width: 6, height: 6)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 1)

                MetricContent(engine.processes) { snapshot in
                    if groupByApp {
                        let ranked = topGroups(snapshot, by: sortKey)
                        let maxVal = max(ranked.first.map { numericValue($0, by: sortKey) } ?? 0, 0.001)
                        if ranked.isEmpty {
                            Text(emptyText)
                                .font(Design.Text.caption)
                                .foregroundStyle(Design.Palette.tertiaryText)
                                .frame(maxWidth: .infinity, minHeight: 86, alignment: .center)
                        } else {
                            VStack(spacing: 2) {
                                ForEach(ranked) { group in
                                    let share = min(max(numericValue(group, by: sortKey) / maxVal, 0), 1)
                                    compactGroupRow(group, sortKey: sortKey, accent: dotTint, share: share)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else {
                        let ranked = topProcesses(snapshot, by: sortKey)
                        let maxVal = max(ranked.first.map { numericValue($0, by: sortKey) } ?? 0, 0.001)
                        if ranked.isEmpty {
                            Text(emptyText)
                                .font(Design.Text.caption)
                                .foregroundStyle(Design.Palette.tertiaryText)
                                .frame(maxWidth: .infinity, minHeight: 86, alignment: .center)
                        } else {
                            VStack(spacing: 2) {
                                ForEach(ranked) { process in
                                    let share = min(max(numericValue(process, by: sortKey) / maxVal, 0), 1)
                                    compactProcessRow(process, sortKey: sortKey, accent: dotTint, share: share)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func numericValue(_ p: ProcessRow, by sortKey: ProcessSortKey) -> Double {
        switch sortKey {
        case .cpu, .name, .pid: return p.cpuPercent
        case .memory: return Double(p.memoryBytes)
        case .gpu: return p.gpuPercent ?? 0
        case .energy: return p.powerWatts ?? 0
        case .diskIO: return diskTotal(p)
        case .networkIO: return 0
        }
    }

    private func numericValue(_ g: ProcessAppGroup, by sortKey: ProcessSortKey) -> Double {
        switch sortKey {
        case .cpu, .name, .pid: return g.totalCPUPercent
        case .memory: return Double(g.totalMemoryBytes)
        case .gpu: return g.totalGPUPercent
        case .energy: return g.totalPowerWatts
        case .diskIO: return g.totalDiskBytesPerSecond
        case .networkIO: return 0
        }
    }

    private func topProcesses(_ snapshot: ProcessSnapshot, by sortKey: ProcessSortKey) -> [ProcessRow] {
        if sortKey == .gpu {
            let active = snapshot.processes
                .filter { ($0.gpuPercent ?? 0) >= 0.05 }
                .sorted { ($0.gpuPercent ?? 0) > ($1.gpuPercent ?? 0) }
            if active.count >= activeProcessRowLimit {
                return Array(active.prefix(activeProcessRowLimit))
            }
            let activePIDs = Set(active.map(\.pid))
            // Fill remaining GPU slots with idle Metal-resident processes (e.g. oMLX /
            // llama-server holding multi-GB weights in unified GPU memory at 0% compute).
            let resident = snapshot.processes
                .filter { !activePIDs.contains($0.pid) && $0.hasGPUContext && $0.memoryBytes >= 64 * 1024 * 1024 }
                .sorted { $0.memoryBytes > $1.memoryBytes }
            return Array((active + resident).prefix(activeProcessRowLimit))
        }

        let sorted = snapshot.processes.sorted { a, b in
            switch sortKey {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.memoryBytes > b.memoryBytes
            case .gpu: return (a.gpuPercent ?? 0) > (b.gpuPercent ?? 0)
            case .energy: return (a.powerWatts ?? 0) > (b.powerWatts ?? 0)
            case .diskIO: return diskTotal(a) > diskTotal(b)
            case .networkIO, .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .pid: return a.pid < b.pid
            }
        }
        let filtered = sorted.filter { p in
            switch sortKey {
            case .memory: return p.memoryBytes > 0
            case .diskIO: return diskTotal(p) > 0
            case .energy: return (p.powerWatts ?? 0) >= 0.0005
            default: return true
            }
        }
        return Array(filtered.prefix(activeProcessRowLimit))
    }

    private func topGroups(_ snapshot: ProcessSnapshot, by sortKey: ProcessSortKey) -> [ProcessAppGroup] {
        let groups = ProcessInspector.group(snapshot.processes)
        if sortKey == .gpu {
            let active = groups
                .filter { $0.totalGPUPercent >= 0.05 }
                .sorted { $0.totalGPUPercent > $1.totalGPUPercent }
            if active.count >= activeProcessRowLimit {
                return Array(active.prefix(activeProcessRowLimit))
            }
            let activeIDs = Set(active.map(\.id))
            let resident = groups
                .filter { !activeIDs.contains($0.id) && $0.hasGPUContext && $0.totalMemoryBytes >= 64 * 1024 * 1024 }
                .sorted { $0.totalMemoryBytes > $1.totalMemoryBytes }
            return Array((active + resident).prefix(activeProcessRowLimit))
        }

        let sorted = groups.sorted { a, b in
            switch sortKey {
            case .cpu: return a.totalCPUPercent > b.totalCPUPercent
            case .memory: return a.totalMemoryBytes > b.totalMemoryBytes
            case .gpu: return a.totalGPUPercent > b.totalGPUPercent
            case .energy: return a.totalPowerWatts > b.totalPowerWatts
            case .diskIO: return a.totalDiskBytesPerSecond > b.totalDiskBytesPerSecond
            case .networkIO, .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .pid: return a.representative.pid < b.representative.pid
            }
        }
        let filtered = sorted.filter { g in
            switch sortKey {
            case .memory: return g.totalMemoryBytes > 0
            case .diskIO: return g.totalDiskBytesPerSecond > 0
            case .energy: return g.totalPowerWatts >= 0.0005
            default: return true
            }
        }
        return Array(filtered.prefix(activeProcessRowLimit))
    }

    private func diskTotal(_ p: ProcessRow) -> Double {
        (p.diskReadBytesPerSecond ?? 0) + (p.diskWriteBytesPerSecond ?? 0)
    }

    private func isInspectedPID(_ pid: Int32) -> Bool {
        if case .process(let targetPID, _, _, _) = inspectedTarget {
            return targetPID == pid
        }
        return false
    }

    private func isInspectedGroup(_ id: String) -> Bool {
        if case .group(let targetID, _, _) = inspectedTarget {
            return targetID == id
        }
        return false
    }

    private func compactProcessRow(_ process: ProcessRow, sortKey: ProcessSortKey,
                                   accent: Color, share: Double) -> some View {
        let groupID = ProcessInspector.appGroupKey(for: process)
        let isExactHover = hoveredPID == process.pid
        let isFamilyHover = !isExactHover && hoveredGroupID == groupID
        let isSelected = isInspectedPID(process.pid)

        let isIdleMetal = sortKey == .gpu && (process.gpuPercent ?? 0) < 0.05 && process.hasGPUContext
        let value: String = {
            switch sortKey {
            case .cpu, .name, .pid: return formatter.unclampedPercent(process.cpuPercent)
            case .memory: return formatter.memory(process.memoryBytes)
            case .gpu:
                if let pct = process.gpuPercent, pct >= 0.05 {
                    return formatter.unclampedPercent(pct)
                }
                if process.hasGPUContext && process.memoryBytes > 0 {
                    return "常驻 \(formatter.memory(process.memoryBytes))"
                }
                return MetricFormatter.unavailable
            case .energy: return formatter.processPower(process.powerWatts)
            case .diskIO: return formatter.diskRate(diskTotal(process))
            case .networkIO: return MetricFormatter.unavailable
            }
        }()
        let highlight: Color = {
            if isExactHover || isSelected { return accent }
            if isIdleMetal { return Design.Palette.tertiaryText }
            if sortKey == .cpu && process.cpuPercent >= 80 { return Design.Palette.warning }
            if sortKey == .gpu && (process.gpuPercent ?? 0) >= 25 { return accent }
            return Design.Palette.secondaryText
        }()

        return Button {
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                if isSelected {
                    inspectedTarget = nil
                } else {
                    inspectedTarget = .process(pid: process.pid, fallback: process,
                                               returnToGroupID: nil, sortKey: sortKey)
                }
            }
        } label: {
            HStack(spacing: 5) {
                switch PanelAppIcon.icon(for: process) {
                case .bundle(let image):
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 13, height: 13)
                case .executable:
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .frame(width: 13, height: 13)
                }
                Text(process.name)
                    .font(.system(size: 11, weight: (isExactHover || isSelected) ? .medium : .regular))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(value)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(highlight)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2.5)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isExactHover || isSelected
                                ? accent.opacity(0.14)
                                : (isFamilyHover ? Design.Palette.track.opacity(0.42) : Color.clear)
                        )
                    if share > 0.02 {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(accent.opacity(isExactHover || isSelected ? 0.14 : 0.075))
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(isSelected || isExactHover ? accent.opacity(0.45) : Color.clear,
                                  lineWidth: Design.Space.hairline)
            )
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isExactHover)
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isFamilyHover)
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .padding(.horizontal, -5)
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

    private func compactGroupRow(_ group: ProcessAppGroup, sortKey: ProcessSortKey,
                                 accent: Color, share: Double) -> some View {
        let isHovered = hoveredGroupID == group.id
        let isSelected = isInspectedGroup(group.id)
        let isIdleMetal = sortKey == .gpu && group.totalGPUPercent < 0.05 && group.hasGPUContext

        let value: String = {
            switch sortKey {
            case .cpu, .name, .pid: return formatter.unclampedPercent(group.totalCPUPercent)
            case .memory: return formatter.memory(group.totalMemoryBytes)
            case .gpu:
                if group.totalGPUPercent >= 0.05 {
                    return formatter.unclampedPercent(group.totalGPUPercent)
                }
                if group.hasGPUContext && group.totalMemoryBytes > 0 {
                    return "常驻 \(formatter.memory(group.totalMemoryBytes))"
                }
                return MetricFormatter.unavailable
            case .energy: return formatter.processPower(group.totalPowerWatts > 0 ? group.totalPowerWatts : nil)
            case .diskIO: return formatter.diskRate(group.totalDiskBytesPerSecond)
            case .networkIO: return MetricFormatter.unavailable
            }
        }()
        let highlight: Color = {
            if isHovered || isSelected { return accent }
            if isIdleMetal { return Design.Palette.tertiaryText }
            if sortKey == .cpu && group.totalCPUPercent >= 80 { return Design.Palette.warning }
            if sortKey == .gpu && group.totalGPUPercent >= 25 { return accent }
            return Design.Palette.secondaryText
        }()

        return Button {
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                if isSelected {
                    inspectedTarget = nil
                } else {
                    inspectedTarget = .group(id: group.id, fallback: group, sortKey: sortKey)
                }
            }
        } label: {
            HStack(spacing: 5) {
                switch PanelAppIcon.icon(for: group.representative) {
                case .bundle(let image):
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 13, height: 13)
                case .executable:
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .frame(width: 13, height: 13)
                }
                Text(group.name)
                    .font(.system(size: 11, weight: (isHovered || isSelected) ? .medium : .regular))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if group.processes.count > 1 {
                    Text("×\(group.processes.count)")
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .fixedSize()
                }
                Spacer(minLength: 4)
                Text(value)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(highlight)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2.5)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered || isSelected ? accent.opacity(0.14) : Color.clear)
                    if share > 0.02 {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(accent.opacity(isHovered || isSelected ? 0.14 : 0.075))
                                .frame(width: max(proxy.size.width * CGFloat(share), 6))
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(isSelected || isHovered ? accent.opacity(0.45) : Color.clear,
                                  lineWidth: Design.Space.hairline)
            )
            .animation(Design.Motion.respectingAccessibility(Design.Motion.hover), value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .padding(.horizontal, -5)
        .onHover { hovering in
            if hovering {
                hoveredGroupID = group.id
                hoveredPID = nil
            } else if hoveredGroupID == group.id {
                hoveredGroupID = nil
            }
        }
    }

    private func scrubAgeLabel(_ ageSeconds: TimeInterval) -> String {
        let secs = Int(ageSeconds.rounded())
        if secs <= 1 { return "现在" }
        if secs < 60 { return "\(secs) 秒前" }
        let mins = secs / 60
        let rem = secs % 60
        return rem == 0 ? "\(mins) 分钟前" : "\(mins) 分 \(rem) 秒前"
    }

    // MARK: - Row 4: Customizable Bottom Auxiliary Capsule Strip

    private var auxiliaryStrip: some View {
        let enabledPills = settings.settings.panel.auxiliaryPills
        return HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(enabledPills) { kind in
                        auxiliaryPillView(for: kind)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            Button {
                showPillPicker.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(showPillPicker ? Design.Palette.primaryText : Design.Palette.tertiaryText)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(showPillPicker ? Design.Palette.wellHoverFill : Design.Palette.wellFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(showPillPicker ? Design.Palette.accent.opacity(0.45) : Color.clear,
                                          lineWidth: Design.Space.hairline)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("自定义底栏指标胶囊")
            .popover(isPresented: $showPillPicker, arrowEdge: .top) {
                auxiliaryPillPickerPopover
            }
        }
    }

    @ViewBuilder
    private func auxiliaryPillView(for kind: AuxiliaryPillKind) -> some View {
        switch kind {
        case .thermal:
            let thermal = engine.thermal.value
            let tempText = thermal?.cpuCelsius.map { formatter.temperature($0) }
                ?? (thermal?.pressure.label ?? MetricFormatter.unavailable)
            let tempAlert: Color? = {
                if let p = thermal?.pressure, p >= .serious { return Design.Palette.critical }
                guard let t = thermal?.cpuCelsius else { return nil }
                if t >= 85 { return Design.Palette.critical }
                if t >= 70 { return Design.Palette.warning }
                return nil
            }()
            AuxiliaryPill(symbol: "thermometer.medium", label: "温度", value: "温度 \(tempText)",
                          alertTint: tempAlert, isSelected: isExpanded(.thermal)) { toggle(.thermal) }

        case .network:
            let net = engine.network.value
            let netText = net.map {
                "↓\(formatter.menuBarNetworkRate($0.downloadBytesPerSecond, compact: true)) ↑\(formatter.menuBarNetworkRate($0.uploadBytesPerSecond, compact: true))"
            } ?? MetricFormatter.unavailable
            let netAlert: Color? = (net?.connectionType == ConnectionType.none) ? Design.Palette.critical : nil
            AuxiliaryPill(symbol: "network", label: "网络", value: netText,
                          alertTint: netAlert, isSelected: isExpanded(.network)) { toggle(.network) }

        case .powerCost:
            if let watts = engine.power.value?.systemWatts {
                let costDay = settings.settings.general.formattedEnergyCost(watts: watts, hours: 24)
                let wattText = "\(formatter.watts(watts)) · \(costDay)/天"
                let wattAlert: Color? = watts >= 180 ? Design.Palette.warning : nil
                AuxiliaryPill(symbol: "bolt.fill", label: "整机功耗与电费", value: wattText,
                              alertTint: wattAlert, isSelected: showPowerCostDrawer) {
                    withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                        if !showPowerCostDrawer && !NSEvent.modifierFlags.contains(.shift) {
                            collapseAuxiliaryModuleDrawers()
                        }
                        showPowerCostDrawer.toggle()
                        if !showPowerCostDrawer { editingTariffInline = false }
                    }
                }
            }

        case .fan:
            if let fan = engine.thermal.value?.fans.first {
                let rpm = formatter.rpm(fan.currentRPM)
                AuxiliaryPill(symbol: "fanblades.fill", label: "风扇转速", value: rpm,
                              alertTint: nil, isSelected: isExpanded(.thermal)) { toggle(.thermal) }
            }

        case .vpnIP:
            if let net = engine.network.value {
                let isVPN = net.isVPNActive
                let ip = net.localIPv4 ?? net.primaryInterfaceName ?? "未连接"
                let label = isVPN ? "VPN · \(ip)" : ip
                let sym = isVPN ? "lock.shield.fill" : "wifi"
                AuxiliaryPill(symbol: sym, label: "VPN 与网络地址", value: label,
                              alertTint: nil, isSelected: isExpanded(.network)) { toggle(.network) }
            }

        case .diskIO:
            if let disk = engine.disk.value {
                let r = formatter.menuBarNetworkRate(disk.readBytesPerSecond, compact: true)
                let w = formatter.menuBarNetworkRate(disk.writeBytesPerSecond, compact: true)
                AuxiliaryPill(symbol: "arrow.up.arrow.down", label: "磁盘读写", value: "读 \(r) 写 \(w)",
                              alertTint: nil, isSelected: isExpanded(.disk)) { toggle(.disk) }
            }

        case .loadAvg:
            if let cpu = engine.cpu.value {
                let load = formatter.fixed(cpu.loadAverage.one, decimals: 1)
                AuxiliaryPill(symbol: "gauge.with.dots.needle.33percent", label: "系统负载", value: "负载 \(load)",
                              alertTint: nil, isSelected: isExpanded(.cpu)) { toggle(.cpu) }
            }

        case .accessories:
            if let first = engine.power.value?.accessories.first {
                let pct = formatter.percentValue(first.percent)
                let lowTint: Color? = first.percent <= 20 && !first.isCharging ? Design.Palette.warning : nil
                let shortName = first.name.count > 10 ? String(first.name.prefix(9)) + "…" : first.name
                AuxiliaryPill(symbol: "airpodspro", label: "外设电量", value: "\(shortName) \(pct)",
                              alertTint: lowTint, isSelected: isExpanded(.battery)) { toggle(.battery) }
            }

        case .battery:
            if let p = engine.power.value, p.hasBattery {
                let pct = p.percentage.map { formatter.percentValue($0) } ?? "电源供电"
                let batAlert: Color? = {
                    guard let v = p.percentage else { return nil }
                    if !p.isCharging && v <= 20 { return Design.Palette.critical }
                    return nil
                }()
                AuxiliaryPill(symbol: p.isCharging ? "battery.100.bolt" : "battery.100",
                              label: "电池电量", value: "电量 \(pct)",
                              alertTint: batAlert, isSelected: isExpanded(.battery)) { toggle(.battery) }
            }
        }
    }

    private var auxiliaryPillPickerPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("底栏指标胶囊")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Button("恢复默认") {
                    settings.update { $0.panel.auxiliaryPills = AuxiliaryPillKind.defaultEnabled }
                }
                .font(.system(size: 10))
                .buttonStyle(.plain)
                .foregroundStyle(Design.Palette.accent)
            }
            Divider()
            ForEach(AuxiliaryPillKind.allCases) { kind in
                let isOn = settings.settings.panel.auxiliaryPills.contains(kind)
                Toggle(isOn: Binding(
                    get: { isOn },
                    set: { enabled in
                        settings.update { s in
                            if enabled {
                                if !s.panel.auxiliaryPills.contains(kind) {
                                    // Preserve canonical order
                                    let targetSet = Set(s.panel.auxiliaryPills).union([kind])
                                    s.panel.auxiliaryPills = AuxiliaryPillKind.allCases.filter { targetSet.contains($0) }
                                }
                            } else if s.panel.auxiliaryPills.count > 1 {
                                s.panel.auxiliaryPills.removeAll { $0 == kind }
                            }
                        }
                    }
                )) {
                    HStack(spacing: 6) {
                        Image(systemName: kind.symbolName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Design.Palette.secondaryText)
                            .frame(width: 14)
                        Text(kind.label)
                            .font(.system(size: 11.5))
                    }
                }
                .toggleStyle(.checkbox)
            }
            Text("硬件无对应传感器时自动隐藏（如台式机自动隐藏电池）。")
                .font(.system(size: 9.5))
                .foregroundStyle(Design.Palette.tertiaryText)
                .padding(.top, 2)
        }
        .padding(12)
        .frame(width: 224)
    }

    // MARK: - Row 2: Widescreen 2-Column Expandable Detail Drawers

    private func cores(_ cpu: CPUSnapshot, of kind: CoreKind) -> [CPULoad] {
        guard cpu.coreKinds.count == cpu.perCore.count else { return [] }
        return zip(cpu.perCore, cpu.coreKinds).compactMap { $0.1 == kind ? $0.0 : nil }
    }

    /// CPU detail drawer — houses Per-Core Matrix + Load/Threads on the left and 24h chart on the right!
    private var cpuDetailDrawer: some View {
        CockpitDrawerCard(title: "处理器详情与每核利用率", accent: Design.Palette.metric(.cpu), onClose: { toggle(.cpu) }) {
            MetricContent(engine.cpu) { cpu in
                let efficiency = cores(cpu, of: .efficiency)
                let performance = cores(cpu, of: .performance)
                let pTint = Design.Palette.metric(.cpu)
                let eTint = Design.Palette.efficiencyCore

                HStack(alignment: .top, spacing: Design.Space.xl) {
                    // Left column: Per-core utilization matrix + Load/Threads
                    VStack(alignment: .leading, spacing: Design.Space.m) {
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
                        PanelDetailGrid(entries: [
                            PanelDetailEntry("系统负载", [cpu.loadAverage.one, cpu.loadAverage.five, cpu.loadAverage.fifteen]
                                .map { formatter.fixed($0, decimals: 1) }.joined(separator: " · ")),
                            PanelDetailEntry("线程数", formatter.count(cpu.threadCount)),
                        ])
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    // Right column: Interactive 24h trend chart
                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.cpu.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: pTint,
                                     band: pTint.opacity(0.16),
                                     height: 112,
                                     range: $cpuRange)
                            .frame(width: 248)
                    }
                }
            }
        }
    }

    private var memoryDetailDrawer: some View {
        CockpitDrawerCard(title: "内存详情", accent: Design.Palette.metric(.memory), onClose: { toggle(.memory) }) {
            MetricContent(engine.memory) { memory in
                HStack(alignment: .top, spacing: Design.Space.xl) {
                    VStack(alignment: .leading, spacing: Design.Space.s) {
                        PanelSegmentLegend(segments: CompositionSegment.memory(memory), format: .memoryBytes)
                        PanelBarRow(label: "内存压力",
                                    value: "\(memory.memoryPressure.label) · \(formatter.percent(memory.pressureFraction))",
                                    fraction: memory.pressureFraction,
                                    tint: Design.Palette.loadTint(for: memory.pressureFraction, base: Design.Palette.metric(.memory)))
                        var entries = [
                            PanelDetailEntry("交换内存", formatter.memory(memory.swapUsedBytes)),
                            PanelDetailEntry("物理内存", formatter.memory(memory.totalBytes)),
                        ]
                        let _ = {
                            if let gpuAlloc = engine.gpu.value?.primary?.vramAllocatedBytes, gpuAlloc > 0 {
                                entries.append(PanelDetailEntry("GPU 显存分配", formatter.memory(gpuAlloc)))
                            }
                            if let gpuUsed = engine.gpu.value?.primary?.vramUsedBytes, gpuUsed > 0 {
                                entries.append(PanelDetailEntry("GPU 活跃显存", formatter.memory(gpuUsed)))
                            }
                        }()
                        PanelDetailGrid(entries: entries)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.memory.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.memory),
                                     band: Design.Palette.metric(.memory).opacity(0.16),
                                     height: 76,
                                     range: $memoryRange)
                            .frame(width: 248)
                    }
                }
            }
        }
    }

    private var gpuDetailDrawer: some View {
        CockpitDrawerCard(title: "显卡 GPU 详情", accent: Design.Palette.metric(.gpu), onClose: { toggle(.gpu) }) {
            MetricContent(engine.gpu) { gpu in
                if let device = gpu.primary {
                    HStack(alignment: .top, spacing: Design.Space.xl) {
                        VStack(alignment: .leading, spacing: Design.Space.s) {
                            if let alloc = device.vramAllocatedBytes, let total = device.vramTotalBytes, total > 0 {
                                PanelBarRow(label: "显存分配",
                                            value: "\(formatter.memory(alloc)) / \(formatter.memory(total))",
                                            fraction: min(Double(alloc) / Double(total), 1),
                                            tint: Design.Palette.metric(.gpu))
                            }
                            if let used = device.vramUsedBytes, let total = device.vramTotalBytes, total > 0 {
                                PanelBarRow(label: "显存活跃",
                                            value: "\(formatter.memory(used)) / \(formatter.memory(total))",
                                            fraction: min(Double(used) / Double(total), 1),
                                            tint: Design.Palette.metric(.gpu).opacity(0.72))
                            }
                            var entries: [PanelDetailEntry] = [
                                PanelDetailEntry("显卡", device.name),
                            ]
                            let _ = {
                                if let cores = device.coreCount {
                                    entries.append(PanelDetailEntry("核心", "\(cores) 核"))
                                }
                                if let r = device.rendererUtilization {
                                    entries.append(PanelDetailEntry("渲染器", formatter.percent(r)))
                                }
                                if let t = device.tilerUtilization {
                                    entries.append(PanelDetailEntry("平铺器", formatter.percent(t)))
                                }
                                if let llm = engine.processes.value.flatMap({ ProcessInspector.detectLocalLLM(in: $0.processes) }) {
                                    entries.append(PanelDetailEntry("本地模型", "\(llm.name) · \(formatter.memory(llm.memoryBytes))"))
                                }
                            }()
                            if !entries.isEmpty { PanelDetailGrid(entries: entries) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        if settings.settings.panel.showsHistoryChart,
                           device.utilization != nil,
                           let series = PanelModule.gpu.historySeries {
                            HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                         settings: settings.settings.charts,
                                         tint: Design.Palette.metric(.gpu),
                                         band: Design.Palette.metric(.gpu).opacity(0.16),
                                         height: 68,
                                         range: $gpuRange)
                                .frame(width: 248)
                        }
                    }
                } else {
                    UnavailableNote(.failed("未检测到显卡设备"))
                }
            }
        }
    }

    private var diskDetailDrawer: some View {
        CockpitDrawerCard(title: "磁盘详情", accent: Design.Palette.secondaryText, onClose: { toggle(.disk) }) {
            MetricContent(engine.disk) { disk in
                HStack(alignment: .top, spacing: Design.Space.xl) {
                    VStack(alignment: .leading, spacing: Design.Space.s) {
                        ForEach(disk.volumes) { vol in
                            let total = Double(vol.totalBytes)
                            let rem = total > 0 ? Double(vol.availableBytes) / total : 0
                            let occ = vol.totalBytes > vol.availableBytes ? vol.totalBytes - vol.availableBytes : 0
                            let usedFrac = 1 - rem
                            let volTint: Color = {
                                if usedFrac >= 0.93 { return Design.Palette.critical }
                                if usedFrac >= 0.85 { return Design.Palette.warning }
                                return Design.Palette.secondaryText.opacity(0.75)
                            }()
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(vol.name).font(Design.Text.label).lineLimit(1)
                                    Spacer()
                                    Text("可用 \(formatter.storage(vol.availableBytes)) · 已用 \(formatter.storage(occ)) / \(formatter.storage(vol.totalBytes))")
                                        .font(Design.Text.caption.monospacedDigit())
                                        .foregroundStyle(Design.Palette.secondaryText)
                                }
                                CapacityBar(fraction: usedFrac, tint: volTint)
                            }
                        }
                        PanelDetailGrid(entries: [
                            PanelDetailEntry("读取", formatter.diskRate(disk.readBytesPerSecond)),
                            PanelDetailEntry("写入", formatter.diskRate(disk.writeBytesPerSecond)),
                        ])
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.disk.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.disk),
                                     band: Design.Palette.metric(.disk).opacity(0.16),
                                     height: 68,
                                     range: $diskRange)
                            .frame(width: 248)
                    }
                }
            }
        }
    }

    private var networkDetailDrawer: some View {
        CockpitDrawerCard(title: "网络详情", accent: Design.Palette.secondaryText, onClose: { toggle(.network) }) {
            MetricContent(engine.network) { network in
                HStack(alignment: .top, spacing: Design.Space.xl) {
                    VStack(alignment: .leading, spacing: Design.Space.s) {
                        var entries = [
                            PanelDetailEntry("下载速率", formatter.networkRate(network.downloadBytesPerSecond)),
                            PanelDetailEntry("上传速率", formatter.networkRate(network.uploadBytesPerSecond)),
                        ]
                        let _ = {
                            if let ip = network.localIPv4 {
                                entries.append(PanelDetailEntry("局域网 IP", ip))
                            } else if let name = network.primaryInterfaceName {
                                entries.append(PanelDetailEntry("网络接口", name))
                            }
                        }()
                        PanelDetailGrid(entries: entries)
                        if case .value(let pub) = network.publicIP {
                            ReadoutRow("公网 IP", pub)
                        }
                        if let wifi = network.wifi, let quality = wifi.signalQuality {
                            let sig = wifi.rssi.map { "\($0) dBm" } ?? MetricFormatter.unavailable
                            PanelBarRow(label: wifi.ssid ?? "Wi-Fi", value: sig,
                                        fraction: quality, tint: Design.Palette.metric(.network))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.network.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.network),
                                     band: Design.Palette.metric(.network).opacity(0.16),
                                     height: 68,
                                     range: $networkRange)
                            .frame(width: 248)
                    }
                }
            }
        }
    }

    private var thermalDetailDrawer: some View {
        CockpitDrawerCard(title: "温度与风扇详情", accent: Design.Palette.metric(.thermal), onClose: { toggle(.thermal) }) {
            MetricContent(engine.thermal) { thermal in
                HStack(alignment: .top, spacing: Design.Space.xl) {
                    VStack(alignment: .leading, spacing: Design.Space.s) {
                        var entries = [PanelDetailEntry("热压力", thermal.pressure.label)]
                        let _ = {
                            if let gpu = thermal.gpuCelsius {
                                entries.append(PanelDetailEntry("GPU 温度", formatter.temperature(gpu)))
                            }
                            for fan in thermal.fans {
                                entries.append(PanelDetailEntry(fan.name, formatter.rpm(fan.currentRPM)))
                            }
                        }()
                        PanelDetailGrid(entries: entries)
                        if let reason = thermal.sensorsUnavailableReason {
                            UnavailableNote(.unsupported(reason))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    if settings.settings.panel.showsHistoryChart,
                       thermal.cpuCelsius != nil,
                       let series = PanelModule.thermal.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.thermal),
                                     band: Design.Palette.metric(.thermal).opacity(0.16),
                                     height: 68,
                                     range: $thermalRange)
                            .frame(width: 248)
                    }
                }
            }
        }
    }

    private var powerCostDetailDrawer: some View {
        let general = settings.settings.general
        let liveWatts = engine.power.value?.systemWatts
        let dayAvgWatts = averageDaySystemWatts()
        // Use live draw for instantaneous estimate; show 24h average alongside when accumulated.
        let basisWatts = liveWatts ?? dayAvgWatts ?? 0

        return CockpitDrawerCard(title: "整机功耗与电费估算",
                                 accent: Design.Palette.metric(.power),
                                 onClose: {
                                     withAnimation(Design.Motion.respectingAccessibility(Design.Motion.disclosure)) {
                                         showPowerCostDrawer = false
                                         editingTariffInline = false
                                     }
                                 }) {
            HStack(alignment: .top, spacing: Design.Space.xl) {
                VStack(alignment: .leading, spacing: Design.Space.s) {
                    let dailyKWh = general.energyKWh(watts: basisWatts, hours: 24)
                    let dayCost = general.formattedEnergyCost(watts: basisWatts, hours: 24)
                    let monthCost = general.formattedEnergyCost(watts: basisWatts, hours: 24 * 30)
                    let avgText = dayAvgWatts.map { formatter.watts($0) } ?? "采集中"

                    PanelDetailGrid(entries: [
                        PanelDetailEntry("实时整机功耗", liveWatts.map { formatter.watts($0) } ?? MetricFormatter.unavailable),
                        PanelDetailEntry("24h 均值功耗", avgText),
                        PanelDetailEntry("按当前日耗", "\(dayCost)/天 (\(String(format: "%.2f", dailyKWh)) 度)"),
                        PanelDetailEntry("按当前月估", "\(monthCost)/月"),
                    ])

                    if let dayAvgWatts {
                        let avgDayCost = general.formattedEnergyCost(watts: dayAvgWatts, hours: 24)
                        let avgMonthCost = general.formattedEnergyCost(watts: dayAvgWatts, hours: 24 * 30)
                        Text("按 24h 均值估算：\(avgDayCost)/天 · \(avgMonthCost)/月")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }

                    // Inline tariff bar (1-click switch or custom rate right in the drawer)
                    HStack(spacing: 6) {
                        Text("电价 \(general.formattedTariffRate)")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(Design.Palette.secondaryText)
                        Button {
                            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                                editingTariffInline.toggle()
                                if editingTariffInline {
                                    inlineCurrencyText = general.electricityCurrencySymbol
                                    inlineRateText = String(format: "%.4f", general.electricityRatePerKWh)
                                }
                            }
                        } label: {
                            Text(editingTariffInline ? "完成" : "调整电价")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Design.Palette.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Design.Palette.accent.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        Spacer(minLength: 0)
                    }

                    if editingTariffInline {
                        inlineTariffEditor(general: general)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                if settings.settings.panel.showsHistoryChart {
                    HistoryChart(ModuleHistory(.systemWatts),
                                 history: engine.history,
                                 day: engine.dayHistory,
                                 settings: settings.settings.charts,
                                 tint: Design.Palette.metric(.power),
                                 band: Design.Palette.metric(.power).opacity(0.16),
                                 height: 76,
                                 range: $powerCostRange)
                        .frame(width: 248)
                }
            }
        }
    }

    private func inlineTariffEditor(general: GeneralSettings) -> some View {
        let presets = Array(ElectricityTariffPreset.all.prefix(4))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(presets) { preset in
                    tariffPresetChip(preset, general: general)
                }
            }

            HStack(spacing: 6) {
                Text("货币")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Design.Palette.tertiaryText)
                TextField("S$", text: $inlineCurrencyText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5))
                    .frame(width: 44)
                    .onSubmit { applyInlineTariff() }
                Text("单价/kWh")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Design.Palette.tertiaryText)
                TextField("0.3116", text: $inlineRateText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5).monospacedDigit())
                    .frame(width: 70)
                    .onSubmit { applyInlineTariff() }
                Button("应用") { applyInlineTariff() }
                    .font(.system(size: 9.5, weight: .semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(.top, 2)
    }

    private func tariffPresetChip(_ preset: ElectricityTariffPreset, general: GeneralSettings) -> some View {
        let isMatch = abs(general.electricityRatePerKWh - preset.ratePerKWh) < 0.0005
            && general.electricityCurrencySymbol == preset.currencySymbol
        let shortName = String(preset.name.prefix(4))
        let rateStr = String(format: preset.ratePerKWh >= 10 ? "%.0f" : "%.2f", preset.ratePerKWh)
        let label = "\(shortName) \(preset.currencySymbol)\(rateStr)"
        return Button {
            settings.update {
                $0.general.electricityRatePerKWh = preset.ratePerKWh
                $0.general.electricityCurrencySymbol = preset.currencySymbol
            }
            inlineCurrencyText = preset.currencySymbol
            inlineRateText = String(format: "%.4f", preset.ratePerKWh)
        } label: {
            Text(label)
                .font(.system(size: 9.5, weight: isMatch ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isMatch ? Design.Palette.primaryText : Design.Palette.secondaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isMatch ? Design.Palette.accent.opacity(0.22) : Design.Palette.track.opacity(0.55))
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    private func applyInlineTariff() {
        let cleaned = inlineRateText.trimmingCharacters(in: .whitespaces)
        if let parsed = Double(cleaned), parsed >= 0, parsed <= 1000 {
            let sym = inlineCurrencyText.trimmingCharacters(in: .whitespaces)
            settings.update {
                $0.general.electricityRatePerKWh = parsed
                if !sym.isEmpty { $0.general.electricityCurrencySymbol = String(sym.prefix(6)) }
            }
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

    private var batteryDetailDrawer: some View {
        let title = (engine.power.value?.accessories.isEmpty == false) ? "电池与外设详情" : "电池与电源详情"
        return CockpitDrawerCard(title: title, accent: Design.Palette.metric(.power), onClose: { toggle(.battery) }) {
            MetricContent(engine.power) { power in
                HStack(alignment: .top, spacing: Design.Space.xl) {
                    VStack(alignment: .leading, spacing: Design.Space.s) {
                        if let name = power.adapterName {
                            ReadoutRow("电源适配器", name)
                        } else if let watts = power.adapterWatts {
                            ReadoutRow("电源适配器", "\(formatter.count(watts)) W")
                        }
                        var entries: [PanelDetailEntry] = []
                        let _ = {
                            if let h = power.healthPercent { entries.append(PanelDetailEntry("健康度", formatter.percentValue(h))) }
                            if let c = power.cycleCount { entries.append(PanelDetailEntry("循环次数", formatter.count(c))) }
                        }()
                        if !entries.isEmpty { PanelDetailGrid(entries: entries) }
                        if !power.accessories.isEmpty {
                            ForEach(power.accessories) { acc in
                                PanelBarRow(label: acc.name,
                                            value: formatter.percentValue(acc.percent),
                                            fraction: acc.percent / 100.0,
                                            tint: acc.percent <= 20 ? Design.Palette.warning : Design.Palette.metric(.memory))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    if settings.settings.panel.showsHistoryChart,
                       power.hasBattery, power.percentage != nil,
                       let series = PanelModule.battery.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.power),
                                     band: Design.Palette.metric(.power).opacity(0.16),
                                     height: 68,
                                     range: $batteryRange)
                            .frame(width: 248)
                    }
                }
            }
        }
    }

    private var systemDetailDrawer: some View {
        CockpitDrawerCard(title: "本机系统信息", accent: Design.Palette.secondaryText, onClose: { toggle(.system) }) {
            MetricContent(engine.system) { system in
                HStack(spacing: Design.Space.xl) {
                    PanelCopyRow("机型", system.modelName)
                    PanelCopyRow("芯片", system.chipName)
                    PanelCopyRow(system.osName, system.osVersion)
                }
            }
        }
    }
}

// MARK: - Cockpit Building Blocks

private struct CockpitStaticCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, Design.Space.l)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedBentoCard(cornerRadius: Design.Radius.card, isInteractive: true)
    }
}

private struct CockpitCardButton<Content: View>: View {
    let isSelected: Bool
    let accent: Color
    var ambientGlow: Color? = nil
    var shortcutHint: String? = nil
    let action: () -> Void
    @ViewBuilder var content: Content

    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)

        return Button(action: action) {
            content
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .frostedBentoCard(accent: ambientGlow ?? (isSelected ? accent : nil),
                                  cornerRadius: Design.Radius.card,
                                  isSelected: isSelected,
                                  isInteractive: true)
                .overlay(alignment: .topTrailing) {
                    if let shortcutHint, isHovering {
                        Text(shortcutHint)
                            .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(Design.Palette.track.opacity(0.75))
                            )
                            .padding(.top, 8)
                            .padding(.trailing, 22)
                            .transition(.opacity)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .onHover { hovering in
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                isHovering = hovering
            }
        }
    }
}

private struct CockpitDrawerCard<Content: View>: View {
    let title: String
    let accent: Color
    let onClose: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Space.s) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Design.Palette.secondaryText)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
            content
        }
        .padding(.horizontal, Design.Space.l)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedBentoCard(accent: accent, cornerRadius: Design.Radius.card, isSelected: true, isInteractive: true)
    }
}

private struct AuxiliaryPill: View {
    let symbol: String
    let label: String
    let value: String
    let alertTint: Color?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(alertTint ?? Design.Palette.tertiaryText)
                Text(value)
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(alertTint ?? Design.Palette.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected || isHovering ? Design.Palette.wellHoverFill : Design.Palette.wellFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isSelected
                                  ? (alertTint ?? Design.Palette.accent).opacity(0.50)
                                  : (alertTint?.opacity(0.32) ?? Color.clear),
                                  lineWidth: isSelected ? 0.9 : Design.Space.hairline)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .onHover { hovering in
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                isHovering = hovering
            }
        }
        .help("点击查看\(label)详情")
    }
}

private struct SparklineScrub: Equatable {
    let index: Int
    let value: Double
    let ageSeconds: TimeInterval
}

/// Frameless live sparkline for Hero Cards — zero axes at rest, interactive hover
/// crosshair + glowing point on scrub.
private struct HeroSparkline: View {
    let samples: SampleRing
    let sampleInterval: TimeInterval
    let tint: Color
    let height: CGFloat
    @Binding var scrub: SparklineScrub?

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let slice = Array(samples.values.suffix(40))
            if slice.count >= 2, rect.width > 2, rect.height > 2 {
                let points = plotPoints(values: slice, in: rect)
                let linePath = smoothPath(points)
                let fillPath = areaPath(linePath: linePath, points: points, bottom: rect.maxY)
                Canvas(rendersAsynchronously: true) { ctx, _ in
                    ctx.fill(fillPath, with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.24), tint.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: rect.minY),
                        endPoint: CGPoint(x: 0, y: rect.maxY)
                    ))
                    ctx.stroke(linePath, with: .color(tint),
                               style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                    if let scrub, scrub.index >= 0, scrub.index < points.count {
                        let pt = points[scrub.index]
                        var line = Path()
                        line.move(to: CGPoint(x: pt.x, y: rect.minY))
                        line.addLine(to: CGPoint(x: pt.x, y: rect.maxY))
                        ctx.stroke(line, with: .color(tint.opacity(0.45)), lineWidth: 0.75)
                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 2.5, y: pt.y - 2.5, width: 5, height: 5)),
                                 with: .color(tint))
                    } else if let last = points.last {
                        ctx.fill(Path(ellipseIn: CGRect(x: last.x - 4, y: last.y - 4, width: 8, height: 8)),
                                 with: .color(tint.opacity(0.26)))
                        ctx.fill(Path(ellipseIn: CGRect(x: last.x - 1.75, y: last.y - 1.75, width: 3.5, height: 3.5)),
                                 with: .color(tint))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let fraction = min(max(location.x / rect.width, 0), 1)
                        let idx = Int((fraction * CGFloat(slice.count - 1)).rounded())
                        let clampedIdx = min(max(idx, 0), slice.count - 1)
                        let stepsAgo = (slice.count - 1) - clampedIdx
                        scrub = SparklineScrub(
                            index: clampedIdx,
                            value: Double(min(max(slice[clampedIdx], 0), 1)),
                            ageSeconds: Double(stepsAgo) * max(sampleInterval, 1)
                        )
                    case .ended:
                        scrub = nil
                    }
                }
            } else {
                Rectangle()
                    .fill(Design.Palette.track)
                    .frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func plotPoints(values: [Float], in rect: CGRect) -> [CGPoint] {
        let count = values.count
        let stepX = rect.width / CGFloat(max(count - 1, 1))
        let padY: CGFloat = 1.5
        let usableH = max(rect.height - padY * 2, 1)
        return values.enumerated().map { idx, raw in
            let clamped = CGFloat(min(max(raw, 0), 1))
            return CGPoint(x: CGFloat(idx) * stepX,
                           y: rect.maxY - padY - clamped * usableH)
        }
    }

    private func smoothPath(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for index in 1..<points.count {
            let prev = points[index - 1]
            let curr = points[index]
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            path.addQuadCurve(to: mid, control: prev)
            if index == points.count - 1 {
                path.addLine(to: curr)
            }
        }
        return path
    }

    private func areaPath(linePath: Path, points: [CGPoint], bottom: CGFloat) -> Path {
        var area = linePath
        guard let first = points.first, let last = points.last else { return area }
        area.addLine(to: CGPoint(x: last.x, y: bottom))
        area.addLine(to: CGPoint(x: first.x, y: bottom))
        area.closeSubpath()
        return area
    }
}
