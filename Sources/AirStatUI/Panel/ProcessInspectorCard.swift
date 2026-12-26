import AppKit
import SwiftUI
import AirStatKit

/// What the progressive-disclosure process inspector drawer is currently showing.
enum ProcessInspectionTarget: Equatable {
    case process(pid: Int32, fallback: ProcessRow, returnToGroupID: String?, sortKey: ProcessSortKey)
    case group(id: String, fallback: ProcessAppGroup, sortKey: ProcessSortKey)
}

/// Progressive-disclosure drawer shown beneath the 3-column process leaderboard
/// when the user clicks any process or aggregated app row.
struct ProcessInspectorCard: View {
    let target: ProcessInspectionTarget
    let snapshot: ProcessSnapshot?
    let onSelectChild: (ProcessRow, String, ProcessSortKey) -> Void
    let onBackToGroup: (String, ProcessSortKey) -> Void
    let onClose: () -> Void

    @Environment(\.metricFormatter) private var formatter
    @Environment(\.panelActions) private var actions

    @State private var commandLine: String?
    @State private var loadedCommandPID: Int32?
    @State private var copiedFeedback = false
    @State private var confirmingKillPID: Int32?
    @State private var killMessage: String?

    var body: some View {
        switch target {
        case .process(let pid, let fallback, let returnGroupID, let sortKey):
            let live = snapshot?.processes.first(where: { $0.pid == pid })
            let row = live ?? fallback
            let isExited = (snapshot != nil && live == nil)
            singleProcessCard(row: row, isExited: isExited,
                              returnGroupID: returnGroupID, sortKey: sortKey)
                .task(id: pid) {
                    await loadCommandLine(for: pid)
                }
                .onChange(of: pid) { _, _ in
                    confirmingKillPID = nil
                    killMessage = nil
                    copiedFeedback = false
                }

        case .group(let id, let fallback, let sortKey):
            let liveGroup = snapshot.flatMap {
                ProcessInspector.group($0.processes).first(where: { $0.id == id })
            }
            let group = liveGroup ?? fallback
            let isExited = (snapshot != nil && liveGroup == nil)
            appGroupCard(group: group, isExited: isExited, sortKey: sortKey)
        }
    }

    // MARK: - Single Process Inspector

    private func singleProcessCard(row: ProcessRow, isExited: Bool,
                                   returnGroupID: String?, sortKey: ProcessSortKey) -> some View {
        let accent = accentColor(for: sortKey)
        let canKill = !isExited && ProcessInspector.canTerminate(row)
        let bundlePath = ProcessInspector.appBundlePath(for: row.executablePath)
        let runningApp = resolveRunningApp(pid: row.pid, bundlePath: bundlePath)
        let revealPath = bundlePath ?? row.executablePath
        let copyText = commandLine ?? row.executablePath ?? "\(row.name) (PID \(row.pid))"

        return inspectorContainer(accent: accent) {
            VStack(alignment: .leading, spacing: Design.Space.s) {
                // Header: Icon + Name + Badges + Back/Close
                HStack(spacing: 6) {
                    if let returnGroupID {
                        Button {
                            onBackToGroup(returnGroupID, sortKey)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 8.5, weight: .semibold))
                                Text("返回应用")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(Design.Palette.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Design.Palette.track.opacity(0.7)))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                    }

                    processIcon(for: row, size: 16)

                    Text(row.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Design.Palette.primaryText)
                        .lineLimit(1)

                    metaTag("PID \(row.pid)")

                    if row.hasGPUContext {
                        Text("Metal")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Design.Palette.metric(.gpu))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Design.Palette.metric(.gpu).opacity(0.16)))
                    }

                    if let user = row.userName, !user.isEmpty {
                        metaTag(user)
                    }

                    if let start = row.startTime {
                        let age = max(0, Date().timeIntervalSince(start))
                        metaTag("运行 \(formatter.uptime(age))")
                    }

                    if isExited {
                        Text("已退出")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Design.Palette.warning)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Design.Palette.warning.opacity(0.16)))
                    }

                    Spacer(minLength: 4)

                    closeButton
                }

                // Full 6-metric strip
                metricStrip([
                    ("CPU", formatter.unclampedPercent(row.cpuPercent), Design.Palette.metric(.cpu)),
                    ("内存", formatter.memory(row.memoryBytes), Design.Palette.metric(.memory)),
                    ("GPU", row.gpuPercent.map { formatter.unclampedPercent($0) } ?? MetricFormatter.unavailable, Design.Palette.metric(.gpu)),
                    ("磁盘读写", formatter.diskRate((row.diskReadBytesPerSecond ?? 0) + (row.diskWriteBytesPerSecond ?? 0)), nil),
                    ("功耗", formatter.processPower(row.powerWatts), nil),
                    ("线程", formatter.count(row.threadCount), nil),
                ])

                // Command line / executable path bar
                if let displayCmd = commandLine ?? row.executablePath {
                    Button {
                        copyToPasteboard(copyText)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "terminal")
                                .font(.system(size: 9))
                                .foregroundStyle(Design.Palette.tertiaryText)
                            Text(displayCmd)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Design.Palette.secondaryText)
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Design.Palette.track.opacity(0.45))
                        )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("点击复制完整启动命令")
                }

                // Action bar
                HStack(spacing: Design.Space.s) {
                    if let killMessage {
                        Text(killMessage)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Design.Palette.warning)
                    } else if row.isAppleSignedSystem {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 9))
                            Text("Apple 系统进程（受保护）")
                                .font(.system(size: 10))
                        }
                        .foregroundStyle(Design.Palette.tertiaryText)
                    }

                    Spacer(minLength: 4)

                    if let runningApp {
                        actionButton(icon: "macwindow", label: "唤起") {
                            runningApp.activate(options: [.activateAllWindows])
                            actions.dismiss()
                        }
                    }

                    if let revealPath {
                        actionButton(icon: "folder", label: "访达") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: revealPath)])
                            actions.dismiss()
                        }
                    }

                    actionButton(icon: copiedFeedback ? "checkmark" : "doc.on.doc",
                                 label: copiedFeedback ? "已复制" : "复制命令",
                                 tint: copiedFeedback ? Design.Palette.metric(.memory) : nil) {
                        copyToPasteboard(copyText)
                    }

                    if canKill {
                        if confirmingKillPID == row.pid {
                            let force = NSEvent.modifierFlags.contains(.option)
                            actionButton(icon: "exclamationmark.triangle.fill",
                                         label: force ? "强制结束 (SIGKILL)" : "确认结束",
                                         tint: Design.Palette.critical,
                                         prominent: true) {
                                let ok = ProcessInspector.terminate(pid: row.pid, force: force)
                                confirmingKillPID = nil
                                killMessage = ok ? (force ? "已发送强制结束信号" : "已发送退出信号") : "无权限结束该进程"
                            }
                            .help("按住 ⌥ Option 点击可强制结束 (SIGKILL)")
                        } else {
                            actionButton(icon: "xmark.circle",
                                         label: "结束进程",
                                         tint: Design.Palette.critical) {
                                confirmingKillPID = row.pid
                            }
                            .help("点击确认安全退出（按住 ⌥ 可强制结束）")
                        }
                    }
                }
            }
        }
    }

    // MARK: - App Group Inspector

    private func appGroupCard(group: ProcessAppGroup, isExited: Bool, sortKey: ProcessSortKey) -> some View {
        let accent = accentColor(for: sortKey)
        let runningApp = resolveRunningApp(pid: group.representative.pid, bundlePath: group.bundlePath)
        let revealPath = group.bundlePath ?? group.executablePath
        let children = Array(group.sortedChildren(by: sortKey).prefix(5))

        return inspectorContainer(accent: accent) {
            VStack(alignment: .leading, spacing: Design.Space.s) {
                // Header
                HStack(spacing: 6) {
                    processIcon(for: group.representative, size: 16)

                    Text(group.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Design.Palette.primaryText)
                        .lineLimit(1)

                    metaTag("\(group.processes.count) 个进程")

                    if isExited {
                        metaTag("已退出")
                    }

                    Spacer(minLength: 4)

                    if let runningApp {
                        actionButton(icon: "macwindow", label: "唤起") {
                            runningApp.activate(options: [.activateAllWindows])
                            actions.dismiss()
                        }
                    }

                    if let revealPath {
                        actionButton(icon: "folder", label: "访达") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: revealPath)])
                            actions.dismiss()
                        }
                    }

                    closeButton
                }

                // Summed 6-metric strip
                metricStrip([
                    ("总 CPU", formatter.unclampedPercent(group.totalCPUPercent), Design.Palette.metric(.cpu)),
                    ("总内存", formatter.memory(group.totalMemoryBytes), Design.Palette.metric(.memory)),
                    ("总 GPU", group.totalGPUPercent > 0.05 ? formatter.unclampedPercent(group.totalGPUPercent) : MetricFormatter.unavailable, Design.Palette.metric(.gpu)),
                    ("磁盘读写", formatter.diskRate(group.totalDiskBytesPerSecond), nil),
                    ("总功耗", formatter.processPower(group.totalPowerWatts > 0 ? group.totalPowerWatts : nil), nil),
                    ("总线程", formatter.count(group.totalThreads), nil),
                ])

                // Drill-down child process list
                if !children.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("子进程拆解（点击可查看启动命令或单独结束）")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Design.Palette.tertiaryText)
                            Spacer()
                            HStack(spacing: 12) {
                                Text("CPU").frame(width: 44, alignment: .trailing)
                                Text("内存").frame(width: 56, alignment: .trailing)
                                Text("GPU").frame(width: 44, alignment: .trailing)
                            }
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Design.Palette.tertiaryText)
                            .padding(.trailing, 14)
                        }
                        .padding(.horizontal, 6)

                        ForEach(children) { child in
                            Button {
                                onSelectChild(child, group.id, sortKey)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(child.name)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Design.Palette.primaryText)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Text("PID \(child.pid)")
                                        .font(.system(size: 9.5).monospacedDigit())
                                        .foregroundStyle(Design.Palette.quaternaryText)
                                    Spacer(minLength: 4)
                                    HStack(spacing: 12) {
                                        Text(formatter.unclampedPercent(child.cpuPercent))
                                            .foregroundStyle(child.cpuPercent >= 50 ? Design.Palette.metric(.cpu) : Design.Palette.secondaryText)
                                            .frame(width: 44, alignment: .trailing)
                                        Text(formatter.memory(child.memoryBytes))
                                            .foregroundStyle(Design.Palette.secondaryText)
                                            .frame(width: 56, alignment: .trailing)
                                        Text(child.gpuPercent.map { formatter.unclampedPercent($0) } ?? "—")
                                            .foregroundStyle((child.gpuPercent ?? 0) >= 10 ? Design.Palette.metric(.gpu) : Design.Palette.tertiaryText)
                                            .frame(width: 44, alignment: .trailing)
                                    }
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(Design.Palette.quaternaryText)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Design.Palette.track.opacity(0.32))
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .pointingHandCursor()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Subcomponents

    private func inspectorContainer<Content: View>(accent: Color, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, Design.Space.l)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                    .fill(Design.Palette.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Design.Radius.card, style: .continuous)
                    .strokeBorder(accent.opacity(0.36), lineWidth: Design.Space.hairline)
            )
    }

    private func metricStrip(_ items: [(String, String, Color?)]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(Design.Palette.separator)
                        .frame(width: Design.Space.hairline, height: 22)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if let tint = item.2 {
                            Circle().fill(tint).frame(width: 5, height: 5)
                        }
                        Text(item.0)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Design.Palette.tertiaryText)
                    }
                    Text(item.1)
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Design.Palette.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, index == 0 ? 0 : 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 3)
    }

    private func metaTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            .foregroundStyle(Design.Palette.tertiaryText)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(Design.Palette.track.opacity(0.65)))
    }

    private var closeButton: some View {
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

    private func actionButton(icon: String, label: String, tint: Color? = nil,
                              prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .medium))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(prominent ? Color.white : (tint ?? Design.Palette.secondaryText))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(prominent ? (tint ?? Design.Palette.critical) : Design.Palette.track.opacity(0.55))
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    @ViewBuilder
    private func processIcon(for row: ProcessRow, size: CGFloat) -> some View {
        switch PanelAppIcon.icon(for: row) {
        case .bundle(let image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        case .executable:
            Image(systemName: "gearshape.fill")
                .font(.system(size: size * 0.72))
                .foregroundStyle(Design.Palette.tertiaryText)
                .frame(width: size, height: size)
        }
    }

    // MARK: - Helpers

    private func accentColor(for sortKey: ProcessSortKey) -> Color {
        switch sortKey {
        case .cpu: return Design.Palette.metric(.cpu)
        case .memory: return Design.Palette.metric(.memory)
        case .gpu: return Design.Palette.metric(.gpu)
        default: return Design.Palette.accent
        }
    }

    private func loadCommandLine(for pid: Int32) async {
        if loadedCommandPID == pid { return }
        let fetched = await Task.detached(priority: .userInitiated) {
            ProcessInspector.commandLine(pid: pid)
        }.value
        guard !Task.isCancelled else { return }
        loadedCommandPID = pid
        commandLine = fetched
    }

    private func copyToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        copiedFeedback = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            copiedFeedback = false
        }
    }

    private func resolveRunningApp(pid: Int32, bundlePath: String?) -> NSRunningApplication? {
        if let direct = NSRunningApplication(processIdentifier: pid),
           direct.activationPolicy == .regular {
            return direct
        }
        if let bundlePath {
            let url = URL(fileURLWithPath: bundlePath).standardizedFileURL
            return NSWorkspace.shared.runningApplications.first {
                $0.activationPolicy == .regular && $0.bundleURL?.standardizedFileURL == url
            }
        }
        return nil
    }
}
