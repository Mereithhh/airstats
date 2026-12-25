import SwiftUI
import AirStatKit

/// The second-look content of every module.
///
/// Split from `PanelModuleView` so the module shell — header, disclosure, hover,
/// accessibility — stays readable next to nine bodies of metric-specific layout.
extension PanelModuleView {

    @ViewBuilder
    var detail: some View {
        switch module {
        case .cpu:       cpuDetail
        case .memory:    memoryDetail
        case .gpu:       gpuDetail
        case .network:   networkDetail
        case .disk:      diskDetail
        case .battery:   batteryDetail
        case .thermal:   thermalDetail
        case .processes: processesDetail
        case .system:    systemDetail
        }
    }

    /// The history chart under a module's rows, when the module has a series and the
    /// user has not switched the charts off.
    ///
    /// Under the rows rather than over them: the rows are what the module is for, and
    /// the chart is the same headline value the header already shows, spread over
    /// time. `available` lets a module withhold the chart when the series behind it
    /// cannot exist on this machine, a battery chart on a desktop being the case.
    @ViewBuilder
    func history(available: Bool = true) -> some View {
        if available, settings.settings.panel.showsHistoryChart,
           let series = module.historySeries {
            HistoryChart(series,
                         history: engine.history,
                         day: engine.dayHistory,
                         settings: settings.settings.charts,
                         tint: chartTint,
                         band: bandTint,
                         range: $historyRange)

                .padding(.top, Design.Space.s)
        }
    }

    /// Detail when the module is open, and the reason when the metric is unavailable.
    ///
    /// A failure is shown whether or not the module is collapsed: for a module that
    /// has no value, the explanation *is* the summary, and hiding it would leave a
    /// header with a blank space where the number belongs.
    @ViewBuilder
    private func section<V: Sendable & Equatable, C: View>(
        _ state: MetricState<V>,
        @ViewBuilder content: @escaping (V) -> C
    ) -> some View {
        if isExpanded {
            // The transition lives here, on the view that is actually inserted and
            // removed. On the container in `PanelModuleView` it applied to nothing.
            MetricContent(state) { content($0) }
                .transition(.disclosure)
        } else if let failure = state.failure {
            UnavailableNote(failure)
        }
    }

    // MARK: CPU

    private var cpuDetail: some View {
        section(engine.cpu) { cpu in
            VStack(alignment: .leading, spacing: Design.Space.m) {
                cpuBreakdownBar(cpu)
                coreClusters(cpu)
                PanelDetailGrid(entries: [
                    PanelDetailEntry("系统负载", loadAverage(cpu.loadAverage)),
                    PanelDetailEntry("线程数", formatter.count(cpu.threadCount)),
                ])
                history()
            }
        }
    }

    private func cpuBreakdownBar(_ cpu: CPUSnapshot) -> some View {
        let userFrac = max(0, min(1, cpu.total.user + cpu.total.nice))
        let sysFrac = max(0, min(1 - userFrac, cpu.total.system))
        let idleFrac = max(0, 1 - userFrac - sysFrac)
        let segments = [
            CompositionSegment(id: "user", label: "用户", value: userFrac, tint: Color(nsColor: .systemBlue)),
            CompositionSegment(id: "system", label: "系统", value: sysFrac, tint: Color(nsColor: .systemOrange)),
            CompositionSegment(id: "idle", label: "空闲", value: idleFrac, tint: Design.Palette.track, isRemainder: true),
        ]
        return VStack(alignment: .leading, spacing: Design.Space.xs) {
            StackedCompositionBar(segments, format: .fraction, title: "CPU 占比",
                                  barHeight: 5, showsLegend: false)
            HStack(spacing: Design.Space.l) {
                cpuLegendDot(color: Color(nsColor: .systemBlue), title: "用户", value: formatter.percent(userFrac))
                cpuLegendDot(color: Color(nsColor: .systemOrange), title: "系统", value: formatter.percent(sysFrac))
                Spacer(minLength: 0)
                Text("空闲 \(formatter.percent(idleFrac))")
                    .font(Design.Text.caption.monospacedDigit())
                    .foregroundStyle(Design.Palette.tertiaryText)
            }
        }
    }

    private func cpuLegendDot(color: Color, title: String, value: String) -> some View {
        HStack(spacing: Design.Space.xs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
                .font(Design.Text.caption)
                .foregroundStyle(Design.Palette.secondaryText)
            Text(value)
                .font(Design.Text.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(Design.Palette.primaryText)
        }
    }

    @ViewBuilder
    private func coreClusters(_ cpu: CPUSnapshot) -> some View {
        let efficiency = cores(cpu, of: .efficiency)
        let performance = cores(cpu, of: .performance)
        if efficiency.isEmpty || performance.isEmpty {
            if !cpu.perCore.isEmpty {
                PanelCoreClusterSection(
                    title: "全部核心",
                    badge: "\(cpu.perCore.count) 核",
                    prefix: "C",
                    loads: cpu.perCore,
                    busy: cpu.total.busy,
                    tint: tint
                )
            }
        } else {
            VStack(alignment: .leading, spacing: Design.Space.m) {
                PanelCoreClusterSection(
                    title: "性能核 (P-Cores)",
                    badge: "\(performance.count) 核",
                    prefix: "P",
                    loads: performance,
                    busy: cpu.performanceBusy,
                    tint: tint
                )
                PanelCoreClusterSection(
                    title: "能效核 (E-Cores)",
                    badge: "\(efficiency.count) 核",
                    prefix: "E",
                    loads: efficiency,
                    busy: cpu.efficiencyBusy,
                    tint: Color(nsColor: .systemTeal)
                )
            }
        }
    }

    private func cores(_ cpu: CPUSnapshot, of kind: CoreKind) -> [CPULoad] {
        guard cpu.coreKinds.count == cpu.perCore.count else { return [] }
        return zip(cpu.perCore, cpu.coreKinds).compactMap { $0.1 == kind ? $0.0 : nil }
    }

    /// One decimal, not two: three two-decimal figures do not fit a half-width
    /// column, and the second decimal of a load average carries nothing.
    private func loadAverage(_ load: LoadAverage) -> String {
        [load.one, load.five, load.fifteen]
            .map { formatter.fixed($0, decimals: 1) }
            .joined(separator: " · ")
    }

    // MARK: Memory

    private var memoryDetail: some View {
        section(engine.memory) { memory in
            let segments = CompositionSegment.memory(memory)
            VStack(alignment: .leading, spacing: Design.Space.s) {
                StackedCompositionBar(segments, format: .memoryBytes,
                                      title: "内存分布",
                                      barHeight: 6, showsLegend: false)
                PanelSegmentLegend(segments: segments, format: .memoryBytes)
                PanelBarRow(label: "内存压力",
                            value: "\(memory.memoryPressure.label) · \(formatter.percent(memory.pressureFraction))",
                            fraction: memory.pressureFraction,
                            tint: Design.Palette.loadTint(for: memory.pressureFraction, base: tint))
                PanelDetailGrid(entries: [
                    PanelDetailEntry("交换内存", formatter.memory(memory.swapUsedBytes)),
                    PanelDetailEntry("物理内存", formatter.memory(memory.totalBytes)),
                ])
                memoryProcesses
                history()
            }
        }
    }

    @ViewBuilder
    private var memoryProcesses: some View {
        if let processes = engine.processes.value {
            let ranked = processes.processes
                .sorted { $0.memoryBytes > $1.memoryBytes }
                .prefix(PanelSettings.processRowCount)
            VStack(alignment: .leading, spacing: 2) {
                Text("内存占用排行")
                    .font(Design.Text.caption.weight(.medium))
                    .foregroundStyle(Design.Palette.tertiaryText)
                    .padding(.bottom, Design.Space.xxs)
                ForEach(Array(ranked)) { process in
                    processRow(process, value: formatter.memory(process.memoryBytes))
                }
            }
            .padding(.top, Design.Space.xs)
        }
    }

    // MARK: GPU

    private var gpuDetail: some View {
        section(engine.gpu) { gpu in
            if let device = gpu.primary {
                VStack(alignment: .leading, spacing: Design.Space.xs) {
                    if let used = device.vramUsedBytes, let total = device.vramTotalBytes, total > 0 {
                        PanelBarRow(label: device.memoryLabel,
                                    value: "\(formatter.memory(used)) / \(formatter.memory(total))",
                                    fraction: Double(used) / Double(total),
                                    tint: tint)
                    }
                    let entries = gpuEntries(device)
                    if !entries.isEmpty { PanelDetailGrid(entries: entries) }
                    history(available: device.utilization != nil)
                }
            } else {
                UnavailableNote(.failed("未检测到显卡设备"))
            }
        }
    }

    private func gpuEntries(_ device: GPUDevice) -> [PanelDetailEntry] {
        var entries: [PanelDetailEntry] = []
        if let renderer = device.rendererUtilization {
            entries.append(PanelDetailEntry("渲染器", formatter.percent(renderer)))
        }
        if let tiler = device.tilerUtilization {
            entries.append(PanelDetailEntry("平铺器", formatter.percent(tiler)))
        }
        return entries
    }

    // MARK: Network

    private var networkDetail: some View {
        section(engine.network) { network in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                PanelDetailGrid(entries: networkEntries(network))
                if let publicIP = publicIPValue(network.publicIP) {
                    ReadoutRow("公网 IP", publicIP)
                }
                if let wifi = network.wifi, let quality = wifi.signalQuality {
                    PanelBarRow(label: wifi.ssid ?? "信号", value: signalValue(wifi),
                                fraction: quality, tint: tint)
                }
                history()
            }
        }
    }

    private func networkEntries(_ network: NetworkSnapshot) -> [PanelDetailEntry] {
        var entries = [
            PanelDetailEntry("上传速率", formatter.networkRate(network.uploadBytesPerSecond)),
        ]
        if let ip = network.localIPv4 {
            entries.append(PanelDetailEntry("局域网 IP", ip))
        } else if let name = network.primaryInterfaceName {
            entries.append(PanelDetailEntry("网络接口", name))
        }
        return entries
    }

    private func publicIPValue(_ state: MetricState<String>) -> String? {
        switch state {
        case .value(let address): return address
        case .failure(.unsupported): return nil
        case .failure(.pending): return "查询中…"
        case .failure: return MetricFormatter.unavailable
        }
    }

    /// Signal strength with the negotiated rate beside it: the two together are what
    /// answer "is my Wi-Fi the problem", and neither is worth a row of its own.
    private func signalValue(_ wifi: WiFiInfo) -> String {
        var text = wifi.rssi.map { "\($0) dBm" } ?? MetricFormatter.unavailable
        if let rate = wifi.transmitRateMbps {
            text += " · \(formatter.fixed(rate, decimals: 0)) Mbps"
        }
        return text
    }

    // MARK: Disk

    private var diskDetail: some View {
        section(engine.disk) { disk in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                ForEach(disk.volumes) { volume in
                    volumeRow(volume)
                }
                PanelDetailGrid(entries: [
                    PanelDetailEntry("读取", formatter.diskRate(disk.readBytesPerSecond)),
                    PanelDetailEntry("写入", formatter.diskRate(disk.writeBytesPerSecond)),
                ])
                history()
            }
        }
    }

    /// Every figure in this module is derived from `availableBytes`, including the
    /// headline.
    ///
    /// Mixing bases is what made the old row unreconcilable: the headline said
    /// "185 GB free" from `availableBytes` while the row said "71% of 494 GB" from
    /// `freeBytes`, and 29% of 494 is 143, not 185. The two differ by purgeable space,
    /// which macOS counts as available and the filesystem counts as used. Following
    /// Finder and reporting one of them everywhere means free + used = total, on screen,
    /// with no footnote.
    private func volumeRow(_ volume: VolumeInfo) -> some View {
        let total = Double(volume.totalBytes)
        let remaining = total > 0 ? Double(volume.availableBytes) / total : 0
        let occupied = volume.totalBytes > volume.availableBytes
            ? volume.totalBytes - volume.availableBytes : 0
        return VStack(alignment: .leading, spacing: Design.Space.xs) {
            HStack(spacing: Design.Space.xs) {
                Text(volume.name)
                    .font(Design.Text.label)
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if volume.isEjectable {
                    Image(systemName: "eject.fill")
                        .font(Design.Text.micro)
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
                Spacer(minLength: Design.Space.m)
                Text("\(formatter.storage(occupied)) / \(formatter.storage(volume.totalBytes))")
                    .font(Design.Text.caption.monospacedDigit())
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
            }
            CapacityBar(fraction: 1 - remaining, tint: tint)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Battery

    private var batteryDetail: some View {
        section(engine.power) { power in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                if power.hasBattery, let percentage = power.percentage {
                    CapacityBar(fraction: percentage / 100, tint: tint)
                }
                if let adapter = adapterSummary(power) {
                    ReadoutRow("电源适配器", adapter)
                }
                let entries = powerEntries(power)
                if !entries.isEmpty { PanelDetailGrid(entries: entries) }
                ForEach(power.accessories) { accessory in
                    accessoryRow(accessory)
                }
                history(available: power.hasBattery && power.percentage != nil)
            }
        }
    }

    /// Laid out like a disk volume, name over its bar, rather than as a bar row:
    /// a bar row keeps 58 points for the label, and "AirPods Pro" with three part
    /// figures beside it needs the whole width.
    private func accessoryRow(_ accessory: AccessoryBattery) -> some View {
        VStack(alignment: .leading, spacing: Design.Space.xs) {
            HStack(spacing: Design.Space.xs) {
                Text(accessory.name)
                    .font(Design.Text.label)
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: Design.Space.m)
                Text(accessoryValue(accessory))
                    .font(Design.Text.caption.monospacedDigit())
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
            }
            CapacityBar(fraction: accessory.percent / 100, tint: tint)
        }
        .accessibilityElement(children: .combine)
    }

    /// "64%", or for earbuds each part in turn, "L 64%  R 71%  Case 90%", with
    /// "charging" after whatever is on power. The parts are what the user needs to
    /// know, since one flat bud is the one that gets swapped into the case.
    private func accessoryValue(_ accessory: AccessoryBattery) -> String {

        guard !accessory.parts.isEmpty else {
            let charge = formatter.percentValue(accessory.percent)
            return accessory.isCharging ? "\(charge) · 充电中" : charge
        }
        return accessory.parts.map { part in
            let label: String
            switch part.name.lowercased() {
            case "left": label = "L"
            case "right": label = "R"
            default: label = part.name
            }
            let charge = formatter.percentValue(part.percent)
            return part.isCharging ? "\(label) \(charge)⚡︎" : "\(label) \(charge)"
        }.joined(separator: "  ")
    }

    private func adapterSummary(_ power: PowerSnapshot) -> String? {

        if let name = power.adapterName { return name }
        if let watts = power.adapterWatts { return formatter.count(watts) + " W" }
        return nil
    }

    /// Only what the platform actually reported. A battery that does not publish a
    /// cycle count gets no cycle row, rather than a zero. A machine with no battery
    /// has nothing to say here that the header and the adapter row have not said.
    private func powerEntries(_ power: PowerSnapshot) -> [PanelDetailEntry] {
        guard power.hasBattery else { return [] }
        var entries: [PanelDetailEntry] = []
        if power.isCharging, let toFull = power.timeToFull {
            entries.append(PanelDetailEntry("充满还需", formatter.duration(toFull)))
        } else if let toEmpty = power.timeToEmpty {
            entries.append(PanelDetailEntry("剩余时间", formatter.duration(toEmpty)))
        } else if power.isFullyCharged {
            entries.append(PanelDetailEntry("状态", "已充满"))
        }
        if let health = power.healthPercent {
            entries.append(PanelDetailEntry("健康度", formatter.percentValue(health)))
        }
        if let cycles = power.cycleCount {
            entries.append(PanelDetailEntry("循环次数", formatter.count(cycles)))
        }
        if let condition = power.condition {
            entries.append(PanelDetailEntry("电池状态", condition))
        }
        if power.isLowPowerMode {
            entries.append(PanelDetailEntry("低电量模式", "开启"))
        }
        return entries
    }

    // MARK: Thermal

    private var thermalDetail: some View {
        section(engine.thermal) { thermal in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                PanelDetailGrid(entries: thermalEntries(thermal))
                if let reason = thermal.sensorsUnavailableReason {
                    UnavailableNote(.unsupported(reason))
                }
                history(available: thermal.cpuCelsius != nil)
            }
        }
    }

    private func thermalEntries(_ thermal: ThermalSnapshot) -> [PanelDetailEntry] {
        var entries = [PanelDetailEntry("热压力", thermal.pressure.label)]
        if let gpu = thermal.gpuCelsius {
            entries.append(PanelDetailEntry("GPU 温度", formatter.temperature(gpu)))
        }
        // Fans are read out rather than gauged: a stopped fan is a normal state on a
        // Mac that is not working hard, and an empty dial next to a healthy machine
        // reads as a broken sensor. "0 RPM" cannot be misread.
        for fan in thermal.fans {
            entries.append(PanelDetailEntry(fan.name, formatter.rpm(fan.currentRPM)))
        }
        return entries
    }

    // MARK: Processes

    private var processesDetail: some View {
        section(engine.processes) { processes in
            VStack(alignment: .leading, spacing: 0) {
                QuietSegmentedControl(
                    selection: Binding(get: { sortKey },
                                       set: { key in settings.update { $0.panel.processSort = key } }),
                    options: PanelSettings.processSortOptions.map { ($0, $0.label) },
                    accessibilityLabel: "排序方式")
                    .padding(.bottom, Design.Space.xs)
                let ranked = topProcesses(processes)
                if ranked.isEmpty {
                    Text(sortKey == .diskIO ? "当前无磁盘读写活动" : "暂无进程能耗读数")
                        .font(Design.Text.body)
                        .foregroundStyle(Design.Palette.secondaryText)
                } else {
                    ForEach(ranked) { process in
                        processRow(process, value: processValue(process))
                    }
                }
            }
        }
    }

    private var sortKey: ProcessSortKey { settings.settings.panel.processSort }

    private func topProcesses(_ processes: ProcessSnapshot) -> [ProcessRow] {
        let count = PanelSettings.processRowCount
        let sorted = processes.processes.sorted { a, b in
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
        // Disk and power are mostly zero on a quiet Mac, and five rows of "0 B/s" rank
        // nothing. Only the processes actually doing it are listed.
        let doing = sorted.filter { process in
            switch sortKey {
            case .diskIO: return diskTotal(process) > 0
            case .energy: return (process.powerWatts ?? 0) >= 0.0005
            default: return true
            }
        }
        return Array(doing.prefix(count))
    }

    private func diskTotal(_ process: ProcessRow) -> Double {
        (process.diskReadBytesPerSecond ?? 0) + (process.diskWriteBytesPerSecond ?? 0)
    }

    private func processRow(_ process: ProcessRow, value: String) -> some View {
        HStack(spacing: Design.Space.s) {
            processIcon(process)
            Text(process.name)
                .font(Design.Text.body)
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Design.Space.m)
            Text(value)
                .font(Design.Text.value)
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .frame(width: PanelModuleView.processValueWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(process.name)
        .accessibilityValue(value)
    }

    /// A real icon for anything with a bundle, a symbol for everything else.
    ///
    /// Not `NSWorkspace.icon(for: .unixExecutable)`, which is what Activity Monitor
    /// uses: that icon is a black tile with "exec" written on it in small green type,
    /// and at the 12pt this row can afford the type disappears and it renders as a
    /// solid block. A symbol stays a symbol at any size.
    @ViewBuilder
    private func processIcon(_ process: ProcessRow) -> some View {
        switch PanelAppIcon.icon(for: process) {
        case .bundle(let image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: Design.Space.l, height: Design.Space.l)
        case .executable:
            Image(systemName: "gearshape.fill")
                .font(Design.Text.caption)
                .foregroundStyle(Design.Palette.secondaryText)
                .frame(width: Design.Space.l, height: Design.Space.l)
        }
    }

    private func processValue(_ process: ProcessRow) -> String {
        switch sortKey {
        case .cpu, .name, .pid: return formatter.unclampedPercent(process.cpuPercent)
        case .memory: return formatter.memory(process.memoryBytes)
        case .gpu: return process.gpuPercent.map { formatter.unclampedPercent($0) } ?? MetricFormatter.unavailable
        case .energy: return formatter.processPower(process.powerWatts)
        case .diskIO: return formatter.diskRate(diskTotal(process))
        case .networkIO: return MetricFormatter.unavailable
        }
    }

    // MARK: System

    private var systemDetail: some View {
        section(engine.system) { system in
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
