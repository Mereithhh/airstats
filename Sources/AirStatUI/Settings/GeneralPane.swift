import SwiftUI
import AppKit
import AirStatKit

struct GeneralPane: View {
    let settings: SettingsStore
    /// Absent in the offscreen renderer, which has no running app to update.
    var updater: SoftwareUpdater?

    /// `LoginItem.synchronize` reports a real failure — a missing bundle, a
    /// revoked approval — and the toggle is worthless if that is swallowed.
    @State private var loginItemError: String?

    var body: some View {
        Form {
            Section {
                Toggle("登录时自动启动 AirStats",
                       isOn: settings.binding(\.general.launchAtLogin, onChange: applyLoginItem))
                if let loginItemError {
                    SettingsCaution(loginItemError)
                }
                Toggle("在程序坞中显示图标",
                       isOn: settings.binding(\.general.showsDockIcon, onChange: applyDockIcon))
            } header: {
                Text("启动")
            }

            Section {
                Picker("刷新间隔", selection: settings.binding(\.general.updateInterval)) {
                    ForEach(GeneralSettings.allowedIntervals, id: \.self) { interval in
                        Text(SettingsLabels.interval(interval)).tag(interval)
                    }
                }
                Toggle("菜单栏被遮挡时降低采样频率",
                       isOn: settings.binding(\.general.throttlesWhenOccluded))
                Toggle("低电量模式下暂停采样",
                       isOn: settings.binding(\.general.pausesOnLowPower))
            } header: {
                Text("采样与功耗")
            }

            Section {
                Picker("温度单位", selection: settings.binding(\.general.temperatureUnit)) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Text(unit.label).tag(unit)
                    }
                }
                Picker("网络速率单位", selection: settings.binding(\.general.networkRateUnit)) {
                    ForEach(NetworkRateUnit.allCases, id: \.self) { unit in
                        Text(unit.label).tag(unit)
                    }
                }
                Toggle("菜单栏使用紧凑网速格式（如 2.4M）",
                       isOn: settings.binding(\.general.shortensNetworkRates))
                Picker("存储容量换算", selection: settings.binding(\.general.byteUnitStyle)) {
                    ForEach(ByteUnitStyle.allCases, id: \.self) { style in
                        Text(style.label).tag(style)
                    }
                }
                Toggle("显示百分号 (%)", isOn: settings.binding(\.general.showsPercentSign))
            } header: {
                Text("单位与格式")
            }

            Section {
                Picker("地区电价预设", selection: tariffPresetBinding) {
                    ForEach(ElectricityTariffPreset.all) { preset in
                        Text("\(preset.name)（\(preset.currencySymbol)\(String(format: preset.ratePerKWh >= 10 ? "%.1f" : "%.4f", preset.ratePerKWh))/kWh）")
                            .tag(preset.id)
                    }
                    Text("自定义").tag("custom")
                }

                HStack {
                    Text("货币符号")
                    Spacer()
                    TextField("S$", text: settings.binding(\.general.electricityCurrencySymbol))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 72)
                }

                HStack {
                    Text("每度电价 (kWh)")
                    Spacer()
                    TextField("0.3116",
                              value: settings.binding(\.general.electricityRatePerKWh),
                              format: .number.precision(.fractionLength(0...4)))
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 96)
                }
            } header: {
                Text("整机功耗与电费估算")
            } footer: {
                SettingsFootnote("默认采用新加坡 SP Group 2026 Q4 居民电价（含 9% GST：S$0.3116/kWh），可在下拉面板底部功耗胶囊中实时查看日/月电费并快速调整。")
            }

            Section {
                if updater?.canCheck == true {
                    HStack(spacing: Design.Space.l) {
                        if let pending = updater?.pending {
                            Button(pending.isReadyToInstall ? "重启更新" : "安装更新…") {
                                updater?.installPending()
                            }
                        } else {
                            Button("立即检查更新") { updater?.checkQuietly() }
                        }
                        Spacer()
                        updateStatus
                    }
                    Toggle("自动检查更新", isOn: checksAutomatically)
                    Toggle("自动安装更新", isOn: installsAutomatically)
                        .disabled(!(updater?.checksAutomatically ?? false))
                } else {
                    HStack {
                        Text("版本更新")
                        Spacer()
                        Link("前往 GitHub Releases 查看新版 ↗",
                             destination: URL(string: "https://github.com/Mereithhh/airstats/releases/latest")!)
                    }
                }
            } header: {
                Text("软件更新")
            }

            Section {
                Toggle("查询公网 IP 地址",
                       isOn: settings.binding(\.general.fetchesPublicIP))
            } header: {
                Text("隐私")
            } footer: {
                SettingsFootnote("关闭时，网络模块仅显示局域网地址，AirStats 不会发起任何外部网络请求。")
            }
        }
        .settingsFormStyle()
    }

    // MARK: Side effects

    private var tariffPresetBinding: Binding<String> {
        Binding(
            get: {
                let g = settings.settings.general
                if let match = ElectricityTariffPreset.all.first(where: {
                    abs($0.ratePerKWh - g.electricityRatePerKWh) < 0.0005
                    && $0.currencySymbol == g.electricityCurrencySymbol
                }) {
                    return match.id
                }
                return "custom"
            },
            set: { newID in
                guard let preset = ElectricityTariffPreset.all.first(where: { $0.id == newID }) else { return }
                settings.update {
                    $0.general.electricityRatePerKWh = preset.ratePerKWh
                    $0.general.electricityCurrencySymbol = preset.currencySymbol
                }
            }
        )
    }

    private var checksAutomatically: Binding<Bool> {
        Binding(get: { updater?.checksAutomatically ?? true },
                set: { updater?.setChecksAutomatically($0) })
    }

    private var installsAutomatically: Binding<Bool> {
        Binding(get: { updater?.installsAutomatically ?? false },
                set: { updater?.setInstallsAutomatically($0) })
    }

    /// The state of updates, beside the button that changes it. It also answers "is
    /// this thing actually running?": the automatic check is silent when it finds
    /// nothing, so without the checked time a user who never pressed anything would see
    /// no sign of it at all. A failure is named, because Sparkle stamps the check date
    /// on failure too and a feed unreachable for a month would otherwise read as fine.
    @ViewBuilder
    private var updateStatus: some View {
        if updater?.isChecking == true {
            HStack(spacing: Design.Space.s) {
                ProgressView().controlSize(.small)
                Text("正在检查…")
            }
            .foregroundStyle(.secondary)
        } else if let failure = updater?.lastCheckFailure {
            Text("检查失败")
                .foregroundStyle(.secondary)
                .help(failure)
                .accessibilityValue(failure)
        } else if updater?.pending != nil || updater?.lastCheck != nil {
            VStack(alignment: .trailing, spacing: Design.Space.xxs) {
                if let pending = updater?.pending {
                    Text(pending.isReadyToInstall ? "AirStats \(pending.version) 已就绪"
                                                  : "发现新版本 \(pending.version)")
                } else {
                    Text("已是最新版本")
                }
                if let checked = updater?.lastCheck {
                    Text("上次检查：\(Self.checkedPhrase(checked))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }

    /// A check that has just finished is stamped a moment after the `Date()` it is
    /// drawn against, and the formatter reads that as "in 0 seconds".
    private static func checkedPhrase(_ checked: Date) -> String {
        let now = Date()
        guard now.timeIntervalSince(checked) >= 60 else { return "刚刚" }
        return relative.localizedString(for: checked, relativeTo: now)
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    /// Process-level state rather than a stored preference, so the store's value alone
    /// would change nothing until the next launch.
    private func applyDockIcon(_ shows: Bool) {
        NSApp.setActivationPolicy(shows ? .regular : .accessory)
        // Switching policy drops key window status; take it back so the settings
        // window the user is standing in does not slide behind everything.
        NSApp.activate(ignoringOtherApps: true)
    }

    private func applyLoginItem(_ enabled: Bool) {
        if let error = LoginItem.synchronize(enabled: enabled) {
            loginItemError = "macOS refused to \(enabled ? "register" : "remove") the login item: \(error.localizedDescription)"
            // The stored preference must not claim something the system rejected.
            settings.update { $0.general.launchAtLogin = LoginItem.isEnabled }
        } else {
            loginItemError = nil
        }
    }
}
