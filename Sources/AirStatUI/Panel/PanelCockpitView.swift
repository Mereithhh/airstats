import SwiftUI
import AppKit
import AirStatKit

/// Focused 3-column Hero Cockpit mirroring the menu bar (`CPU` · `内存` · `GPU`):
/// 1. Top 3-Column Hero Bento (CPU / Memory / GPU — balanced Pro Instrument palette)
/// 2. Full-Width Per-Core Utilization Matrix (cohesive blue family, zero-jitter hover)
/// 3. Top 4 Processes (instant CPU / Memory / Disk / Energy toggle)
/// 4. Quiet Single-Row Auxiliary Bar (Disk / Thermal / Network / Battery — click for drawers)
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

    private var formatter: MetricFormatter {
        MetricFormatter(settings: settings.settings.general)
    }

    private func isExpanded(_ module: PanelModule) -> Bool {
        let collapsed = layout?.collapsedModulesOverride ?? settings.settings.panel.collapsedModules
        return !collapsed.contains(module)
    }

    private func toggle(_ module: PanelModule) {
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

    private var showsBattery: Bool {
        guard let power = engine.power.value else { return false }
        return power.hasBattery || !power.accessories.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Space.m) {
            headerStrip

            // Tier 1: 3-Column Hero Bento (CPU | Memory | GPU)
            HStack(alignment: .top, spacing: 6) {
                cpuHeroCard
                memoryHeroCard
                gpuHeroCard
            }
            .fixedSize(horizontal: false, vertical: true)

            if isExpanded(.cpu) { cpuDetailDrawer.transition(.disclosure) }
            if isExpanded(.memory) { memoryDetailDrawer.transition(.disclosure) }
            if isExpanded(.gpu) { gpuDetailDrawer.transition(.disclosure) }

            // Tier 2: Full-width Per-Core Matrix (always visible, zero-jitter hover)
            perCoreCard

            // Tier 3: Top 4 Processes (zero-click culprit ranking)
            topProcessesCard

            // Tier 4: Quiet Single-Row Auxiliary Strip (Disk / Temp / Net / Battery on demand)
            auxiliaryStrip

            if isExpanded(.disk) { diskDetailDrawer.transition(.disclosure) }
            if isExpanded(.thermal) { thermalDetailDrawer.transition(.disclosure) }
            if isExpanded(.network) { networkDetailDrawer.transition(.disclosure) }
            if showsBattery && isExpanded(.battery) { batteryDetailDrawer.transition(.disclosure) }
            if isExpanded(.system) { systemDetailDrawer.transition(.disclosure) }
        }
        .environment(\.metricFormatter, formatter)
        .environment(\.isDisclosureInProgress, layout?.isDisclosureTransitionActive == true)
    }

    // MARK: - Top Header Strip

    @ViewBuilder
    private var headerStrip: some View {
        if let system = engine.system.value {
            HStack(spacing: Design.Space.s) {
                Text(system.chipName.isEmpty ? system.modelName : system.chipName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: Design.Space.s)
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
                .help("查看本机信息")
            }
            .padding(.horizontal, Design.Space.xs)
        }
    }

    // MARK: - Tier 1: 3-Column Hero Bento (CPU | Memory | GPU)

    private var cpuHeroCard: some View {
        let cpu = engine.cpu.value
        let busy = cpu?.total.busy ?? 0
        let user = cpu.map { max(0, min(1, $0.total.user + $0.total.nice)) } ?? 0
        let sys = cpu.map { max(0, min(1 - user, $0.total.system)) } ?? 0
        let baseTint = Design.Palette.metric(.cpu)
        let activeTint = Design.Palette.loadTint(for: busy, base: baseTint)
        let expanded = isExpanded(.cpu)

        return CockpitCardButton(isSelected: expanded, accent: activeTint, action: { toggle(.cpu) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(activeTint).frame(width: 6, height: 6)
                    Text("CPU")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(cpu.map { formatter.percent($0.total.busy) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .foregroundStyle(busy >= 0.88 ? Design.Palette.critical : Design.Palette.primaryText)
                    .lineLimit(1)
                    .contentTransition(.numericText())

                HeroSparkline(samples: engine.history[.cpuTotal], tint: activeTint, height: 18)

                Text("用户 \(formatter.percent(user)) · 系统 \(formatter.percent(sys))")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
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

        return CockpitCardButton(isSelected: expanded, accent: pressureTint, action: { toggle(.memory) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(pressureTint).frame(width: 6, height: 6)
                    Text("内存")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(memory.map { formatter.memory($0.usedBytes) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .foregroundStyle(memory?.memoryPressure == .critical
                                     ? Design.Palette.critical : Design.Palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.numericText())

                VStack(alignment: .leading, spacing: 0) {
                    if let memory {
                        StackedCompositionBar(CompositionSegment.memory(memory),
                                              format: .memoryBytes,
                                              title: "内存分布",
                                              barHeight: 6,
                                              showsLegend: false)
                    } else {
                        Color.clear.frame(height: 6)
                    }
                }
                .frame(height: 18, alignment: .center)

                if let memory {
                    Text("共 \(formatter.memory(memory.totalBytes)) · \(memory.memoryPressure.label)")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(memory.memoryPressure == .normal
                                         ? Design.Palette.tertiaryText : pressureTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text(MetricFormatter.unavailable)
                        .font(.system(size: 9.5))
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

        return CockpitCardButton(isSelected: expanded, accent: activeTint, action: { toggle(.gpu) }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(activeTint).frame(width: 6, height: 6)
                    Text("GPU")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Design.Palette.quaternaryText)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }

                Text(gpu?.utilization.map { formatter.percent($0) } ?? MetricFormatter.unavailable)
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .foregroundStyle(util >= 0.88 ? Design.Palette.critical : Design.Palette.primaryText)
                    .lineLimit(1)
                    .contentTransition(.numericText())

                HeroSparkline(samples: engine.history[.gpuUtilization], tint: activeTint, height: 18)

                if let used = gpu?.vramUsedBytes {
                    Text("占用 \(formatter.memory(used))")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text(gpu?.name ?? MetricFormatter.unavailable)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Design.Palette.tertiaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Tier 2: Full-Width Per-Core Matrix

    @ViewBuilder
    private var perCoreCard: some View {
        if let cpu = engine.cpu.value, !cpu.perCore.isEmpty {
            let efficiency = cores(cpu, of: .efficiency)
            let performance = cores(cpu, of: .performance)
            let pTint = Design.Palette.metric(.cpu)
            let eTint = Design.Palette.efficiencyCore

            CockpitStaticCard {
                if efficiency.isEmpty || performance.isEmpty {
                    PanelCoreClusterSection(
                        title: "核心利用率",
                        badge: "\(cpu.perCore.count) 核",
                        prefix: "C",
                        loads: cpu.perCore,
                        busy: cpu.total.busy,
                        tint: pTint
                    )
                } else {
                    VStack(alignment: .leading, spacing: Design.Space.m) {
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
        }
    }

    private func cores(_ cpu: CPUSnapshot, of kind: CoreKind) -> [CPULoad] {
        guard cpu.coreKinds.count == cpu.perCore.count else { return [] }
        return zip(cpu.perCore, cpu.coreKinds).compactMap { $0.1 == kind ? $0.0 : nil }
    }

    // MARK: - Tier 3: Top 4 Processes

    private var topProcessesCard: some View {
        let sortKey = settings.settings.panel.processSort
        return CockpitStaticCard {
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                HStack(spacing: Design.Space.s) {
                    Text("热门进程")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Design.Palette.secondaryText)
                    if let count = engine.processes.value?.totalProcessCount {
                        Text("\(formatter.count(count))")
                            .font(Design.Text.micro.monospacedDigit())
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Design.Palette.track.opacity(0.7), in: Capsule())
                    }
                    Spacer(minLength: Design.Space.s)
                    QuietSegmentedControl(
                        selection: Binding(get: { sortKey },
                                           set: { key in settings.update { $0.panel.processSort = key } }),
                        options: PanelSettings.processSortOptions.map { ($0, $0.label) },
                        accessibilityLabel: "排序方式"
                    )
                }
                .padding(.bottom, Design.Space.xxs)

                MetricContent(engine.processes) { snapshot in
                    let ranked = topProcesses(snapshot, by: sortKey)
                    if ranked.isEmpty {
                        Text(sortKey == .diskIO ? "当前无磁盘读写活动" : "暂无读数")
                            .font(Design.Text.caption)
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .padding(.vertical, Design.Space.xs)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(ranked) { process in
                                processRow(process, sortKey: sortKey)
                            }
                        }
                    }
                }
            }
        }
    }

    private func topProcesses(_ snapshot: ProcessSnapshot, by sortKey: ProcessSortKey) -> [ProcessRow] {
        let sorted = snapshot.processes.sorted { a, b in
            switch sortKey {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.memoryBytes > b.memoryBytes
            case .energy: return (a.powerWatts ?? 0) > (b.powerWatts ?? 0)
            case .diskIO: return diskTotal(a) > diskTotal(b)
            case .networkIO, .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .pid: return a.pid < b.pid
            }
        }
        let filtered = sorted.filter { p in
            switch sortKey {
            case .diskIO: return diskTotal(p) > 0
            case .energy: return (p.powerWatts ?? 0) >= 0.0005
            default: return true
            }
        }
        return Array(filtered.prefix(PanelSettings.processRowCount))
    }

    private func diskTotal(_ p: ProcessRow) -> Double {
        (p.diskReadBytesPerSecond ?? 0) + (p.diskWriteBytesPerSecond ?? 0)
    }

    private func processRow(_ process: ProcessRow, sortKey: ProcessSortKey) -> some View {
        let value: String = {
            switch sortKey {
            case .cpu, .name, .pid: return formatter.unclampedPercent(process.cpuPercent)
            case .memory: return formatter.memory(process.memoryBytes)
            case .energy: return formatter.processPower(process.powerWatts)
            case .diskIO: return formatter.diskRate(diskTotal(process))
            case .networkIO: return MetricFormatter.unavailable
            }
        }()
        let highlight = (sortKey == .cpu && process.cpuPercent >= 80)

        return HStack(spacing: Design.Space.s) {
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
                .font(Design.Text.body)
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Design.Space.m)
            Text(value)
                .font(Design.Text.value)
                .foregroundStyle(highlight ? Design.Palette.warning : Design.Palette.secondaryText)
                .lineLimit(1)
                .frame(width: 58, alignment: .trailing)
        }
    }

    // MARK: - Tier 4: Quiet Single-Row Auxiliary Strip

    private var auxiliaryStrip: some View {
        let root = engine.disk.value?.rootVolume
        let diskText = root.map { "\(formatter.storage($0.availableBytes)) 可用" } ?? MetricFormatter.unavailable
        let diskAlert: Color? = {
            guard let f = root?.usedFraction else { return nil }
            if f >= 0.93 { return Design.Palette.critical }
            if f >= 0.85 { return Design.Palette.warning }
            return nil
        }()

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

        let net = engine.network.value
        let netText = net.map { "↓ \(formatter.menuBarNetworkRate($0.downloadBytesPerSecond, compact: true))" }
            ?? MetricFormatter.unavailable
        let netAlert: Color? = (net?.connectionType == ConnectionType.none) ? Design.Palette.critical : nil

        return HStack(spacing: 6) {
            AuxiliaryPill(symbol: "internaldrive", label: "磁盘", value: diskText,
                          alertTint: diskAlert, isSelected: isExpanded(.disk)) { toggle(.disk) }
            AuxiliaryPill(symbol: "thermometer.medium", label: "温度", value: tempText,
                          alertTint: tempAlert, isSelected: isExpanded(.thermal)) { toggle(.thermal) }
            AuxiliaryPill(symbol: "network", label: "网络", value: netText,
                          alertTint: netAlert, isSelected: isExpanded(.network)) { toggle(.network) }
            if showsBattery {
                let pct = engine.power.value?.percentage.map { formatter.percentValue($0) } ?? "电源"
                let batAlert: Color? = {
                    guard let p = engine.power.value, p.hasBattery, let v = p.percentage else { return nil }
                    if !p.isCharging && v <= 20 { return Design.Palette.critical }
                    return nil
                }()
                AuxiliaryPill(symbol: "battery.100", label: "电量", value: pct,
                              alertTint: batAlert, isSelected: isExpanded(.battery)) { toggle(.battery) }
            }
        }
    }

    // MARK: - Expandable Detail Drawers (On-Demand)

    private var cpuDetailDrawer: some View {
        CockpitDrawerCard(title: "处理器详情", accent: Design.Palette.metric(.cpu), onClose: { toggle(.cpu) }) {
            MetricContent(engine.cpu) { cpu in
                VStack(alignment: .leading, spacing: Design.Space.s) {
                    PanelDetailGrid(entries: [
                        PanelDetailEntry("系统负载", [cpu.loadAverage.one, cpu.loadAverage.five, cpu.loadAverage.fifteen]
                            .map { formatter.fixed($0, decimals: 1) }.joined(separator: " · ")),
                        PanelDetailEntry("线程数", formatter.count(cpu.threadCount)),
                    ])
                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.cpu.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.cpu),
                                     band: Design.Palette.metric(.cpu).opacity(0.16),
                                     range: $cpuRange)
                    }
                }
            }
        }
    }

    private var memoryDetailDrawer: some View {
        CockpitDrawerCard(title: "内存详情", accent: Design.Palette.metric(.memory), onClose: { toggle(.memory) }) {
            MetricContent(engine.memory) { memory in
                VStack(alignment: .leading, spacing: Design.Space.s) {
                    PanelSegmentLegend(segments: CompositionSegment.memory(memory), format: .memoryBytes)
                    PanelDetailGrid(entries: [
                        PanelDetailEntry("交换内存", formatter.memory(memory.swapUsedBytes)),
                        PanelDetailEntry("物理内存", formatter.memory(memory.totalBytes)),
                    ])
                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.memory.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.memory),
                                     band: Design.Palette.metric(.memory).opacity(0.16),
                                     range: $memoryRange)
                    }
                }
            }
        }
    }

    private var gpuDetailDrawer: some View {
        CockpitDrawerCard(title: "显卡 GPU 详情", accent: Design.Palette.metric(.gpu), onClose: { toggle(.gpu) }) {
            MetricContent(engine.gpu) { gpu in
                if let device = gpu.primary {
                    VStack(alignment: .leading, spacing: Design.Space.s) {
                        if let used = device.vramUsedBytes, let total = device.vramTotalBytes, total > 0 {
                            PanelBarRow(label: device.memoryLabel,
                                        value: "\(formatter.memory(used)) / \(formatter.memory(total))",
                                        fraction: Double(used) / Double(total),
                                        tint: Design.Palette.metric(.gpu))
                        }
                        var entries: [PanelDetailEntry] = []
                        let _ = {
                            if let r = device.rendererUtilization {
                                entries.append(PanelDetailEntry("渲染器", formatter.percent(r)))
                            }
                            if let t = device.tilerUtilization {
                                entries.append(PanelDetailEntry("平铺器", formatter.percent(t)))
                            }
                        }()
                        if !entries.isEmpty { PanelDetailGrid(entries: entries) }
                        if settings.settings.panel.showsHistoryChart,
                           device.utilization != nil,
                           let series = PanelModule.gpu.historySeries {
                            HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                         settings: settings.settings.charts,
                                         tint: Design.Palette.metric(.gpu),
                                         band: Design.Palette.metric(.gpu).opacity(0.16),
                                         range: $gpuRange)
                        }
                    }
                } else {
                    UnavailableNote(.failed("未检测到显卡设备"))
                }
            }
        }
    }

    private var networkDetailDrawer: some View {
        CockpitDrawerCard(title: "网络详情", accent: Design.Palette.secondaryText, onClose: { toggle(.network) }) {
            MetricContent(engine.network) { network in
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
                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.network.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.network),
                                     band: Design.Palette.metric(.network).opacity(0.16),
                                     range: $networkRange)
                    }
                }
            }
        }
    }

    private var diskDetailDrawer: some View {
        CockpitDrawerCard(title: "磁盘详情", accent: Design.Palette.secondaryText, onClose: { toggle(.disk) }) {
            MetricContent(engine.disk) { disk in
                VStack(alignment: .leading, spacing: Design.Space.s) {
                    ForEach(disk.volumes) { vol in
                        let total = Double(vol.totalBytes)
                        let rem = total > 0 ? Double(vol.availableBytes) / total : 0
                        let occ = vol.totalBytes > vol.availableBytes ? vol.totalBytes - vol.availableBytes : 0
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(vol.name).font(Design.Text.label).lineLimit(1)
                                Spacer()
                                Text("\(formatter.storage(occ)) / \(formatter.storage(vol.totalBytes))")
                                    .font(Design.Text.caption.monospacedDigit())
                                    .foregroundStyle(Design.Palette.secondaryText)
                            }
                            CapacityBar(fraction: 1 - rem, tint: Design.Palette.metric(.disk))
                        }
                    }
                    PanelDetailGrid(entries: [
                        PanelDetailEntry("读取", formatter.diskRate(disk.readBytesPerSecond)),
                        PanelDetailEntry("写入", formatter.diskRate(disk.writeBytesPerSecond)),
                    ])
                    if settings.settings.panel.showsHistoryChart, let series = PanelModule.disk.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.disk),
                                     band: Design.Palette.metric(.disk).opacity(0.16),
                                     range: $diskRange)
                    }
                }
            }
        }
    }

    private var thermalDetailDrawer: some View {
        CockpitDrawerCard(title: "温度与风扇详情", accent: Design.Palette.metric(.thermal), onClose: { toggle(.thermal) }) {
            MetricContent(engine.thermal) { thermal in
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
                    if settings.settings.panel.showsHistoryChart,
                       thermal.cpuCelsius != nil,
                       let series = PanelModule.thermal.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.thermal),
                                     band: Design.Palette.metric(.thermal).opacity(0.16),
                                     range: $thermalRange)
                    }
                }
            }
        }
    }

    private var batteryDetailDrawer: some View {
        CockpitDrawerCard(title: "电池与电源详情", accent: Design.Palette.metric(.power), onClose: { toggle(.battery) }) {
            MetricContent(engine.power) { power in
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
                    if settings.settings.panel.showsHistoryChart,
                       power.hasBattery, power.percentage != nil,
                       let series = PanelModule.battery.historySeries {
                        HistoryChart(series, history: engine.history, day: engine.dayHistory,
                                     settings: settings.settings.charts,
                                     tint: Design.Palette.metric(.power),
                                     band: Design.Palette.metric(.power).opacity(0.16),
                                     range: $batteryRange)
                    }
                }
            }
        }
    }

    private var systemDetailDrawer: some View {
        CockpitDrawerCard(title: "本机系统信息", accent: Design.Palette.secondaryText, onClose: { toggle(.system) }) {
            MetricContent(engine.system) { system in
                VStack(alignment: .leading, spacing: Design.Space.xxs) {
                    PanelCopyRow("机型", system.modelName)
                    HStack(spacing: Design.Space.xl) {
                        PanelCopyRow("芯片", system.chipName)
                        PanelCopyRow(system.osName, system.osVersion)
                    }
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
            .background(
                RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                    .fill(Design.Palette.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                    .strokeBorder(Design.Palette.cardBorder, lineWidth: Design.Space.hairline)
            )
    }
}

private struct CockpitCardButton<Content: View>: View {
    let isSelected: Bool
    let accent: Color
    let action: () -> Void
    @ViewBuilder var content: Content

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                        .fill(isHovering ? Design.Palette.track.opacity(0.45) : Design.Palette.cardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                        .strokeBorder(isSelected ? accent.opacity(0.55) : Design.Palette.cardBorder,
                                      lineWidth: isSelected ? 1 : Design.Space.hairline)
                )
                .contentShape(RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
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
            }
            content
        }
        .padding(.horizontal, Design.Space.l)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                .fill(Design.Palette.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                .strokeBorder(accent.opacity(0.32), lineWidth: Design.Space.hairline)
        )
    }
}

/// Compact quiet pill for secondary metrics at the bottom of the cockpit.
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
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(alertTint ?? Design.Palette.tertiaryText)
                Text(value)
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(alertTint ?? Design.Palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovering ? Design.Palette.track.opacity(0.55) : Design.Palette.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isSelected
                                  ? (alertTint ?? Design.Palette.accent).opacity(0.55)
                                  : (alertTint?.opacity(0.32) ?? Design.Palette.cardBorder),
                                  lineWidth: isSelected ? 1 : Design.Space.hairline)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Design.Motion.respectingAccessibility(Design.Motion.hover)) {
                isHovering = hovering
            }
        }
        .help("点击查看\(label)详情")
    }
}

/// Frameless live sparkline for Hero Cards — zero axes, zero labels, pure visual pulse.
private struct HeroSparkline: View {
    let samples: SampleRing
    let tint: Color
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let values = samples.values
            if values.count >= 2, rect.width > 2, rect.height > 2 {
                let points = plotPoints(values: values, in: rect)
                let linePath = smoothPath(points)
                let fillPath = areaPath(linePath: linePath, points: points, bottom: rect.maxY)
                ZStack {
                    PlotShape(fillPath)
                        .fill(LinearGradient(
                            colors: [tint.opacity(0.24), tint.opacity(0.02)],
                            startPoint: .top, endPoint: .bottom
                        ))
                    PlotShape(linePath)
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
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
        let slice = values.suffix(40)
        let count = slice.count
        let stepX = rect.width / CGFloat(max(count - 1, 1))
        let padY: CGFloat = 1.5
        let usableH = max(rect.height - padY * 2, 1)
        return slice.enumerated().map { idx, raw in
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
