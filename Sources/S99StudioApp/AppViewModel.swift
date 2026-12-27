import Foundation
import SwiftUI
import AppKit
import Combine
import S99Core

@MainActor
final class TrafficLog: ObservableObject {
    @Published var entries: [HIDLogEntry] = []

    func add(_ entry: HIDLogEntry) {
        entries.append(entry)
        if entries.count > 300 { entries.removeFirst(entries.count - 300) }
    }
}

@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var detectedDevices: [S99DetectedDevice] = []
    @Published public var deviceState: S99DeviceState
    @Published public var persisted: S99StudioPersistedData
    @Published public var hasInputMonitoring: Bool
    @Published public var hasAccessibility: Bool
    @Published public var macEngineRunning: Bool = false
    /// Something is being read or written that others have to wait for. Settings are not: they are written in the background.
    @Published public private(set) var isBusy: Bool = false
    @Published public var statusMessage: String = "正在扫描 VGN S99 设备…"
    @Published public var toastMessage: String? = nil
    @Published public var toastIsError: Bool = false
    /// Something the user has to know about before going on; stays until it is closed.
    @Published var notice: Notice?
    /// On its own, so that traffic does not refresh the whole window.
    let traffic = TrafficLog()
    /// Key changes waiting to be written to the keyboard.
    @Published public private(set) var draft = S99KeymapDraft()
    @Published public private(set) var keymapBackups: [S99KeymapBackup] = []
    @Published private(set) var firmwareCheck = FirmwareCheck.idle
    // Lamps on the case
    @Published private(set) var capsLockOn = false
    @Published private(set) var numLockOn = false
    @Published private(set) var connectionFlash: ConnectionFlash?
    /// Set to bring the main window to a page from outside it.
    @Published var requestedPage: AppPage?
    /// Set by the app; brings the main window up, also after it was closed.
    var openMainWindow: () -> Void = {}

    struct Notice: Equatable {
        let title: String
        let text: String
    }

    enum FirmwareCheck: Equatable {
        case idle, checking
        case found(S99FirmwareRelease)
        case failed(String)
    }

    /// Everything read from or written to the keyboard goes through here.
    let link: S99KeyboardLink
    private let hidManager: S99HIDManager
    public let macKeyEngine = MacKeyEngine()
    public let profileStore: ProfileStore
    /// Shows sample data and never touches the keyboard, the event tap or the saved settings.
    public let isDemo: Bool
    private let mayListen: () -> Bool

    /// The keyboard at the other end. What has been read belongs to its session and is worth nothing for another.
    private var connection = S99Connection()
    private var hasLookedForKeyboards = false
    /// How many operations that others have to wait for are under way.
    private var work = 0 { didSet { if isBusy != (work > 0) { isBusy = work > 0 } } }
    private var writes = 0
    private var isWritingKeys = false
    /// A keyboard was connected while there was no time to read it.
    private var wantsSync = false
    private var settingsWriter: Task<Bool, Never>?
    /// Keys painted here that the keyboard does not have yet.
    private var painted: [Int: S99RGBColor] = [:]
    /// What the light bar shows while it signals the cable.
    private var cableSignal: S99LightBarState?
    private var couldNotSave = false

    private var batteryTimer: Timer?
    private var permissionTimer: Timer?
    private var capsTimer: Timer?
    private var settingsTimer: Timer?
    private var toastClearTask: Task<Void, Never>?
    private var paintCommitTask: Task<Void, Never>?

    public convenience init(demo: Bool = false) {
        self.init(
            demo: demo, link: S99KeyboardLink(),
            store: demo ? ProfileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("S99StudioDemo-\(UUID().uuidString)")) : ProfileStore(),
            mayListen: S99HIDManager.hasInputMonitoringPermission, usesHardware: !demo
        )
    }

    /// - Parameter usesHardware: off in the tests, which connect a simulated keyboard to the link themselves
    init(demo: Bool = false, link: S99KeyboardLink, store: ProfileStore, mayListen: @escaping () -> Bool, usesHardware: Bool) {
        isDemo = demo
        self.link = link
        self.mayListen = mayListen
        hidManager = S99HIDManager(link: link)
        profileStore = store

        var initial = S99DeviceState()
        initial.normalLayer = S99LayoutData.defaultNormalMap
        initial.rawNormalKeyBytes = S99LayoutData.defaultNormalBytes
        self.deviceState = initial

        let loaded = profileStore.load()
        self.persisted = loaded
        self.draft = loaded.keymapDraft ?? S99KeymapDraft()
        self.keymapBackups = profileStore.keymapBackups()
        self.hasInputMonitoring = demo || mayListen()
        self.hasAccessibility = demo || MacKeyEngine.hasAccessibilityPermission()

        applyAppearance()
        if demo {
            loadDemoState()
            return
        }
        guard usesHardware else { return }
        setupCallbacks()
        numLockOn = loaded.numLockLight ?? false
        hidManager.setNumLockLight(numLockOn)
        hidManager.start()
        macKeyEngine.updateConfig(loaded.macEnhancement)
        if loaded.macEnhancement.engineEnabled && !hasAccessibility { showToast("Mac 增强需要「辅助功能」权限才能工作", isError: true) }
        startTimers()
    }

    private func loadDemoState() {
        deviceState.connectionMode = .wired
        deviceState.productName = "VGN S99"
        deviceState.firmwareVersion = "v1.07"
        deviceState.batteryPercent = 86
        deviceState.loaded = .all
        deviceState.isSyncedWithHardware = true
        deviceState.lighting.mode = .wave
        deviceState.lightBar.brightness = 4
        deviceState.performance.nkroEnabled = true
        let remaps: [Int: S99KeyTuple] = [
            48: .normalKey(hidUsage: 41),
            31: .normalKey(hidUsage: 33, modifiers: 0x0A)
        ]
        for (index, value) in remaps {
            deviceState.normalLayer[index] = value
            deviceState.rawNormalKeyBytes = S99Protocol.applyKeyUpdate(
                baseBytes: deviceState.rawNormalKeyBytes, keyIndex: index, value: value)
        }
        draft.stage([13: .consumerMedia(usage16: 0x00CD)], on: .normal, hardware: deviceState.normalLayer)
        statusMessage = "演示模式：不会读写键盘"
    }

    private func setupCallbacks() {
        // On the main queue, which keeps them in order.
        hidManager.onConnectionChanged = { [weak self] devices, connection in
            DispatchQueue.main.async { MainActor.assumeIsolated { _ = self?.connectionChanged(devices, connection) } }
        }

        hidManager.onNumLockPressed = { [weak self] in
            Task { @MainActor [weak self] in self?.toggleNumLock() }
        }

        hidManager.onPermissionChanged = { [weak self] granted in
            Task { @MainActor [weak self] in
                self?.hasInputMonitoring = granted
            }
        }

        let log: (HIDLogEntry) -> Void = { [weak self] entry in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.traffic.add(entry) } }
        }
        hidManager.onLog = log
        link.onLog = log

        macKeyEngine.onStatusChanged = { [weak self] running, err in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.macEngineRunning = running
                if let err = err {
                    self.showToast(err, isError: true)
                }
            }
        }
    }

    /// A keyboard came, went or changed its connection. Nothing learned from the one before holds any longer.
    /// - Returns: the reading that follows
    @discardableResult
    func connectionChanged(_ devices: [S99DetectedDevice], _ new: S99Connection) -> Task<Void, Never>? {
        let old = connection
        connection = new
        detectedDevices = devices
        hasInputMonitoring = mayListen()
        if new.session != old.session || new.mode != old.mode { forgetKeyboard() }
        if new.mode != old.mode || (new.mode == .bluetoothLE && new.productName != old.productName) {
            connectionFlash = S99ConnectionCue(mode: new.mode, productName: new.productName).map { ConnectionFlash(color: $0.color) }
        }
        deviceState.connectionMode = new.mode
        deviceState.productName = new.productName
        if new != old || !hasLookedForKeyboards { statusMessage = connectionText }
        hasLookedForKeyboards = true

        guard new.session != nil, new.session != old.session else { return nil }
        return Task {
            // On 2.4G the keyboard may be asleep or on another connection; that is no reason to alarm.
            guard await syncFromHardware(quietly: new.mode == .dongle24G), new.mode == .wired else { return }
            await signalCableIfWanted()
        }
    }

    private func forgetKeyboard() {
        paintCommitTask?.cancel()
        painted = [:]
        cableSignal = nil
        deviceState.loaded = []
        deviceState.isSyncedWithHardware = false
        deviceState.batteryPercent = nil
        deviceState.isCharging = false
        deviceState.firmwareVersion = S99DeviceState().firmwareVersion
    }

    private var connectionText: String {
        switch connection.problem {
        case .severalKeyboards?: return "接了不止一把 S99，分不清该写哪一把。只留一把，再来读写"
        case .otherKeyboard(let name)?: return "接着的是 \(name)，不是 S99，没有读写它"
        case .cannotOpen(let code)? where hasInputMonitoring: return String(format: "键盘的设置接口打不开（0x%08X），重新插拔一次试试", code)
        default: break
        }
        switch connection.mode {
        case .wired: return "已通过 USB 有线连接 VGN S99"
        case .dongle24G: return "已检测到 2.4G 接收器，请确认键盘拨到 2.4G 档"
        case .bluetoothLE: return "蓝牙下可以先改好键位，切到 USB 或 2.4G 后写入"
        case .disconnected: return "没有找到 VGN S99"
        }
    }

    /// Whether settings and keys can be read and written at all.
    var isReachable: Bool { isDemo || connection.session != nil }

    private var whyNotReachable: String {
        if connection.problem != nil, hasInputMonitoring { return connectionText }
        if connection.mode.supportsHardwareHID, !hasInputMonitoring { return "请先授予「输入监控」权限以读取键盘硬件" }
        return "请用 USB 有线或 2.4G 接收器连接 S99（当前：\(connection.mode.displayName)）"
    }

    /// Holds others back until this is done. Also when it is asked for while something else is still going on.
    private func busy<T>(_ body: () async -> T) async -> T {
        work += 1
        let result = await body()
        work -= 1
        if work == 0, wantsSync {
            wantsSync = false
            if connection.session != nil, !deviceState.isSyncedWithHardware { Task { await syncFromHardware(quietly: true) } }
        }
        return result
    }

    private func check(_ session: S99SessionID) throws {
        guard connection.session == session else { throw S99HIDError.deviceChanged }
    }

    private func startTimers() {
        batteryTimer?.invalidate()
        batteryTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(max(10, persisted.pollBatteryIntervalSeconds)), repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, hasInputMonitoring, !isBusy else { return }
                await pollBatterySilently()
            }
        }

        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.lookAtPermissions() }
        }
    }

    private func lookAtPermissions() {
        let listens = mayListen(), controls = MacKeyEngine.hasAccessibilityPermission()
        if listens != hasInputMonitoring {
            hasInputMonitoring = listens
            if listens { hidManager.rescanDevices() }
        }
        if controls != hasAccessibility {
            hasAccessibility = controls
            // The engine may never have been told about settings made while the permission was missing.
            if controls { macKeyEngine.updateConfig(persisted.macEnhancement) } else { macKeyEngine.stop() }
        }
    }

    // MARK: - Quitting

    /// Whether quitting now would leave something half written, or a change unsaved.
    var isWriting: Bool { writes > 0 || settingsWriter != nil || (!painted.isEmpty && connection.session != nil) }

    func finishWriting() async {
        if !painted.isEmpty {
            paintCommitTask?.cancel()
            await commitCustomLightingMatrix()
        }
        _ = await settingsWriter?.value
        while writes > 0 { try? await Task.sleep(nanoseconds: 50_000_000) }
    }

    // MARK: - Persistence & Toasts

    public func savePersisted() {
        persisted.keymapDraft = draft.isEmpty ? nil : draft
        do {
            try profileStore.save(persisted)
            couldNotSave = false
        } catch {
            // Once is enough; it is tried again with the next change.
            if !couldNotSave { showToast("没能保存到这台 Mac：\(error.localizedDescription)", isError: true) }
            couldNotSave = true
        }
    }

    public func showToast(_ text: String, isError: Bool = false) {
        toastMessage = text
        toastIsError = isError
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: isError ? 5_000_000_000 : 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    /// Nil puts the bar between keyboard and panel back where it usually is.
    func setBoardShare(_ share: Double?) {
        persisted.boardShare = share
        savePersisted()
    }

    // MARK: - Appearance

    var appearance: S99Appearance { persisted.appearance ?? .system }

    func setAppearance(_ appearance: S99Appearance) {
        persisted.appearance = appearance == .system ? nil : appearance
        savePersisted()
        applyAppearance()
    }

    /// Set on the application so popovers, menus and the menu bar panel follow too.
    private func applyAppearance() {
        switch appearance {
        case .system: NSApplication.shared.appearance = nil
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: - Keeping step with the keyboard

    /// The keyboard does not announce changes made with its own Fn shortcuts, so look every few seconds
    /// while the window can be seen and somebody is there.
    func followKeyboard(_ follow: Bool) {
        settingsTimer?.invalidate()
        settingsTimer = nil
        guard follow, !isDemo else { return }
        settingsTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, somebodyIsThere else { return }
                await adoptChangesMadeOnTheKeyboard()
            }
        }
    }

    private var somebodyIsThere: Bool { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 120 }

    func adoptChangesMadeOnTheKeyboard() async {
        guard work == 0, settingsWriter == nil, cableSignal == nil, hasInputMonitoring, let session = connection.session,
              deviceState.isSyncedWithHardware, deviceState.loaded.contains(.functionInfo)
        else { return }
        let known = deviceState.rawFunctionBuffer
        guard let buffer = try? await link.readSettings(on: session, quietly: true) else { return }
        // Something may have been written here while the answer was on its way.
        guard work == 0, settingsWriter == nil, connection.session == session, deviceState.rawFunctionBuffer == known, buffer != known else { return }
        adoptSettings(buffer)
    }

    // MARK: - Lamps on the case

    /// Caps Lock belongs to the system, so it is read rather than remembered.
    func watchCapsLock(_ watch: Bool) {
        capsTimer?.invalidate()
        capsTimer = nil
        guard watch else { return }
        capsLockOn = S99CapsLock.isOn
        capsTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.capsLockOn != S99CapsLock.isOn else { return }
                self.capsLockOn.toggle()
            }
        }
    }

    func toggleCapsLock() {
        if !S99CapsLock.set(!S99CapsLock.isOn) { showToast("没能切换大写锁定", isError: true) }
    }

    func toggleNumLock() {
        numLockOn.toggle()
        persisted.numLockLight = numLockOn
        savePersisted()
        guard !isDemo else { return }
        hidManager.setNumLockLight(numLockOn)
    }

    func selectLightBarMode(_ mode: S99LightBarMode) async {
        if deviceState.lightBar.brightness > 0, mode == .off {
            persisted.lightBarBrightness = deviceState.lightBar.brightness
            savePersisted()
        }
        deviceState.lightBar.select(mode, brightness: persisted.lightBarBrightness ?? 4)
        await applyFunctionSettings()
    }

    var signalsCable: Bool { persisted.signalsCable ?? false }

    func setSignalsCable(_ on: Bool) {
        persisted.signalsCable = on
        savePersisted()
        if on { Task { await signalCableIfWanted() } }
    }

    /// Lights the bar yellow for a moment after plugging in, then puts its own settings back.
    func signalCableIfWanted() async {
        guard signalsCable, cableSignal == nil, !isDemo, connection.mode == .wired, canWriteSettings, let session = connection.session else { return }
        let before = deviceState.lightBar, signal = S99LightBarState.cableSignal(from: before)
        guard signal != before else { return }
        cableSignal = signal
        persisted.lightBarBeforeSignal = before
        savePersisted()
        deviceState.lightBar = signal
        if await applyFunctionSettings() {
            await link.timing.sleep(2.5)
            // Unplugged, or reset meanwhile: then there is nothing to put back here.
            guard cableSignal == signal, connection.session == session else { return }
            await endSignal(on: session) { before.changes(from: $0, endingSignal: signal) }
        }
        cableSignal = nil
    }

    /// The app was closed or the cable pulled while the bar was signalling. Only a bar that still shows exactly the signal
    /// is put back; anything else is somebody's choice, or another keyboard.
    private func endLeftOverSignal(on session: S99SessionID) async {
        guard let before = persisted.lightBarBeforeSignal, cableSignal == nil else { return }
        let signal = S99LightBarState.cableSignal(from: before)
        await endSignal(on: session) { S99LightBarState(functionBuffer: $0) == signal ? before.changes(from: $0) : [:] }
    }

    private func endSignal(on session: S99SessionID, _ changes: @escaping @Sendable ([UInt8]) -> [Int: UInt8]) async {
        _ = await settingsWriter?.value
        writes += 1
        defer { writes -= 1 }
        guard let update = try? await link.updateSettings(on: session, changes), connection.session == session else { return }
        adoptSettings(update.after)
        persisted.lightBarBeforeSignal = nil
        savePersisted()
    }

    #if DEBUG
    func showLampsForStill() { capsLockOn = true; numLockOn = true }
    #endif

    // MARK: - Firmware

    /// Nil until the keyboard has reported its version.
    var installedFirmware: S99FirmwareVersion? { S99FirmwareVersion(deviceState.firmwareVersion) }

    /// The official release, if it is newer than what the keyboard runs.
    var firmwareUpdate: S99FirmwareRelease? {
        guard case .found(let release) = firmwareCheck, let installed = installedFirmware, release.isNewer(than: installed) else { return nil }
        return release
    }

    func checkFirmware() async {
        guard firmwareCheck != .checking else { return }
        firmwareCheck = .checking
        do {
            firmwareCheck = .found(try await S99FirmwareService.latestRelease())
        } catch {
            firmwareCheck = .failed(error.localizedDescription)
        }
    }

    // MARK: - System Permissions Helpers

    public func requestInputMonitoring() {
        S99HIDManager.requestInputMonitoringPermission()
        openPrivacyPane("Privacy_ListenEvent")
    }

    public func requestAccessibility() {
        MacKeyEngine.requestAccessibilityPermission()
        openPrivacyPane("Privacy_Accessibility")
    }

    public func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Hardware Synchronization

    public func rescanAndSync() async {
        guard !isDemo else { showToast("演示模式：不会读写键盘"); return }
        hidManager.rescanDevices()
        try? await Task.sleep(nanoseconds: 250_000_000)
        await syncFromHardware()
    }

    /// Reads everything. Only what arrived whole is taken over.
    @discardableResult
    public func syncFromHardware(quietly: Bool = false) async -> Bool {
        guard !isDemo else { return false }
        guard let session = connection.session, hasInputMonitoring else {
            if !quietly { showToast(whyNotReachable, isError: true) }
            return false
        }
        guard work == 0 else { wantsSync = true; return false }
        return await busy {
            do {
                try await readKeyboard(on: session)
                await endLeftOverSignal(on: session)
                try check(session)
                statusMessage = "已同步（\(connection.mode.displayName)）"
                if !couldNotBackUp { showToast("已读取键盘设置，电量 \(deviceState.batteryPercent ?? 0)%") }
                return true
            } catch {
                // A keyboard that has taken its place speaks for itself.
                guard connection.session == session else { return false }
                deviceState.isSyncedWithHardware = false
                statusMessage = quietly ? "已检测到 2.4G 接收器，键盘拨到 2.4G 档后点右上角同步" : error.localizedDescription
                if !quietly { showToast(error.localizedDescription, isError: true) }
                return false
            }
        }
    }

    private var couldNotBackUp = false

    private func readKeyboard(on session: S99SessionID) async throws {
        statusMessage = "正在读取电量与设置…"
        let battery = try await link.readBattery(on: session)
        try check(session)
        adoptBattery(battery)
        let settings = try await link.readSettings(on: session)
        try check(session)
        adoptSettings(settings)

        if let version = try? await link.readFirmwareVersion(on: session) {
            try check(session)
            deviceState.firmwareVersion = version
        }

        statusMessage = "正在读取键位…"
        let normal = try await link.readMatrix(.normalLayer, on: session)
        let fn = try await link.readMatrix(.fnLayer, on: session)
        try check(session)
        adoptKeymap(normal, layer: .normal)
        adoptKeymap(fn, layer: .fn)
        for layer in S99KeyLayer.allCases { draft.prune(layer, stored: deviceState.map(of: layer)) }
        savePersisted()
        do {
            try profileStore.backUpKeymap(backup(normal: normal, fn: fn))
            couldNotBackUp = false
        } catch {
            couldNotBackUp = true
            showToast("键位已读取，但没能存下备份：\(error.localizedDescription)", isError: true)
        }
        keymapBackups = profileStore.keymapBackups()

        statusMessage = "正在读取单键灯光…"
        let colours = try await link.readMatrix(.customLighting, on: session)
        try check(session)
        adoptColours(colours)
        deviceState.isSyncedWithHardware = true
    }

    private func backup(normal: [UInt8], fn: [UInt8]) -> S99KeymapBackup {
        S99KeymapBackup(normal: normal, fn: fn, product: connection.productName, connection: connection.mode, firmware: deviceState.firmwareVersion)
    }

    private func adoptBattery(_ battery: (percent: Int, isCharging: Bool)) {
        deviceState.batteryPercent = battery.percent
        deviceState.isCharging = battery.isCharging
    }

    /// Takes over what the keyboard reports. Settings changed on screen and not written yet stay on screen.
    /// - Parameter written: what has just been sent, which counts as changed on screen no longer
    private func adoptSettings(_ buffer: [UInt8], written: [Int: UInt8] = [:]) {
        var shown = buffer
        if deviceState.loaded.contains(.functionInfo) {
            var unsaved = deviceState.unsavedSettings
            for (offset, byte) in written {
                if unsaved[offset] == byte {
                    unsaved[offset] = nil
                } else if unsaved[offset] == nil {
                    unsaved[offset] = deviceState.rawFunctionBuffer[offset] // changed back while it was being written
                }
            }
            for (offset, byte) in unsaved { shown[offset] = byte }
        }
        show(settings: shown, stored: buffer)
    }

    private func show(settings shown: [UInt8], stored: [UInt8]) {
        deviceState.rawFunctionBuffer = stored
        let (lighting, performance) = S99Protocol.decodeFunctionBuffer(shown)
        let perKey = deviceState.lighting.customPerKeyColors
        deviceState.lighting = lighting
        deviceState.lighting.customPerKeyColors = perKey
        deviceState.performance = performance
        deviceState.lightBar = S99LightBarState(functionBuffer: shown)
        deviceState.loaded.insert(.functionInfo)
    }

    private func adoptKeymap(_ bytes: [UInt8], layer: S99KeyLayer) {
        switch layer {
        case .normal:
            deviceState.rawNormalKeyBytes = bytes
            deviceState.normalLayer = S99Protocol.decodeKeymap(bytes: bytes)
        case .fn:
            deviceState.rawFnKeyBytes = bytes
            deviceState.fnLayer = S99Protocol.decodeKeymap(bytes: bytes)
        }
        deviceState.loaded.insert(.layer(layer))
    }

    private func adoptColours(_ bytes: [UInt8]) {
        deviceState.rawCustomLightingBytes = bytes
        deviceState.lighting.customPerKeyColors = S99Protocol.decodeCustomLighting(bytes: bytes).merging(painted) { $1 }
        deviceState.loaded.insert(.customLighting)
    }

    /// Failures are only noted in the log.
    public func pollBatterySilently() async {
        guard let session = connection.session, let battery = try? await link.readBattery(on: session), connection.session == session else { return }
        adoptBattery(battery)
    }

    public func pollBatteryNow() async {
        guard let session = connection.session else {
            showToast(isDemo ? "演示模式：不会读写键盘" : whyNotReachable, isError: !isDemo)
            return
        }
        do {
            let battery = try await link.readBattery(on: session)
            try check(session)
            adoptBattery(battery)
            showToast("当前电量：\(battery.percent)%\(battery.isCharging ? "（充电中）" : "")")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Hardware Writes (Lighting / Performance / Keymap / Macros)

    /// True when the keyboard is reachable and its current settings are known.
    public var canWriteSettings: Bool {
        isDemo || (connection.session != nil && deviceState.loaded.contains(.functionInfo))
    }

    /// Writes the settings changed on screen, each on its own: whatever else was changed on the keyboard since it was read
    /// stays that way. While one writing is under way, further changes wait and go out together.
    /// - Returns: whether the keyboard holds what is on screen
    @discardableResult
    public func applyFunctionSettings() async -> Bool {
        guard !isDemo else { return true }
        guard connection.mode.supportsHardwareHID else {
            showToast("蓝牙下只能预览，切到 USB 或 2.4G 后才能写入键盘")
            return false
        }
        guard let session = connection.session else {
            showToast(whyNotReachable, isError: true)
            return false
        }
        guard deviceState.loaded.contains(.functionInfo) else {
            showToast("还没有读到键盘当前的设置，为避免覆盖它们，这次没有写入。请先同步。", isError: true)
            return false
        }
        // It looks for further changes before it ends.
        if let settingsWriter { return await settingsWriter.value }
        let writer = Task { await writeSettings(on: session) }
        settingsWriter = writer
        return await writer.value
    }

    private func writeSettings(on session: S99SessionID) async -> Bool {
        defer { settingsWriter = nil }
        var last: [Int: UInt8] = [:]
        while true {
            guard connection.session == session else { return false }
            let changes = deviceState.unsavedSettings
            // The same again, although the keyboard has it: writing it once more would never end.
            if changes.isEmpty || changes == last { return true }
            last = changes
            do {
                let update = try await link.updateSettings(on: session) { _ in changes }
                guard connection.session == session else { return false }
                guard update.isConfirmed else {
                    show(settings: update.after, stored: update.after)
                    showToast("键盘没有接受这项改动，已换回它现在的设置", isError: true)
                    return false
                }
                adoptSettings(update.after, written: changes)
            } catch {
                guard connection.session == session else { return false }
                if let stop = error as? S99WriteInterrupted {
                    if let actual = stop.actual {
                        show(settings: actual, stored: actual)
                        showToast("写到一半断了，已重新读取键盘现在的设置：\(error.localizedDescription)", isError: true)
                    } else {
                        // Part of it may have arrived. Until it has been read again, nothing is built on it.
                        show(settings: deviceState.rawFunctionBuffer, stored: deviceState.rawFunctionBuffer)
                        deviceState.loaded.remove(.functionInfo)
                        deviceState.isSyncedWithHardware = false
                        showToast("不确定写进去没有，请重新同步：\(error.localizedDescription)", isError: true)
                    }
                } else {
                    show(settings: deviceState.rawFunctionBuffer, stored: deviceState.rawFunctionBuffer)
                    showToast("没有写入：\(error.localizedDescription)", isError: true)
                }
                return false
            }
        }
    }

    public func toggleBacklightQuick() async {
        deviceState.lighting.enabled.toggle()
        await applyFunctionSettings()
    }

    public func toggleOSModeQuick() async {
        deviceState.performance.osModeIsMac.toggle()
        await applyFunctionSettings()
    }

    // MARK: - Keymap editing

    /// What the keyboard currently holds, or the factory map until it has been read.
    public func hardwareValue(layer: S99KeyLayer, index: Int) -> S99KeyTuple {
        let map = layer == .normal ? deviceState.normalLayer : deviceState.fnLayer
        return map[index] ?? S99LayoutData.defaultValue(layer: layer, index: index)
    }

    /// The value shown to the user, including changes not yet written.
    public func effectiveValue(layer: S99KeyLayer, index: Int) -> S99KeyTuple {
        draft[layer, index] ?? hardwareValue(layer: layer, index: index)
    }

    public func stageKey(layer: S99KeyLayer, index: Int, value: S99KeyTuple) {
        stageKeys([index: value], layer: layer)
    }

    /// - Parameter keepsAll: also those equal to what is shown now, because the keyboard has not been read and may hold
    ///   something else. What it holds already is dropped once that is known.
    public func stageKeys(_ values: [Int: S99KeyTuple], layer: S99KeyLayer, keepsAll: Bool = false) {
        let values = layer == .normal ? keepingFn(values) : values
        let hardware = keepsAll ? [:] : Dictionary(uniqueKeysWithValues: values.keys.map { ($0, hardwareValue(layer: layer, index: $0)) })
        draft.stage(values, on: layer, hardware: hardware)
        savePersisted()
    }

    /// Without any Fn key on the main layer, the keyboard's own Fn functions could not be reached any more.
    private func keepingFn(_ values: [Int: S99KeyTuple]) -> [Int: S99KeyTuple] {
        let isThere = S99LayoutData.keys.contains { (values[$0.index] ?? effectiveValue(layer: .normal, index: $0.index)) == .fnKey }
        let kept = isThere ? values : values.filter { effectiveValue(layer: .normal, index: $0.key) != .fnKey }
        if kept.count < values.count { showToast("主层至少要留一个 Fn 键，这个键没有改", isError: true) }
        return kept
    }

    /// Takes back the change to one key.
    func withdrawKey(layer: S99KeyLayer, index: Int) {
        draft.withdraw(layer, index)
        savePersisted()
    }

    /// Queues the factory value for every key on both layers.
    public func stageFactoryKeymap() {
        for layer in S99KeyLayer.allCases {
            stageKeys(Dictionary(uniqueKeysWithValues: S99LayoutData.keys.map {
                ($0.index, S99LayoutData.defaultValue(layer: layer, index: $0.index))
            }), layer: layer, keepsAll: !isDemo && !deviceState.loaded.contains(.layer(layer)))
        }
    }

    public func stageBackup(_ backup: S99KeymapBackup) {
        var lost = 0
        for (layer, bytes) in [(S99KeyLayer.normal, backup.normal), (.fn, backup.fn)] {
            let map = S99Protocol.decodeKeymap(bytes: bytes).filter { S99LayoutData.byIndex[$0.key] != nil }
            // The backup knows macros by position only, and that one may be gone from the list.
            let values = map.filter { ($0.value.macroTrigger?.index ?? -1) < persisted.macros.count }
            lost += map.count - values.count
            stageKeys(values, layer: layer, keepsAll: !isDemo && !deviceState.loaded.contains(.layer(layer)))
        }
        if lost > 0 {
            showToast("\(lost) 个宏触发键没有恢复：它们的宏已经不在列表里", isError: true)
        } else if macroEditCount > 0 {
            showToast("其中有宏触发键，请到「宏」页核对后一起写入")
        }
    }

    @discardableResult
    public func undoKeymapEdit() -> [S99KeymapDraft.Change] {
        guard !isWritingKeys else { return [] }
        let changes = draft.undo()
        savePersisted()
        return changes
    }

    public func discardKeymapEdits() {
        guard !isWritingKeys else { return }
        draft.discard()
        savePersisted()
    }

    /// Changes that give a key a macro wait for the macro page: the keyboard knows macros by position only, so without the
    /// list that belongs to them the key would play whatever is in that place now.
    var macroEditCount: Int { S99KeyLayer.allCases.map { draft.edits(on: $0).filter(\.value.isMacro).count }.reduce(0, +) }

    private var plainEdits: [S99KeyLayer: [Int: S99KeyTuple]] {
        Dictionary(uniqueKeysWithValues: S99KeyLayer.allCases.map { ($0, draft.edits(on: $0).filter { !$0.value.isMacro }) })
    }

    public var canWriteKeymap: Bool { draft.count > macroEditCount && !isBusy && isReachable }

    /// Writes the pending edits as they are at this moment, all but those that need macros.
    public func writeKeymap() async {
        guard canWriteKeymap else { return }
        let keys = plainEdits, total = keys.values.map(\.count).reduce(0, +)
        guard await write(S99KeyWrite(keys: keys)) else { return }
        showToast(total == 1 ? "已写入键盘" : "\(total) 个按键已写入键盘")
    }

    /// - Parameter bindings: the keys that played macros when the user agreed; nil if that does not matter
    /// - Returns: whether everything is in the keyboard and nothing else has changed. If not, the user has been told.
    private func write(_ plan: S99KeyWrite, expecting bindings: [S99KeyLayer: [Int: S99KeyTuple]]? = nil) async -> Bool {
        // Only these are settled afterwards. The plan may hold keys that were never pending.
        let pending = Dictionary(uniqueKeysWithValues: plan.keys.map { layer, keys in (layer, keys.filter { draft[layer, $0.key] == $0.value }) })
        if isDemo {
            let before: [S99KeyLayer: [UInt8]] = [.normal: deviceState.rawNormalKeyBytes, .fn: deviceState.rawFnKeyBytes]
            do {
                for (layer, bytes) in try plan.applied(to: before) {
                    let old = deviceState.map(of: layer)
                    adoptKeymap(bytes, layer: layer)
                    draft.settle(layer, written: pending[layer] ?? [:], stored: deviceState.map(of: layer), before: old)
                }
                savePersisted()
                return true
            } catch {
                showToast(error.localizedDescription, isError: true)
                return false
            }
        }
        guard let session = connection.session else { showToast(whyNotReachable, isError: true); return false }
        let store = profileStore, template = backup(normal: [], fn: [])
        writes += 1
        isWritingKeys = true
        defer { writes -= 1; isWritingKeys = false }
        return await busy {
            do {
                let report = try await link.writeKeys(on: session, plan) { before in
                    for (layer, known) in bindings ?? [:] where MacroWritePlan.triggers(in: before[layer] ?? []) != known { throw S99KeyWriteError.keymapChanged }
                    do {
                        try store.backUpKeymap(S99KeymapBackup(
                            normal: before[.normal] ?? [], fn: before[.fn] ?? [], product: template.product, connection: template.connection, firmware: template.firmware
                        ))
                    } catch { throw S99KeyWriteError.notBackedUp(error.localizedDescription) }
                }
                settle(report, pending, on: session)
                if !report.isComplete { notice = Notice(title: "没有全部写好", text: explanation(of: report)) }
                return report.isComplete
            } catch {
                keymapBackups = profileStore.keymapBackups()
                showToast(error.localizedDescription, isError: true)
                return false
            }
        }
    }

    private func settle(_ report: S99KeyWriteReport, _ pending: [S99KeyLayer: [Int: S99KeyTuple]], on session: S99SessionID) {
        keymapBackups = profileStore.keymapBackups()
        for (layer, entry) in report.layers {
            guard let bytes = entry.bytes else {
                if connection.session == session {
                    deviceState.loaded.remove(.layer(layer))
                    deviceState.isSyncedWithHardware = false
                }
                continue
            }
            draft.settle(
                layer, written: pending[layer] ?? [:], stored: S99Protocol.decodeKeymap(bytes: bytes), before: S99Protocol.decodeKeymap(bytes: report.before[layer] ?? [])
            )
            if connection.session == session { adoptKeymap(bytes, layer: layer) }
        }
        savePersisted()
    }

    private func explanation(of report: S99KeyWriteReport) -> String {
        func names(_ slots: [Int]) -> String {
            slots.prefix(8).map { S99LayoutData.byIndex[$0]?.name ?? "第 \($0) 格" }.joined(separator: "、") + (slots.count > 8 ? " 等 \(slots.count) 个" : "")
        }
        var lines: [String] = []
        switch report.macros {
        case .notAsked: break
        case .sent: lines.append("宏已经发到键盘，但触发键没有全部写好。先别按它们，可能会播放别的宏。")
        case .interrupted(let reason): lines.append("宏只发出一部分就断了，键盘里的宏可能不完整，先别按宏触发键。再写一次会整张替换。\n原因：\(reason)")
        }
        for layer in S99KeyLayer.allCases {
            guard let entry = report.layers[layer] else { continue }
            switch entry.outcome {
            case .unchanged: break
            case .confirmed: lines.append("\(layer.title)：已写入并核对。")
            case .notStarted: if draft.edits(on: layer).count > 0 { lines.append("\(layer.title)：还没有写，改动仍在待写入里。") }
            case .differs(let difference):
                if !difference.missed.isEmpty { lines.append("\(layer.title)：\(names(difference.missed)) 读回来和写入的不一样，仍在待写入里。") }
                if !difference.disturbed.isEmpty { lines.append("\(layer.title)：没有改过的 \(names(difference.disturbed)) 也变了。") }
            case .interrupted(let reason):
                lines.append("\(layer.title)：写到一半断了。" + (entry.bytes == nil ? "现在读不到键盘，不确定写进去多少，请重新同步。" : "已重新读取，生效的已从待写入里去掉。") + "\n原因：\(reason)")
            }
        }
        lines.append("没有自动重发。写入前的键位已备份，可在键位页的「更多 → 从备份恢复」找回。")
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Macros and the keys that play them

    /// The keys that play a macro, pending changes included, main layer first.
    func triggers(ofMacroAt position: Int) -> [(layer: S99KeyLayer, key: Int, value: S99KeyTuple)] {
        S99KeyLayer.allCases.flatMap { layer in
            S99LayoutData.keys.compactMap { key in
                let value = effectiveValue(layer: layer, index: key.index)
                return value.macroTrigger?.index == position ? (layer, key.index, value) : nil
            }
        }
    }

    /// Makes one key of the main layer play a macro, in place of the one that did so far.
    /// - Parameter key: nil to leave the macro without a key
    func setTrigger(ofMacroAt position: Int, key: Int?, mode: S99MacroTriggerMode, repeatCount: Int) {
        var changes: [Int: S99KeyTuple] = [:]
        for old in triggers(ofMacroAt: position) where old.layer == .normal {
            changes[old.key] = S99LayoutData.defaultValue(layer: .normal, index: old.key)
        }
        if let key { changes[key] = .macro(index: UInt8(clamping: position), mode: mode, repeatCount: UInt8(clamping: repeatCount)) }
        if !changes.isEmpty { stageKeys(changes, layer: .normal) }
    }

    /// Removes a macro. Its keys go back to what they were made for, and the keys of the macros behind it
    /// follow these to their new positions.
    func removeMacro(at position: Int) {
        var touched: [S99KeyLayer: Set<Int>] = [:]
        for layer in S99KeyLayer.allCases {
            var changes: [Int: S99KeyTuple] = [:]
            for key in S99LayoutData.keys {
                let value = effectiveValue(layer: layer, index: key.index)
                guard let played = value.macroTrigger?.index, played >= position else { continue }
                changes[key.index] = played == position
                    ? S99LayoutData.defaultValue(layer: layer, index: key.index) : value.movedMacro(to: played - 1)
            }
            touched[layer] = Set(changes.keys)
            if !changes.isEmpty { stageKeys(changes, layer: layer) }
        }
        persisted.macros.remove(at: position)
        draft.forgetStepsWithMacros(and: touched)
        savePersisted()
    }

    var hasPendingTriggers: Bool { !MacroWritePlan(vm: self).write.keys.values.allSatisfy(\.isEmpty) }

    /// What stands in the way of writing the macros, in the user's words; empty if nothing does.
    var macroProblems: [String] { S99Protocol.problems(in: persisted.macros).compactMap(\.errorDescription) }

    /// Whether it is known which keys play macros now. Without that nobody could say what writing would change.
    var knowsTriggers: Bool { isDemo || deviceState.loaded.isSuperset(of: [.normalLayer, .fnLayer]) }

    /// Everything in one go, exactly as it was shown when asking: the macros first, then the keys that play them. Other
    /// pending key changes wait for the keymap page.
    func writeMacros(_ plan: MacroWritePlan) async {
        savePersisted()
        guard isDemo || connection.mode.supportsHardwareHID else {
            showToast("宏已保存在这台 Mac，切到 USB 或 2.4G 后可写入键盘")
            return
        }
        guard !isBusy else { return }
        if let problem = S99Protocol.problems(in: plan.write.macros ?? []).first { showToast(problem.localizedDescription, isError: true); return }
        guard knowsTriggers else {
            showToast("还没有读到键盘现在的键位，不知道哪些键绑着宏，这次没有写入。请先同步。", isError: true)
            return
        }
        guard await write(plan.write, expecting: isDemo ? nil : plan.triggersNow) else { return }
        showToast(plan.thanks)
    }

    func writeMacros() async { await writeMacros(MacroWritePlan(vm: self)) }

    // MARK: - Per-key lighting

    /// Paints a key on screen at once; the keyboard is updated shortly after the last stroke.
    public func paintKey(_ index: Int, color: S99RGBColor) {
        // Right away rather than with the colours: whoever chooses another effect before those are written wants to keep that.
        deviceState.lighting.mode = .customPerKey
        paint([index: color])
        paintCommitTask?.cancel()
        paintCommitTask = Task { [weak self] in
            await self?.link.timing.sleep(0.7)
            guard !Task.isCancelled else { return }
            await self?.commitCustomLightingMatrix()
        }
    }

    private func paint(_ colours: [Int: S99RGBColor]) {
        painted.merge(colours) { $1 }
        deviceState.lighting.customPerKeyColors.merge(colours) { $1 }
    }

    /// Writes the painted keys, and only these.
    public func commitCustomLightingMatrix() async {
        guard !isDemo else { painted = [:]; return }
        guard connection.mode.supportsHardwareHID else {
            showToast("蓝牙下只能预览，切到 USB 或 2.4G 后才能写入键盘")
            return
        }
        guard let session = connection.session, deviceState.loaded.contains(.customLighting) else {
            showToast("还没有读到键盘当前的单键灯光，为避免覆盖它们，这次没有写入。请先同步。", isError: true)
            return
        }
        let strokes = painted
        guard !strokes.isEmpty else { return }
        writes += 1
        defer { writes -= 1 }
        // The effect that shows the colours, unless another one has been chosen since. If the keyboard does not take it,
        // the colours stay out as well.
        if deviceState.lighting.mode == .customPerKey, await !applyFunctionSettings() {
            dropPainted(strokes)
            return
        }
        guard connection.session == session else { return }
        await busy {
            do {
                let update = try await link.updateColours(on: session, strokes)
                guard connection.session == session else { return }
                dropPainted(strokes)
                adoptColours(update.after)
                if !update.difference.isEmpty {
                    let count = update.difference.missed.count + update.difference.disturbed.count
                    showToast("有 \(count) 个键的颜色读回来和写入的不一样，已换成键盘现在的颜色", isError: true)
                }
            } catch {
                guard connection.session == session else { return }
                dropPainted(strokes)
                if let stop = error as? S99WriteInterrupted {
                    if let actual = stop.actual { adoptColours(actual) } else { deviceState.loaded.remove(.customLighting) }
                    showToast("颜色写到一半断了，\(stop.actual == nil ? "请重新同步" : "已换成键盘现在的颜色")：\(error.localizedDescription)", isError: true)
                } else {
                    showToast("没有写入：\(error.localizedDescription)", isError: true)
                }
            }
        }
    }

    /// Forgets strokes that have been dealt with; a key painted again since then keeps its newer colour.
    private func dropPainted(_ strokes: [Int: S99RGBColor]) {
        painted = painted.filter { strokes[$0.key] != $0.value }
        deviceState.lighting.customPerKeyColors = S99Protocol.decodeCustomLighting(bytes: deviceState.rawCustomLightingBytes).merging(painted) { $1 }
    }

    public func applyCustomPreset(_ generator: (S99KeyDefinition) -> S99RGBColor) async {
        paintCommitTask?.cancel()
        deviceState.lighting.mode = .customPerKey
        paint(Dictionary(uniqueKeysWithValues: S99LayoutData.keys.map { ($0.index, generator($0)) }))
        await commitCustomLightingMatrix()
    }

    // MARK: - Diagnostics

    func diagnosticRead(_ hex: String) async -> String {
        guard let session = connection.session else { return whyNotReachable }
        do { return try await link.diagnosticRead(on: session, hex: hex) } catch { return error.localizedDescription }
    }

    // MARK: - Factory reset

    public func factoryResetKeyboard() async {
        guard !isDemo else { showToast("演示模式：不会读写键盘"); return }
        guard let session = connection.session else { showToast(whyNotReachable, isError: true); return }
        _ = await settingsWriter?.value
        guard work == 0 else { showToast("键盘正忙，等一下再试", isError: true); return }
        // Nothing planned before may be written after it.
        paintCommitTask?.cancel()
        painted = [:]
        cableSignal = nil
        persisted.lightBarBeforeSignal = nil
        savePersisted()

        writes += 1
        defer { writes -= 1 }
        await busy {
            do {
                // The key map can be brought back later, but only if it is really there.
                let normal = try await link.readMatrix(.normalLayer, on: session), fn = try await link.readMatrix(.fnLayer, on: session)
                do { try profileStore.backUpKeymap(backup(normal: normal, fn: fn)) } catch { throw S99KeyWriteError.notBackedUp(error.localizedDescription) }
                keymapBackups = profileStore.keymapBackups()
                try await link.factoryReset(on: session)
            } catch {
                showToast("没有恢复出厂：\(error.localizedDescription)", isError: true)
                return
            }
            // The keyboard does not answer. Whatever was known about it is out of date, whether it did it or not.
            deviceState.loaded = []
            deviceState.isSyncedWithHardware = false
            for attempt in 0..<3 {
                if attempt > 0 { await link.timing.sleep(1.5) }
                guard let now = connection.session, (try? await readKeyboard(on: now)) != nil else { continue }
                statusMessage = "已同步（\(connection.mode.displayName)）"
                tellAboutReset()
                return
            }
            statusMessage = "已发送恢复请求，还没有确认结果"
            notice = Notice(title: "暂时无法确认结果", text: "已发送恢复出厂的请求，但之后读不到键盘。请重新连接键盘，再点右上角同步。没有自动重发。")
        }
    }

    private func tellAboutReset() {
        let changed = S99KeyLayer.allCases.flatMap { layer in
            S99LayoutData.keys.filter { deviceState.map(of: layer)[$0.index] != S99LayoutData.defaultValue(layer: layer, index: $0.index) }.map { (layer == .fn ? "Fn + " : "") + $0.name }
        }
        guard !changed.isEmpty else { showToast("键盘已恢复出厂设置，键位已核对"); return }
        notice = Notice(
            title: "键位和出厂时不完全一样",
            text: "恢复请求已发送，也重新读到了键盘，但还有 \(changed.count) 个键不是出厂键位：\(changed.prefix(8).joined(separator: "、"))\(changed.count > 8 ? " 等" : "")。可能键盘没有执行。需要的话，在键位页的「更多」里选「全部恢复出厂键位」再写入。"
        )
    }

    // MARK: - Mac System-Level Enhancement Engine

    public func applyMacEnhancement() {
        savePersisted()
        guard !isDemo else { return }
        // Always handed over, so that it is up to date when the permission comes later.
        macKeyEngine.updateConfig(persisted.macEnhancement)
        if persisted.macEnhancement.engineEnabled && !MacKeyEngine.hasAccessibilityPermission() {
            hasAccessibility = false
            requestAccessibility()
            showToast("请在「系统设置 → 隐私与安全性 → 辅助功能」中启用 Luna", isError: true)
        }
    }

    public func toggleMacEngineQuick() {
        persisted.macEnhancement.engineEnabled.toggle()
        applyMacEnhancement()
    }
}
