import SwiftUI
import S99Core

struct SettingsView: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        Form {
            Section("外观") {
                HStack(spacing: 18) {
                    ForEach(S99Appearance.allCases) { option in
                        AppearanceCard(option: option, isSelected: vm.appearance == option) { vm.setAppearance(option) }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                Toggle("在菜单栏显示电量", isOn: Binding(
                    get: { vm.persisted.showBatteryPercentInMenuBar },
                    set: { vm.persisted.showBatteryPercentInMenuBar = $0; vm.savePersisted() }
                ))
            }
            FirmwareSection(vm: vm)
        }
        .stageForm()
    }
}

// MARK: - Appearance

/// A small scene of the keyboard under each sky.
private struct AppearanceCard: View {
    let option: S99Appearance
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            VStack(spacing: 9) {
                ZStack {
                    switch option {
                    case .light: sky(dark: false)
                    case .dark: sky(dark: true)
                    case .system:
                        HStack(spacing: 0) { sky(dark: false); sky(dark: true) }
                    }
                    if let image = KeyboardArtwork.image {
                        Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                            .padding(.horizontal, 16)
                            .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
                    }
                }
                .frame(height: 92)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1) }
                .padding(4)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 2.5)
                        .opacity(isSelected ? 1 : 0)
                }
                Text(option.title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.18), value: isSelected)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func sky(dark: Bool) -> some View {
        LinearGradient(colors: Theme.stageColors(dark: dark), startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Firmware

private struct FirmwareSection: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        Section {
            LabeledContent("键盘里的版本") {
                Text(vm.installedFirmware?.description ?? "同步键盘后显示")
            }
            LabeledContent("官方最新版本") { latest }
            if let notice {
                Label {
                    Text(notice.title)
                    if let detail = notice.detail { Text(detail) }
                } icon: {
                    Image(systemName: notice.icon).foregroundStyle(notice.tint)
                }
            }
            HStack {
                Button("检查更新") { Task { await vm.checkFirmware() } }
                    .glassButton()
                    .disabled(vm.firmwareCheck == .checking)
                if vm.firmwareUpdate != nil {
                    Link("打开官方下载页", destination: S99FirmwareService.downloadPage)
                        .glassButton(prominent: true)
                }
                Spacer()
            }
        } header: {
            Text("键盘固件")
        } footer: {
            Text("检查时只读取 VGN 官网公开的固件清单，不会上传键盘信息。")
        }
    }

    @ViewBuilder
    private var latest: some View {
        switch vm.firmwareCheck {
        case .idle: Text("还没检查")
        case .checking: ProgressView().controlSize(.small)
        case .failed: Text("没有查到")
        case .found(let release):
            if let date = release.date {
                Text("\(release.version.description)（\(date.formatted(.dateTime.year().month().day()))）")
            } else {
                Text(release.version.description)
            }
        }
    }

    private struct Notice {
        var title: String
        var detail: String?
        var icon: String
        var tint: Color
    }

    private var notice: Notice? {
        switch vm.firmwareCheck {
        case .idle, .checking:
            return nil
        case .failed(let reason):
            return Notice(title: "检查失败", detail: reason, icon: "wifi.exclamationmark", tint: Theme.pending)
        case .found(let release):
            guard let installed = vm.installedFirmware else {
                return Notice(
                    title: "还不能比较版本", detail: "用 USB 或 2.4G 连接键盘并同步一次，就能知道是否需要更新。",
                    icon: "cable.connector", tint: .secondary
                )
            }
            guard release.isNewer(than: installed) else {
                return Notice(title: "已是最新版本", detail: nil, icon: "checkmark.circle.fill", tint: .green)
            }
            var detail = "官方更新程序只有 Windows 版，需要在 Windows 电脑上运行。"
            if vm.deviceState.connectionMode == .dongle24G {
                detail += "当前版本是经 2.4G 接收器读到的，更新前请插上 USB 再同步确认一次。"
            }
            return Notice(title: "可以更新到 \(release.version)", detail: detail, icon: "arrow.up.circle.fill", tint: Theme.accent)
        }
    }
}
