import SwiftUI
import S99Core

struct PerformanceView: View {
    @ObservedObject var vm: AppViewModel
    @State private var confirmsReset = false

    var body: some View {
        Form {
            if !vm.canWriteSettings {
                Section {
                    Label(
                        vm.deviceState.connectionMode.supportsHardwareHID ? "同步键盘后就能修改这些设置" : "用 USB 或 2.4G 连接键盘后就能修改这些设置",
                        systemImage: "cable.connector"
                    )
                    .foregroundStyle(.secondary)
                }
            }
            Section("布局") {
                Picker(selection: binding(\.osModeIsMac)) {
                    Text("macOS").tag(true)
                    Text("Windows").tag(false)
                } label: {
                    Text("系统布局")
                    Text("选 macOS 时，Win 键发出 Option，Alt 键发出 Command")
                }
                .pickerStyle(.segmented)
                toggle("全键无冲", "关闭后改为 6 键无冲，兼容 BIOS 和老设备", \.nkroEnabled)
                toggle("锁定 Win 键", "避免游戏时误触", \.lockWinKey)
                toggle("WASD 与方向键互换", nil, \.swapWASDArrows)
            }
            Section("响应与续航") {
                Picker("回报率", selection: binding(\.pollingRate)) {
                    ForEach(S99PollingRate.allCases) { Text($0.label).tag($0) }
                }
                toggle("Smart Speed X", "加快按键响应", \.lowLatencySmartSpeedX)
                Picker("无线休眠", selection: binding(\.sleepTimeout)) {
                    ForEach(S99SleepTimeout.allCases) { Text($0.label).tag($0) }
                }
            }
            Section {
                LabeledContent {
                    Button("恢复…", role: .destructive) { confirmsReset = true }
                } label: {
                    Text("恢复出厂设置")
                    Text("清除键盘里的键位、宏和灯光")
                }
            }
        }
        .stageForm()
        .disabled(!vm.canWriteSettings || vm.isBusy)
        .confirmationDialog("恢复出厂设置？", isPresented: $confirmsReset) {
            Button("恢复出厂设置", role: .destructive) { Task { await vm.factoryResetKeyboard() } }
        } message: {
            Text("键盘里的键位、宏和灯光都会被清除。键位可以从自动备份找回，这里做的宏可以重新写入，单键灯光找不回来。")
        }
    }

    private func toggle(_ title: String, _ detail: String?, _ path: WritableKeyPath<S99PerformanceState, Bool>) -> some View {
        Toggle(isOn: binding(path)) {
            Text(title)
            if let detail { Text(detail) }
        }
    }

    private func binding<T>(_ path: WritableKeyPath<S99PerformanceState, T>) -> Binding<T> {
        Binding(
            get: { vm.deviceState.performance[keyPath: path] },
            set: { vm.deviceState.performance[keyPath: path] = $0; Task { await vm.applyFunctionSettings() } }
        )
    }
}

extension View {
    /// Native grouped settings, floating on the night-sky background.
    func stageForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
    }
}
