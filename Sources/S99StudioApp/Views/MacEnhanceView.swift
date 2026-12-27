import SwiftUI
import S99Core

struct MacEnhanceView: View {
    @ObservedObject var vm: AppViewModel
    @State private var addsRule = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: binding(\.engineEnabled)) {
                    Text("Mac 增强")
                    Text("在系统层改键，蓝牙、2.4G 和有线都有效，不会改动键盘本身。这台 Mac 上的所有键盘都会受影响")
                }
                if !vm.hasAccessibility {
                    PermissionRow(title: "需要「辅助功能」权限", purpose: "授权后才能改写按键", granted: false, action: vm.requestAccessibility)
                }
            }
            Section("常用") {
                Toggle(isOn: binding(\.swapCommandAndOption)) {
                    Text("互换 Command 与 Option")
                    Text("键盘处于 Windows 布局、两个键反了时使用")
                }
                Picker(selection: binding(\.capsLockMode)) {
                    ForEach(MacEnhancementConfig.CapsLockMode.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Caps Lock")
                }
                Toggle(isOn: binding(\.fRowAsMediaKeys)) {
                    Text("F 区用作媒体键")
                    Text("F1/F2 亮度，F7–F9 播放控制，F10–F12 音量；按住 ⌘ ⌃ ⌥ 时仍是 F 键")
                }
            }
            .disabled(!vm.persisted.macEnhancement.engineEnabled)
            Section {
                ForEach(vm.persisted.macEnhancement.customRules) { rule in ruleRow(rule) }
                Button("添加规则…", systemImage: "plus") { addsRule = true }
            } header: {
                Text("改键规则")
            } footer: {
                if vm.persisted.macEnhancement.customRules.isEmpty {
                    Text("例如只在某个 App 里把右 Option 改成 Delete。")
                }
            }
            .disabled(!vm.persisted.macEnhancement.engineEnabled)
        }
        .stageForm()
        .sheet(isPresented: $addsRule) {
            RuleEditor { rule in
                vm.persisted.macEnhancement.customRules.append(rule)
                vm.applyMacEnhancement()
            }
        }
    }

    private func ruleRow(_ rule: MacRemapRule) -> some View {
        HStack(spacing: 12) {
            Toggle(isOn: Binding(
                get: { rule.enabled },
                set: { enabled in
                    guard let i = vm.persisted.macEnhancement.customRules.firstIndex(where: { $0.id == rule.id }) else { return }
                    vm.persisted.macEnhancement.customRules[i].enabled = enabled
                    vm.applyMacEnhancement()
                }
            )) {
                Text("\(S99KeyCatalog.cgKeyName(rule.sourceCGKeyCode)) → \(S99KeyCatalog.cgKeyName(rule.targetCGKeyCode))")
                Text(rule.bundleIDFilter.isEmpty ? "所有 App" : rule.bundleIDFilter)
            }
            Button("删除", systemImage: "trash", role: .destructive) {
                vm.persisted.macEnhancement.customRules.removeAll { $0.id == rule.id }
                vm.applyMacEnhancement()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
    }

    private func binding<T>(_ path: WritableKeyPath<MacEnhancementConfig, T>) -> Binding<T> {
        Binding(
            get: { vm.persisted.macEnhancement[keyPath: path] },
            set: { vm.persisted.macEnhancement[keyPath: path] = $0; vm.applyMacEnhancement() }
        )
    }
}

private struct RuleEditor: View {
    let onAdd: (MacRemapRule) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var source: UInt16 = 61
    @State private var target: UInt16 = 117
    @State private var bundleID = ""

    private static let keys = S99KeyCatalog.cgKeyCodeNames.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
    private static let sources = keys.filter { MacRemapRule.canStart(from: $0.key) }, targets = keys.filter { MacRemapRule.canEnd(in: $0.key) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                keyPicker("按下", $source, Self.sources)
                keyPicker("变成", $target, Self.targets)
                Picker("生效范围", selection: $bundleID) {
                    Text("所有 App").tag("")
                    ForEach(runningApps, id: \.id) { Text($0.name).tag($0.id) }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("添加") {
                    onAdd(MacRemapRule(
                        name: "\(S99KeyCatalog.cgKeyName(source)) → \(S99KeyCatalog.cgKeyName(target))",
                        sourceCGKeyCode: source, targetCGKeyCode: target, bundleIDFilter: bundleID
                    ))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(source == target)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 420)
    }

    private func keyPicker(_ title: String, _ value: Binding<UInt16>, _ keys: [(key: UInt16, value: String)]) -> some View {
        Picker(title, selection: value) { ForEach(keys, id: \.key) { Text($0.value).tag($0.key) } }
    }

    private var runningApps: [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
            .map { (id: $0.0, name: $0.1) }
    }
}
