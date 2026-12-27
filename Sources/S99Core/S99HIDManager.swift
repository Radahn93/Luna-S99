import Foundation
import IOKit.hid

public enum S99HIDError: LocalizedError, Equatable {
    case noHardwareDevice
    case inputMonitoringDenied
    case openFailed(IOReturn)
    case sendFailed(IOReturn)
    case responseTimeout(String)
    /// The right answer, but not all of it.
    case incompleteAnswer(String)
    /// Unplugged, switched over or opened anew since the operation was asked for.
    case deviceChanged
    /// A typed-in request that is not a complete read.
    case refused(String)

    public var errorDescription: String? {
        switch self {
        case .noHardwareDevice:
            return "未检测到有线或 2.4G 连接的 VGN S99 键盘"
        case .inputMonitoringDenied:
            return "缺少「输入监控」权限，请在 系统设置 → 隐私与安全性 → 输入监控 中允许 Luna 后重启应用"
        case .openFailed(let code):
            return String(format: "打开 HID 设备失败 (IOReturn 0x%08X)", code)
        case .sendFailed(let code):
            return String(format: "发送 HID 报文失败 (IOReturn 0x%08X)", code)
        case .responseTimeout(let detail):
            return "键盘未响应（\(detail)）。若使用 2.4G 接收器，请确认键盘底部开关已拨至 2.4G 档且键盘已唤醒，或改用 USB 有线直连。"
        case .incompleteAnswer(let detail):
            return "键盘的回答不完整（\(detail)），没有采用。请再试一次"
        case .deviceChanged:
            return "键盘断开过或换了连接，这次操作已停下。请重新同步后再试"
        case .refused(let reason):
            return reason
        }
    }
}

/// Finds the keyboard, opens its control interface and hands it to the link, which does the talking.
public final class S99HIDManager: @unchecked Sendable {
    public var onConnectionChanged: (([S99DetectedDevice], S99Connection) -> Void)?
    public var onLog: ((HIDLogEntry) -> Void)?
    public var onPermissionChanged: ((Bool) -> Void)?
    /// The Num key went down on an S99.
    public var onNumLockPressed: (() -> Void)?

    private let link: S99KeyboardLink
    private let startLock = NSLock()
    private var hidRunLoop: CFRunLoop?
    private var hasStarted = false

    // Only touched on the HID thread.
    private var manager: IOHIDManager?
    private var managerIsOpen = false
    private var numLockLight = false
    private var opened: S99HIDTransport?
    private var session: S99SessionID?

    public init(link: S99KeyboardLink) { self.link = link }

    // MARK: - macOS TCC Input Monitoring Permission

    public static func hasInputMonitoringPermission() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public static func requestInputMonitoringPermission() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    // MARK: - Lifecycle

    /// Runs until the app quits.
    public func start() {
        startLock.lock()
        defer { startLock.unlock() }
        guard !hasStarted else { return }
        hasStarted = true
        let thread = Thread { [self] in runHIDLoop() }
        thread.name = "S99Studio.IOHIDRunLoop"
        thread.start()
    }

    public func rescanDevices() { onHIDThread { $0.refreshDeviceList() } }

    private func onHIDThread(_ body: @escaping (S99HIDManager) -> Void) {
        startLock.lock()
        let runLoop = hidRunLoop
        startLock.unlock()
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { [self] in body(self) }
        CFRunLoopWakeUp(runLoop)
    }

    // MARK: - RunLoop Setup & Callbacks

    private func runHIDLoop() {
        guard let runLoop = CFRunLoopGetCurrent() else { return }
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = mgr
        IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: S99Protocol.vendorID] as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { context, _, _, _ in
            context.map { Unmanaged<S99HIDManager>.fromOpaque($0).takeUnretainedValue().refreshDeviceList() }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { context, _, _, device in
            context.map { Unmanaged<S99HIDManager>.fromOpaque($0).takeUnretainedValue().deviceRemoved(device) }
        }, context)
        // Only the Num key is ever delivered here; other keys stay out of this process.
        IOHIDManagerSetInputValueMatching(mgr, [
            kIOHIDElementUsagePageKey: kHIDPage_KeyboardOrKeypad, kIOHIDElementUsageKey: kHIDUsage_KeypadNumLock
        ] as CFDictionary)
        IOHIDManagerRegisterInputValueCallback(mgr, { context, _, _, value in
            guard let context, IOHIDValueGetIntegerValue(value) != 0 else { return }
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element) == UInt32(kHIDPage_KeyboardOrKeypad),
                  IOHIDElementGetUsage(element) == UInt32(kHIDUsage_KeypadNumLock),
                  S99HIDManager.describe(IOHIDElementGetDevice(element)).isS99 else { return }
            Unmanaged<S99HIDManager>.fromOpaque(context).takeUnretainedValue().onNumLockPressed?()
        }, context)
        IOHIDManagerScheduleWithRunLoop(mgr, runLoop, CFRunLoopMode.defaultMode.rawValue)

        let result = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        managerIsOpen = result == kIOReturnSuccess
        let granted = Self.hasInputMonitoringPermission()
        emitLog(.info, "IOHIDManager 启动 (open=\(String(format: "0x%08X", result)), InputMonitoring=\(granted ? "已授权" : "未授权"))")
        onPermissionChanged?(granted)

        startLock.lock()
        hidRunLoop = runLoop
        startLock.unlock()
        refreshDeviceList()
        CFRunLoopRun()
    }

    private func deviceRemoved(_ removed: IOHIDDevice) {
        if opened?.hidDevice === removed { closeOpened() }
        refreshDeviceList()
    }

    // MARK: - Num Lock lamp

    /// macOS never lights this lamp because it has no Num Lock of its own; the host has to ask for it.
    public func setNumLockLight(_ on: Bool) {
        startLock.lock()
        let isRunning = hidRunLoop != nil
        if !isRunning { numLockLight = on }
        startLock.unlock()
        guard isRunning else { return }
        onHIDThread { me in
            me.numLockLight = on
            me.applyNumLockLight()
        }
    }

    private func applyNumLockLight() {
        guard managerIsOpen else { return }
        let lamp = [kIOHIDElementUsagePageKey: kHIDPage_LEDs, kIOHIDElementUsageKey: kHIDUsage_LED_NumLock] as CFDictionary
        var lit = 0
        for device in currentDevices() where Self.describe(device).isS99 {
            let elements = (IOHIDDeviceCopyMatchingElements(device, lamp, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement]) ?? []
            for element in elements where IOHIDElementGetType(element) == kIOHIDElementTypeOutput {
                let value = IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, element, 0, numLockLight ? 1 : 0)
                let result = IOHIDDeviceSetValue(device, element, value)
                if result == kIOReturnSuccess {
                    lit += 1
                } else {
                    emitLog(.error, "Num 灯设置失败: \(String(format: "0x%08X", result))")
                }
            }
        }
        emitLog(.info, "Num 灯\(numLockLight ? "点亮" : "熄灭")（\(lit) 个接口）")
    }

    // MARK: - Choosing and opening

    private func currentDevices() -> [IOHIDDevice] {
        manager.flatMap { IOHIDManagerCopyDevices($0) as? Set<IOHIDDevice> }.map(Array.init) ?? []
    }

    private func refreshDeviceList() {
        guard let mgr = manager else { return }
        if !managerIsOpen, Self.hasInputMonitoringPermission() {
            managerIsOpen = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
        }
        // A keyboard that has just connected starts with its lamp off.
        defer { if numLockLight { applyNumLockLight() } }

        let found = currentDevices().map { (hid: $0, info: Self.describe($0)) }
        let devices = found.map(\.info).sorted { ($0.isControl ? 0 : 1, $0.id) < ($1.isControl ? 0 : 1, $1.id) }
        var (control, connection) = S99Connection.choose(from: devices)
        if let control, let device = found.first(where: { $0.info.id == control.id })?.hid {
            if opened?.hidDevice !== device {
                closeOpened()
                connection.problem = open(device, control)
            }
            connection.session = session
        } else {
            closeOpened()
        }
        onPermissionChanged?(Self.hasInputMonitoringPermission())
        onConnectionChanged?(devices, connection)
    }

    private static func describe(_ device: IOHIDDevice) -> S99DetectedDevice {
        func number(_ key: String) -> Int { (IOHIDDeviceGetProperty(device, key as CFString) as? Int) ?? 0 }
        func text(_ key: String) -> String? { IOHIDDeviceGetProperty(device, key as CFString) as? String }
        let pairs = (IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]]) ?? []
        let transport = text(kIOHIDTransportKey) ?? "Unknown", product = number(kIOHIDProductIDKey)
        let mode: S99ConnectionMode
        if transport.localizedCaseInsensitiveContains("Bluetooth") {
            mode = .bluetoothLE
        } else {
            switch product {
            case S99Protocol.dongleProductID: mode = .dongle24G
            case S99Protocol.wiredProductID: mode = .wired
            default: mode = .disconnected
            }
        }
        var entry: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &entry)
        return S99DetectedDevice(
            id: String(entry, radix: 16),
            productName: text(kIOHIDProductKey) ?? "VGN Device",
            vendorID: number(kIOHIDVendorIDKey),
            productID: product,
            transport: transport,
            mode: mode,
            hasVendorCollection: pairs.contains {
                ($0[kIOHIDDeviceUsagePageKey] as? Int) == S99Protocol.vendorUsagePage && ($0[kIOHIDDeviceUsageKey] as? Int) == S99Protocol.vendorUsage
            },
            maxInputReportSize: number(kIOHIDMaxInputReportSizeKey),
            maxOutputReportSize: number(kIOHIDMaxOutputReportSizeKey),
            locationID: number(kIOHIDLocationIDKey)
        )
    }

    /// - Returns: what went wrong, if it cannot be used
    private func open(_ device: IOHIDDevice, _ info: S99DetectedDevice) -> S99Connection.Problem? {
        do {
            let transport = try S99HIDTransport(opening: device, info)
            opened = transport
            session = link.open(transport)
            emitLog(.info, "已打开硬件控制接口: \(info.productName) (\(info.mode.displayName), 0xFF1C:0x0092)")
            return nil
        } catch {
            let code: IOReturn
            if case S99HIDError.openFailed(let failure) = error { code = failure } else { code = kIOReturnError }
            emitLog(.error, "打开 \(info.productName) 失败: \(String(format: "0x%08X", code))\(code == kIOReturnNotPermitted ? " (需要输入监控权限)" : "")")
            return .cannotOpen(code)
        }
    }

    private func closeOpened() {
        guard let transport = opened else { return }
        // First the link, so that nothing is sent to it any more, then the interface itself.
        link.close()
        opened = nil
        session = nil
        transport.close()
    }

    // MARK: - Helpers

    private func emitLog(_ direction: HIDLogEntry.Direction, _ summary: String) {
        onLog?(HIDLogEntry(direction: direction, summary: summary))
    }
}

/// An opened HID interface. Opened and closed on the HID thread, where its reports arrive as well.
final class S99HIDTransport: S99Transport {
    let device: S99DetectedDevice
    let hidDevice: IOHIDDevice
    private let runLoop: CFRunLoop
    private let inbox: S99ReportInbox

    var onReport: (([UInt8]) -> Void)? {
        get { inbox.onReport }
        set { inbox.onReport = newValue }
    }

    init(opening hidDevice: IOHIDDevice, _ info: S99DetectedDevice) throws {
        let result = IOHIDDeviceOpen(hidDevice, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else { throw S99HIDError.openFailed(result) }
        self.hidDevice = hidDevice
        device = info
        runLoop = CFRunLoopGetCurrent()
        inbox = S99ReportInbox(capacity: max(S99Protocol.reportLengthWithID, info.maxInputReportSize))
        IOHIDDeviceRegisterInputReportCallback(hidDevice, inbox.buffer, inbox.capacity, S99ReportInbox.receive, inbox.context)
        IOHIDDeviceScheduleWithRunLoop(hidDevice, runLoop, CFRunLoopMode.defaultMode.rawValue)
    }

    func send(_ report: [UInt8]) throws {
        let result = IOHIDDeviceSetReport(hidDevice, kIOHIDReportTypeOutput, CFIndex(S99Protocol.reportID), report, report.count)
        if result == kIOReturnNotPermitted { throw S99HIDError.inputMonitoringDenied }
        guard result == kIOReturnSuccess else { throw S99HIDError.sendFailed(result) }
    }

    func close() {
        inbox.close()
        // This may or may not take the callback away, see `S99ReportInbox`.
        IOHIDDeviceRegisterInputReportCallback(hidDevice, inbox.buffer, inbox.capacity, nil, inbox.context)
        IOHIDDeviceUnscheduleFromRunLoop(hidDevice, runLoop, CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(hidDevice, IOOptionBits(kIOHIDOptionsTypeNone))
    }
}

/// Where IOKit delivers the reports of one connection.
///
/// IOKit does not reliably forget a callback. It looks for the one to take away by its context, but in a hash table
/// whose hash covers the callback as well, and that is nil when taking away. So the address stays in use as long as the
/// device object lives, which is longer than a connection: the receiver stays plugged in while the cable or Bluetooth
/// takes over, and afterwards the same object is opened again. 1.0.0 crashed that way, on the first report after it.
///
/// So an inbox is never freed, at the price of about a hundred bytes per connection. Closing it takes the listener away,
/// and a report that still comes finds nobody there.
final class S99ReportInbox: @unchecked Sendable {
    let buffer: UnsafeMutablePointer<UInt8>
    let capacity: Int
    private let lock = NSLock()
    private var listener: (([UInt8]) -> Void)?
    private var isClosed = false

    init(capacity: Int) {
        self.capacity = capacity
        buffer = .allocate(capacity: capacity)
        buffer.initialize(repeating: 0, count: capacity)
        _ = Unmanaged.passRetained(self)
    }

    var context: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    var onReport: (([UInt8]) -> Void)? {
        get { lock.withLock { listener } }
        set { lock.withLock { if !isClosed { listener = newValue } } }
    }

    func close() {
        lock.withLock {
            isClosed = true
            listener = nil
        }
    }

    static let receive: IOHIDReportCallback = { context, result, _, type, reportID, bytes, count in
        guard let context, result == kIOReturnSuccess, type == kIOHIDReportTypeInput, count > 0, reportID == UInt32(S99Protocol.reportID) else { return }
        Unmanaged<S99ReportInbox>.fromOpaque(context).takeUnretainedValue().onReport?(Array(UnsafeBufferPointer(start: bytes, count: count)))
    }
}
