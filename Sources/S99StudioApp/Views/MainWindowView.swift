import SwiftUI
import S99Core

enum AppPage: String, CaseIterable, Identifiable {
    case overview = "概览"
    case keymap = "键位"
    case lighting = "灯光"
    case macros = "宏"
    case performance = "性能"
    case macEnhance = "Mac 增强"
    case diagnostics = "诊断"
    case settings = "设置"

    var id: String { rawValue }

    static let keyboardPages: [AppPage] = [.overview, .keymap, .lighting, .macros, .performance]
    static let toolPages: [AppPage] = [.macEnhance, .diagnostics, .settings]

    var icon: String {
        switch self {
        case .overview: return "moon.stars"
        case .keymap: return "keyboard"
        case .lighting: return "sparkles"
        case .macros: return "record.circle"
        case .performance: return "gauge.with.dots.needle.67percent"
        case .macEnhance: return "command"
        case .diagnostics: return "waveform.path.ecg"
        case .settings: return "gearshape"
        }
    }

    /// These pages share one keyboard picture, which stays put while the panel below changes.
    var showsKeyboard: Bool {
        switch self {
        case .overview, .keymap, .lighting, .macros: return true
        default: return false
        }
    }
}

struct MainWindowView: View {
    @ObservedObject var vm: AppViewModel
    @State private var page: AppPage
    @State private var layer: S99KeyLayer = .normal
    /// Held, not observed: choosing a key must not make the sidebar and toolbar lay themselves out again.
    @State private var selection: KeySelection
    @State private var macros: MacroSession
    @State private var trial = ColourTrial()
    @State private var brush = Theme.iceDeep
    @State private var showsStatus = false
    @State private var isVisible = true
    @State private var isFullScreen = false
    private let still: Double?
    private let lightingTarget: LightingPanel.Target
    private let keymapCategory: KeymapCategory
    /// Lets the click check see what a click did.
    var onSelect: ((Int?) -> Void)?

    init(vm: AppViewModel, page: AppPage = .overview, selectedKey: Int? = nil, layer: S99KeyLayer = .normal, still: Double? = nil, lightingTarget: LightingPanel.Target = .keys, keymapCategory: KeymapCategory = .keys, macros: MacroSession? = nil) {
        _macros = State(initialValue: macros ?? MacroSession())
        self.lightingTarget = lightingTarget
        self.keymapCategory = keymapCategory
        self.vm = vm
        self.still = still
        _page = State(initialValue: page)
        _selection = State(initialValue: KeySelection(selectedKey))
        _layer = State(initialValue: layer)
    }

    var body: some View {
        NavigationSplitView {
            Sidebar(vm: vm, page: $page, showsStatus: $showsStatus)
                .navigationSplitViewColumnWidth(min: 186, ideal: 200, max: 240)
        } detail: {
            detail
                .background { StageBackground(sparkles: page == .overview) }
                .navigationTitle(page.rawValue)
                .toolbar { toolbar }
                .clearWindowToolbar()
        }
        .tint(Theme.accent)
        .environment(\.windowIsVisible, isVisible)
        .background(WindowVisibilityReader { visible in
            guard still == nil else { return }
            isVisible = visible
            vm.followKeyboard(visible)
        })
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in isFullScreen = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in isFullScreen = false }
        .onAppear { openRequestedPage(); TextFocus.release(); vm.watchCapsLock(still == nil) }
        .onChange(of: vm.requestedPage) { _, _ in openRequestedPage() }
        .onChange(of: page) { _, _ in
            // Every page starts fresh, without the key or layer chosen last time.
            selection.key = nil
            trial.colour = nil
            layer = .normal
            TextFocus.release()
        }
        // So does the other layer: a key chosen on one says nothing about the other.
        .onChange(of: layer) { _, _ in selection.key = nil }
        .onDisappear { vm.watchCapsLock(false) }
    }

    // MARK: - Content

    private var detail: some View {
        ZStack(alignment: .bottom) {
            if page.showsKeyboard {
                BoardSplit(
                    isDivided: page != .overview, share: vm.persisted.boardShare,
                    // In full screen the menu bar pushes the title bar down over the page; the overview has room to spare.
                    topMargin: isFullScreen ? 24 : 12, setShare: vm.setBoardShare
                ) {
                    StageHost(vm: vm, selection: selection, macros: macros, trial: trial, page: page, layer: layer, brush: brush, still: still, onSelect: onSelect)
                } panel: {
                    panel
                }
            } else {
                panel
            }
            if let toast = vm.toastMessage { ToastView(text: toast, isError: vm.toastIsError) }
        }
        .animation(.spring(duration: 0.35, bounce: 0.2), value: vm.toastMessage)
        .alert(vm.notice?.title ?? "", isPresented: Binding(get: { vm.notice != nil }, set: { if !$0 { vm.notice = nil } })) {
            Button("好") {}
        } message: {
            Text(vm.notice?.text ?? "")
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch page {
        case .overview: OverviewPanel(vm: vm, page: $page)
        case .keymap: KeymapPanel(vm: vm, layer: layer, selection: selection, category: keymapCategory)
        case .lighting: LightingPanel(vm: vm, trial: trial, brush: $brush, target: lightingTarget)
        case .macros: MacroEditorView(vm: vm, session: macros)
        case .performance: PerformanceView(vm: vm)
        case .macEnhance: MacEnhanceView(vm: vm)
        case .diagnostics: DiagnosticsView(vm: vm)
        case .settings: SettingsView(vm: vm)
        }
    }

    private func openRequestedPage() {
        guard let requested = vm.requestedPage else { return }
        page = requested
        vm.requestedPage = nil
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if page == .keymap {
            ToolbarItem(placement: .principal) {
                PillPicker(options: S99KeyLayer.allCases.map { ($0, $0.title) }, selection: $layer.animation(.easeInOut(duration: 0.25)), hasOwnGlass: true)
                    .accessibilityLabel("编辑层")
            }
            .withoutSharedGlass()
            ToolbarItem { KeymapMenu(vm: vm) }
        }
        if page == .overview {
            ToolbarItem {
                Button { Showcase.shared.open(vm) } label: { Label("沉浸展示", systemImage: "viewfinder") }
                    .help("沉浸展示：整个屏幕只留键盘，按 Esc 返回")
            }
        }
        ToolbarItem {
            Button {
                Task { await vm.rescanAndSync() }
            } label: {
                if vm.isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Label("同步", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .disabled(vm.isBusy)
            .help("重新读取键盘里的设置")
            .keyboardShortcut("r")
        }
    }
}

/// The chosen key, on its own so that only the views showing it follow along.
@MainActor
final class KeySelection: ObservableObject {
    @Published var key: Int? { didSet { if key != oldValue { stopCapture() } } }
    /// The next keys pressed are what the chosen key shall send; meanwhile pressing keys chooses nothing.
    @Published private(set) var isCapturing = false
    /// Modifiers held down so far, for showing them.
    @Published private(set) var capturedModifiers: UInt8 = 0

    private var listener: Any?
    private var assign: ((S99KeyTuple) -> Void)?
    /// A modifier pressed and let go on its own stands for itself.
    private var loneModifier: UInt8?

    init(_ key: Int? = nil) { self.key = key }

    func capture(_ assign: @escaping (S99KeyTuple) -> Void) {
        stopCapture()
        guard key != nil else { return }
        for window in NSApp.windows where window.firstResponder is NSTextView { window.makeFirstResponder(nil) }
        self.assign = assign
        isCapturing = true
        listener = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, isCapturing else { return event }
            receive(event)
            return nil
        }
    }

    func stopCapture() {
        if let listener { NSEvent.removeMonitor(listener) }
        listener = nil
        assign = nil
        loneModifier = nil
        if isCapturing { isCapturing = false }
        if capturedModifiers != 0 { capturedModifiers = 0 }
    }

    func receive(_ event: NSEvent) {
        guard isCapturing else { return }
        let flags = event.modifierFlags
        let modifiers: UInt8 = (flags.contains(.control) ? 0x01 : 0) | (flags.contains(.shift) ? 0x02 : 0) | (flags.contains(.option) ? 0x04 : 0) | (flags.contains(.command) ? 0x08 : 0)
        switch event.type {
        case .keyDown where !event.isARepeat:
            if event.keyCode == 53, modifiers == 0 { return stopCapture() }
            guard let usage = S99KeyCatalog.cgKeyCodeToHID[event.keyCode] else { return }
            finish(modifiers == 0 ? .key(hidUsage: usage) : .normalKey(hidUsage: usage, modifiers: modifiers))
        case .flagsChanged:
            guard let usage = S99KeyCatalog.cgKeyCodeToHID[event.keyCode] else { return }
            if event.keyCode == 57 { return finish(.key(hidUsage: usage)) } // Caps Lock reports its state, not the press
            if KeyPressMonitor.isModifierDown(event) {
                loneModifier = capturedModifiers == 0 ? usage : nil
            } else if let lone = loneModifier, lone == usage {
                return finish(.key(hidUsage: usage))
            }
            capturedModifiers = modifiers
        default:
            break
        }
    }

    private func finish(_ value: S99KeyTuple) {
        let assign = assign
        stopCapture()
        assign?(value)
    }
}

/// A colour being tried out on the picture. It reaches the keyboard only once it is applied, so changing the
/// brightness meanwhile does not send it along.
@MainActor
final class ColourTrial: ObservableObject {
    @Published var colour: S99RGBColor?
}

@MainActor
enum TextFocus {
    /// AppKit focuses the first text field of a new page, which would swallow key presses meant for
    /// the keyboard picture.
    static func release() {
        DispatchQueue.main.async {
            guard let window = NSApp.keyWindow, window.firstResponder is NSTextView else { return }
            window.makeFirstResponder(nil)
        }
    }
}

/// The keyboard picture with everything that changes while keys are chosen or pressed.
private struct StageHost: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var selection: KeySelection
    @ObservedObject var macros: MacroSession
    @ObservedObject var trial: ColourTrial
    let page: AppPage
    let layer: S99KeyLayer
    let brush: Color
    let still: Double?
    let onSelect: ((Int?) -> Void)?
    @StateObject private var keyMonitor = KeyPressMonitor()

    var body: some View {
        KeyboardStage(
            mode: stageMode,
            selection: $selection.key,
            lighting: stageLighting,
            glow: page == .overview ? 0.62 : 1,
            labels: page == .keymap ? keyLabels : page == .macros ? macroLabels : [:],
            heldKeys: page == .macros ? macros.held : keyMonitor.held,
            lamps: LampState(caps: vm.capsLockOn, num: vm.numLockOn, bar: stageLightBar, flash: vm.connectionFlash),
            onTap: tapAction,
            toggleCaps: vm.toggleCapsLock,
            toggleNum: vm.toggleNumLock,
            still: still
        )
        .onAppear { updateKeyMonitor() }
        .onChange(of: page) { _, _ in updateKeyMonitor() }
        .onChange(of: selection.key) { _, key in TextFocus.release(); onSelect?(key) }
        .onDisappear { keyMonitor.stop() }
    }

    private var stageMode: KeyboardStage.Mode {
        switch page {
        case .keymap: return .keymap(layer)
        case .lighting: return vm.deviceState.lighting.mode == .customPerKey ? .paint : .lighting
        case .macros: return .macro
        default: return .showcase
        }
    }

    /// Lighting is drawn only once it has been read, or while the user is trying effects out.
    private var stageLighting: S99LightingState? {
        switch page {
        case .lighting:
            var lighting = vm.deviceState.lighting
            if let colour = trial.colour, lighting.mode.supportsColor { lighting.color = colour; lighting.rainbowChroma = false }
            return lighting
        case .overview: return vm.deviceState.loaded.contains(.functionInfo) ? vm.deviceState.lighting : nil
        default: return nil
        }
    }

    private var stageLightBar: S99LightBarState? {
        switch page {
        case .lighting: return vm.deviceState.lightBar
        case .overview: return vm.deviceState.loaded.contains(.functionInfo) ? vm.deviceState.lightBar : nil
        default: return nil
        }
    }

    private var keyLabels: [Int: KeyboardStage.KeyLabel] {
        var labels: [Int: KeyboardStage.KeyLabel] = [:]
        for key in S99LayoutData.keys {
            let value = vm.effectiveValue(layer: layer, index: key.index)
            let pending = vm.draft[layer, key.index] != nil
            let differs = layer == .normal ? value != key.defaultValue : !value.isDisabled
            if pending || differs { labels[key.index] = .init(text: value.shortDescription, isPending: pending) }
        }
        return labels
    }

    private var tapAction: ((Int) -> Void)? {
        switch page {
        case .lighting: return { vm.paintKey($0, color: brush.s99RGB) }
        case .macros: return { macros.isChoosingTrigger ? macros.setTrigger($0, in: vm) : macros.add(key: $0, to: vm) }
        default: return nil
        }
    }

    /// The order in which the macro presses its keys.
    private var macroLabels: [Int: KeyboardStage.KeyLabel] {
        // While a key is being chosen, the whole board lies open.
        guard !macros.isChoosingTrigger, let macro = macros.macro(in: vm) else { return [:] }
        var turns: [Int: [Int]] = [:]
        for (turn, press) in S99MacroTimeline(macro.events).presses.filter({ !$0.isReleaseOnly }).enumerated() where !press.isMouse {
            guard let key = S99LayoutData.keyIndex(forHID: press.hidKeyCode, macMode: vm.deviceState.performance.osModeIsMac) else { continue }
            turns[key, default: []].append(turn + 1)
        }
        var labels = turns.mapValues { KeyboardStage.KeyLabel(text: $0.prefix(3).map(String.init).joined(separator: " ") + ($0.count > 3 ? "…" : ""), isPending: false) }
        if let position = vm.persisted.macros.firstIndex(where: { $0.id == macro.id }) {
            for trigger in vm.triggers(ofMacroAt: position) {
                labels[trigger.key] = .init(text: "触发", isPending: vm.draft[trigger.layer, trigger.key] != nil)
            }
        }
        return labels
    }

    private func updateKeyMonitor() {
        guard page == .keymap, still == nil else { keyMonitor.stop(); return }
        keyMonitor.start(
            macMode: { vm.deviceState.performance.osModeIsMac },
            isPaused: { selection.isCapturing },
            onPress: { key in
                withAnimation(.spring(duration: 0.34, bounce: 0.4)) { selection.key = selection.key == key ? nil : key }
            }
        )
    }
}

private struct KeymapMenu: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        Menu {
            Button("撤销上一步") { vm.undoKeymapEdit() }
                .keyboardShortcut("z")
                .disabled(!vm.draft.canUndo || vm.isBusy)
            Divider()
            Button("全部恢复出厂键位") { vm.stageFactoryKeymap() }.disabled(vm.isBusy)
            Menu("从备份恢复") {
                ForEach(vm.keymapBackups.prefix(12)) { backup in
                    Button(backup.date.formatted(date: .abbreviated, time: .standard)) { vm.stageBackup(backup) }
                }
            }
            .disabled(vm.keymapBackups.isEmpty)
        } label: {
            Label("更多", systemImage: "ellipsis")
        }
        .help("撤销、恢复出厂或从备份恢复")
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @ObservedObject var vm: AppViewModel
    @Binding var page: AppPage
    @Binding var showsStatus: Bool

    var body: some View {
        List(selection: Binding(get: { page }, set: { if let new = $0 { withAnimation(.easeInOut(duration: 0.25)) { page = new } } })) {
            Section("键盘") { rows(AppPage.keyboardPages) }
                .background { PlainListSelection().frame(width: 0, height: 0) }
            Section("工具") { rows(AppPage.toolPages) }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { deviceButton }
    }

    private func rows(_ pages: [AppPage]) -> some View {
        ForEach(pages) { page in
            let chosen = page == self.page
            Label { Text(page.rawValue) } icon: { Image(systemName: page.icon) }
                .fontWeight(chosen ? .medium : .regular)
                .foregroundStyle(chosen ? Theme.chosenRowText : Color.primary)
                .badge(badge(for: page))
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(chosen ? Theme.chosenRow : .clear)
                        .padding(.horizontal, 10)
                )
                .tag(page)
        }
    }

    private func badge(for page: AppPage) -> Int {
        switch page {
        case .keymap: return vm.draft.count
        case .settings: return vm.firmwareUpdate == nil ? 0 : 1
        default: return 0
        }
    }

    private var deviceButton: some View {
        Button { showsStatus.toggle() } label: {
            HStack(spacing: 11) {
                // The overview shows the charge in its middle already.
                Group {
                    if page == .overview {
                        Image(systemName: "keyboard").font(.system(size: 19)).foregroundStyle(.primary)
                    } else {
                        BatteryRing(percent: vm.deviceState.batteryPercent, isCharging: vm.deviceState.isCharging, showsUnit: true)
                    }
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(vm.deviceState.connectionMode == .disconnected ? "未连接" : "VGN S99")
                        .font(.callout.weight(.semibold))
                    Text(needsPermission ? "需要授权" : vm.deviceState.connectionMode.shortName)
                        .font(.caption)
                        .foregroundStyle(needsPermission ? Theme.pending : .secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color.primary.opacity(page == .overview ? 0 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(10)
        .popover(isPresented: $showsStatus, arrowEdge: .trailing) { DeviceStatusView(vm: vm).padding(18).frame(width: 330) }
    }

    private var needsPermission: Bool {
        vm.deviceState.connectionMode.supportsHardwareHID && !vm.hasInputMonitoring
    }
}

struct BatteryRing: View {
    let percent: Int?
    var isCharging = false
    var lineWidth: CGFloat = 3
    /// Off where the number stands next to the ring.
    var showsNumber = true
    var showsUnit = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            if let percent {
                Circle()
                    .trim(from: 0, to: Double(percent) / 100)
                    .stroke(percent <= 20 ? Color.red : Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            GeometryReader { geo in
                Group {
                    if isCharging {
                        Image(systemName: "bolt.fill")
                    } else if let percent {
                        if showsNumber { Text("\(percent)" + (showsUnit ? "%" : "")).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) }
                    } else {
                        Image(systemName: "keyboard")
                    }
                }
                .font(.system(size: geo.size.width * (showsUnit ? 0.28 : 0.36), weight: .semibold, design: .rounded))
                .foregroundStyle(percent == nil ? .secondary : .primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(percent.map { "电量 \($0)%" } ?? "电量未知")
    }
}

/// Connection details and permissions, shown from the sidebar and on the overview page.
struct DeviceStatusView: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(vm.statusMessage).font(.callout).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
                row("连接", vm.deviceState.connectionMode.displayName)
                row("固件", (vm.installedFirmware?.description ?? "切到 USB 或 2.4G 后可读") + (vm.firmwareUpdate.map { "，可更新到 \($0.version)" } ?? ""))
                row("电量", vm.deviceState.batteryPercent.map { "\($0)%" + (vm.deviceState.isCharging ? "，充电中" : "") } ?? "切到 USB 或 2.4G 后可读")
            }
            Divider()
            PermissionRow(title: "输入监控", purpose: "读写键盘里的设置", granted: vm.hasInputMonitoring, action: vm.requestInputMonitoring)
            PermissionRow(title: "辅助功能", purpose: "Mac 增强改键", granted: vm.hasAccessibility, action: vm.requestAccessibility)
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value)
        }
        .font(.callout)
    }
}

struct PermissionRow: View {
    let title: String
    let purpose: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Theme.pending)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(purpose).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("授权", action: action).glassButton().controlSize(.small) }
        }
    }
}

private struct ToastView: View {
    let text: String
    let isError: Bool

    var body: some View {
        Label(text, systemImage: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.callout.weight(.medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isError ? Theme.pending : Color.primary)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .glassSurface(Capsule())
            .padding(.bottom, 22)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityAddTraits(.isStaticText)
    }
}
