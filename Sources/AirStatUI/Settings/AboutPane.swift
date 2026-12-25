import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AirStatKit

struct AboutPane: View {
    let settings: SettingsStore
    let engine: MetricsEngine?
    /// Absent in the offscreen renderer, which has no running app to update.
    var updater: SoftwareUpdater?

    @State private var transferResult: String?
    @State private var transferFailed = false
    @State private var isConfirmingFullReset = false

    /// Live identity when the app is running; the render harness has no engine, so
    /// it shows the same fixture machine every other rendered surface shows.
    private var systemState: MetricState<SystemInfoSnapshot> {
        engine?.system ?? .value(SnapshotFixtures.system())
    }

    private var formatter: MetricFormatter {
        MetricFormatter(settings: settings.settings.general)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: Design.Space.xl) {
                    LogoMark(size: 52)
                        .foregroundStyle(Design.Palette.primaryText)
                    VStack(alignment: .leading, spacing: Design.Space.xxs) {
                        Text("AirStats").font(.title2.weight(.medium))
                        Text(versionText).foregroundStyle(Design.Palette.secondaryText)
                    }
                    Spacer()
                }
                .padding(.vertical, Design.Space.xs)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("AirStats, \(versionText)")
            }

            Section {
                MetricContent(systemState) { system in
                    Group {
                        LabeledContent("设备名称", value: system.computerName)
                        LabeledContent("机型", value: system.modelName)
                        LabeledContent("芯片", value: system.chipName)
                        LabeledContent("核心数", value: coreText(system))
                        LabeledContent("内存", value: formatter.memory(system.totalMemoryBytes))
                        LabeledContent("系统版本", value: "\(system.osName) \(system.osVersion) (\(system.osBuild))")
                        LabeledContent("运行时间", value: formatter.compactUptime(system.uptime))
                    }
                }
            } header: {
                Text("本机信息")
            }

            Section {
                HStack(spacing: Design.Space.l) {
                    Button("导出配置…") { export() }
                    Button("导入配置…") { importSettings() }
                    Spacer()
                }
                if let transferResult {
                    if transferFailed {
                        SettingsCaution(transferResult)
                    } else {
                        SettingsFootnote(transferResult)
                    }
                }
                LabeledContent("文件位置", value: settings.settingsFileURL.path)
                    .font(.callout)
                    .foregroundStyle(Design.Palette.secondaryText)
                    .textSelection(.enabled)
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([settings.settingsFileURL])
                }
            } header: {
                Text("配置文件")
            }

            Section {
                HStack(spacing: Design.Space.l) {
                    Link("GitHub 仓库 (Mereithhh/airstats)",
                         destination: URL(string: "https://github.com/Mereithhh/airstats")!)
                    Spacer()
                    Link("更多 Mac 应用",
                         destination: URL(string: "https://wanglu.cv/apps/")!)
                }
                HStack(spacing: Design.Space.l) {
                    Text("基于 MIT 开源项目 byrencheema/airstats 深度定制")
                        .font(.callout)
                        .foregroundStyle(Design.Palette.secondaryText)
                    Spacer()
                    Link("上游原仓",
                         destination: URL(string: "https://github.com/byrencheema/airstats")!)
                        .font(.callout)
                }
            } header: {
                Text("开源与致谢")
            }

            Section {
                Button("恢复全部默认设置…", role: .destructive) { isConfirmingFullReset = true }
                    .confirmationDialog("将全部设置恢复为默认？",
                                        isPresented: $isConfirmingFullReset) {
                        Button("恢复全部默认", role: .destructive) {
                            settings.resetToDefaults()
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("菜单栏项目、桌面组件、配色、通知规则与快捷键都将恢复到初始状态。")
                    }
            } header: {
                Text("重置")
            } footer: {
                if let diagnostic = settings.loadDiagnostic {
                    SettingsCaution(diagnostic)
                }
            }
        }
        .settingsFormStyle()
    }

    /// The marketing version alone. The build number beside it is what Sparkle
    /// compares releases by and means nothing to the person reading it.
    private var versionText: String {
        guard let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else {
            return "本地定制开发版"
        }
        return "版本 \(short)"
    }

    private func coreText(_ system: SystemInfoSnapshot) -> String {
        var text = "\(system.logicalCores) 核"
        if system.performanceCores > 0 || system.efficiencyCores > 0 {
            text += "（\(system.performanceCores) 性能核，\(system.efficiencyCores) 能效核）"
        }
        if let gpu = system.gpuCoreCount {
            text += " · \(gpu) 核 GPU"
        }
        return text
    }

    // MARK: Import / export

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "AirStats Settings.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try settings.exportJSON().write(to: url, options: .atomic)
            transferFailed = false
            transferResult = "已导出至 \(url.lastPathComponent)"
        } catch {
            transferFailed = true
            transferResult = "导出失败：\(error.localizedDescription)"
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try settings.importJSON(Data(contentsOf: url))
            transferFailed = false
            transferResult = "已从 \(url.lastPathComponent) 导入配置"
        } catch {
            transferFailed = true
            transferResult = "无法读取 \(url.lastPathComponent)，当前配置未更改。"
        }
    }
}
