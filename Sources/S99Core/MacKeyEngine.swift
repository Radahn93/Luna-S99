import Foundation
import ApplicationServices
import AppKit

/// System-level macOS keyboard enhancement engine powered by CGEventTap.
/// Works seamlessly across ALL connection modes of VGN S99 — including Bluetooth LE, 2.4G, and USB!
public final class MacKeyEngine: @unchecked Sendable {
    public var onStatusChanged: ((Bool, String?) -> Void)?

    private enum Phase { case stopped, starting, running }

    private let lock = NSLock()
    private var config = MacEnhancementConfig()
    private var phase = Phase.stopped
    /// Goes up with every start and stop, so that a thread that was still starting notices when it is no longer wanted.
    private var generation = 0
    private var eventTap: CFMachPort?
    private var tapRunLoop: CFRunLoop?

    /// Held while an event is being transformed, and while everything held down is let go at the end.
    private let pipeline = NSLock()
    // State for "Tap CapsLock -> Escape / Hold CapsLock -> Control"
    private var capsDownTime: CFAbsoluteTime = 0
    private var capsIsHeld: Bool = false
    private var capsUsedAsModifier: Bool = false
    /// What keys were turned into when they went down. They come up as the same, even if another app is in front by then or
    /// the rule is gone.
    private var held: [UInt16: UInt16] = [:]
    private var heldMedia: [UInt16: Int32] = [:]
    private var heldModifiers: [UInt16: HeldModifier] = [:]

    /// A modifier that works as an ordinary key while it is down.
    private struct HeldModifier {
        let target: UInt16
        /// Its flag, which other keys must not show meanwhile.
        let mask: CGEventFlags
    }

    // Synthetic marker tag so we never re-intercept our own injected events
    private static let syntheticEventTag: Int64 = 0x5339_394D // "S99M"

    // The tests stand in for these.
    private let mayControl: () -> Bool
    private let spawn: (@escaping () -> Void) -> Void
    private let post: (CGEvent) -> Void
    private let frontApp: () -> String

    public convenience init() {
        self.init(
            mayControl: Self.hasAccessibilityPermission,
            spawn: { body in
                let thread = Thread(block: body)
                thread.name = "S99Studio.MacKeyEngine"
                thread.start()
            },
            post: { $0.post(tap: .cghidEventTap) },
            frontApp: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
        )
    }

    init(mayControl: @escaping () -> Bool, spawn: @escaping (@escaping () -> Void) -> Void, post: @escaping (CGEvent) -> Void, frontApp: @escaping () -> String) {
        self.mayControl = mayControl
        self.spawn = spawn
        self.post = post
        self.frontApp = frontApp
    }

    deinit {
        stop()
    }

    // MARK: - Accessibility Permission

    public static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public static func requestAccessibilityPermission() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: - Configuration

    /// Takes over the settings and starts or stops accordingly. Doing so twice changes nothing.
    public func updateConfig(_ newConfig: MacEnhancementConfig) {
        lock.lock()
        config = newConfig
        lock.unlock()
        if newConfig.engineEnabled { start() } else { stop() }
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return phase == .running
    }

    // MARK: - Start / Stop

    /// Does nothing while it is running, already starting, switched off, or not permitted.
    private func start() {
        lock.lock()
        guard phase == .stopped, config.engineEnabled, mayControl() else { lock.unlock(); return }
        phase = .starting
        generation += 1
        let mine = generation
        lock.unlock()
        spawn { [weak self] in self?.runEventTapLoop(mine) }
    }

    public func stop() {
        lock.lock()
        let tap = eventTap, runLoop = tapRunLoop
        phase = .stopped
        generation += 1
        eventTap = nil
        tapRunLoop = nil
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
        letGo()
        onStatusChanged?(false, nil)
    }

    /// Nothing may stay down once nobody watches for its release.
    private func letGo() {
        pipeline.lock()
        defer { pipeline.unlock() }
        for target in Array(held.values) + heldModifiers.values.map(\.target) { postSyntheticKey(keyCode: target, isKeyDown: false) }
        for media in heldMedia.values { postSystemMediaKey(media, isKeyDown: false) }
        held = [:]
        heldModifiers = [:]
        heldMedia = [:]
        capsIsHeld = false
        capsUsedAsModifier = false
    }

    private func runEventTapLoop(_ mine: Int) {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo = userInfo else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<MacKeyEngine>.fromOpaque(userInfo).takeUnretainedValue()
            return engine.handleEvent(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: ctx
        ) else {
            lock.lock()
            let isWanted = generation == mine
            if isWanted { phase = .stopped }
            lock.unlock()
            if isWanted { onStatusChanged?(false, "创建 CGEventTap 失败，请检查「辅助功能」和「输入监控」权限") }
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let runLoop = CFRunLoopGetCurrent()

        lock.lock()
        // Switched off while it was starting.
        guard generation == mine, phase == .starting else {
            lock.unlock()
            CFMachPortInvalidate(tap)
            return
        }
        phase = .running
        eventTap = tap
        tapRunLoop = runLoop
        CFRunLoopAddSource(runLoop, source, .commonModes)
        lock.unlock()

        CGEvent.tapEnable(tap: tap, enable: true)
        onStatusChanged?(true, nil)
        CFRunLoopRun()
    }

    // MARK: - Event Transformation Pipeline

    func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap = tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Skip our own synthetic events to prevent infinite recursion
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        lock.lock()
        let cfg = config
        lock.unlock()

        guard cfg.engineEnabled else {
            return Unmanaged.passUnretained(event)
        }

        pipeline.lock()
        defer { pipeline.unlock() }
        let physicalKey = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        // Which side of a modifier is down only shows in these bits, and only before anything is swapped.
        let isModifierDown = Self.deviceBit[physicalKey].map { event.flags.rawValue & $0 != 0 }
        var keyCode = physicalKey
        var flags = event.flags

        // 1. CapsLock Advanced Modes (keyCode 57)
        if cfg.capsLockMode != .normal {
            if keyCode == 57 {
                return handleCapsLockEvent(type: type, event: event, mode: cfg.capsLockMode)
            }
            if capsIsHeld && cfg.capsLockMode == .tapEscHoldCtrl && (type == .keyDown || type == .keyUp) {
                capsUsedAsModifier = true
                flags.insert(.maskControl)
                flags.remove(.maskAlphaShift)
                event.flags = flags
            }
            if cfg.capsLockMode == .control && capsIsHeld {
                flags.insert(.maskControl)
                flags.remove(.maskAlphaShift)
                event.flags = flags
            }
        }

        // 2. Command <-> Option Swap (fixes Windows-layout Bluetooth/USB keyboards instantly)
        if cfg.swapCommandAndOption {
            if type == .flagsChanged {
                switch keyCode {
                case 55: keyCode = 58 // L-Cmd -> L-Opt
                case 58: keyCode = 55 // L-Opt -> L-Cmd
                case 54: keyCode = 61 // R-Cmd -> R-Opt
                case 61: keyCode = 54 // R-Opt -> R-Cmd
                default: break
                }
                event.setIntegerValueField(.keyboardEventKeycode, value: Int64(keyCode))
            }
            let hasCmd = flags.contains(.maskCommand)
            let hasOpt = flags.contains(.maskAlternate)
            if hasCmd != hasOpt {
                if hasCmd {
                    flags.remove(.maskCommand)
                    flags.insert(.maskAlternate)
                } else {
                    flags.remove(.maskAlternate)
                    flags.insert(.maskCommand)
                }
                event.flags = flags
            }
        }

        // 3. A modifier that a rule turns into an ordinary key. It reports a change of flags, not a press.
        if type == .flagsChanged, let isDown = isModifierDown {
            if let modifier = heldModifiers[physicalKey], !isDown {
                heldModifiers[physicalKey] = nil
                postSyntheticKey(keyCode: modifier.target, isKeyDown: false, flags: withoutHeldModifiers(flags))
                return nil
            }
            if isDown, heldModifiers[physicalKey] == nil, let target = target(of: keyCode, in: cfg), MacRemapRule.canEnd(in: target), let mask = Self.mask[keyCode] {
                heldModifiers[physicalKey] = HeldModifier(target: target, mask: mask)
                postSyntheticKey(keyCode: target, isKeyDown: true, flags: withoutHeldModifiers(flags))
                return nil
            }
        }
        if !heldModifiers.isEmpty {
            flags = withoutHeldModifiers(flags)
            event.flags = flags
        }

        // 4. F1-F12 Media Keys Mapping (when enabled & no Fn/Cmd/Ctrl held)
        if type == .keyUp, let media = heldMedia.removeValue(forKey: physicalKey) {
            postSystemMediaKey(media, isKeyDown: false)
            return nil
        }
        if cfg.fRowAsMediaKeys && type == .keyDown {
            let noMods = !flags.contains(.maskCommand) && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
            if noMods, let mediaKeyType = mediaKeyForFKey(keyCode) {
                heldMedia[physicalKey] = mediaKeyType
                postSystemMediaKey(mediaKeyType, isKeyDown: true)
                return nil // Consume original F-key event
            }
        }

        // 5. Custom Remap Rules (global or per-app Bundle ID)
        if type == .keyDown {
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if !isRepeat { held[physicalKey] = target(of: keyCode, in: cfg) }
            if let target = held[physicalKey] { event.setIntegerValueField(.keyboardEventKeycode, value: Int64(target)) }
        } else if type == .keyUp, let target = held.removeValue(forKey: physicalKey) {
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(target))
        }

        return Unmanaged.passUnretained(event)
    }

    private func target(of keyCode: UInt16, in config: MacEnhancementConfig) -> UInt16? {
        let rules = config.customRules.filter { $0.enabled && $0.sourceCGKeyCode == keyCode }
        guard !rules.isEmpty else { return nil }
        let front = rules.contains { !$0.bundleIDFilter.isEmpty } ? frontApp() : ""
        return rules.first { $0.bundleIDFilter.isEmpty || $0.bundleIDFilter.caseInsensitiveCompare(front) == .orderedSame }?.targetCGKeyCode
    }

    /// The bits by which the system tells left from right (NX_DEVICE…KEYMASK).
    private static let deviceBit: [UInt16: UInt64] = [59: 0x1, 56: 0x2, 60: 0x4, 55: 0x8, 54: 0x10, 58: 0x20, 61: 0x40, 62: 0x2000]
    private static let otherSide: [UInt16: UInt16] = [59: 62, 62: 59, 56: 60, 60: 56, 55: 54, 54: 55, 58: 61, 61: 58]
    private static let mask: [UInt16: CGEventFlags] = [
        59: .maskControl, 62: .maskControl, 56: .maskShift, 60: .maskShift, 55: .maskCommand, 54: .maskCommand, 58: .maskAlternate, 61: .maskAlternate
    ]

    /// Takes out the modifiers that work as ordinary keys, unless their twin on the other side is really held.
    private func withoutHeldModifiers(_ flags: CGEventFlags) -> CGEventFlags {
        var flags = flags
        for (key, modifier) in heldModifiers {
            if let bit = Self.deviceBit[key] { flags.remove(CGEventFlags(rawValue: bit)) }
            let twin = Self.otherSide[key].flatMap { Self.deviceBit[$0] } ?? 0
            if flags.rawValue & twin == 0 { flags.remove(modifier.mask) }
        }
        return flags
    }

    private func handleCapsLockEvent(
        type: CGEventType,
        event: CGEvent,
        mode: MacEnhancementConfig.CapsLockMode
    ) -> Unmanaged<CGEvent>? {
        switch mode {
        case .normal:
            return Unmanaged.passUnretained(event)

        case .escape:
            if type == .flagsChanged {
                let down = event.flags.contains(.maskAlphaShift)
                // Always pulse Escape on press transition
                if down {
                    postSyntheticKey(keyCode: 53, isKeyDown: true)
                    postSyntheticKey(keyCode: 53, isKeyDown: false)
                }
                return nil
            }
            event.setIntegerValueField(.keyboardEventKeycode, value: 53)
            return Unmanaged.passUnretained(event)

        case .control:
            if type == .flagsChanged {
                capsIsHeld = !capsIsHeld
                var newFlags = event.flags
                newFlags.remove(.maskAlphaShift)
                if capsIsHeld { newFlags.insert(.maskControl) } else { newFlags.remove(.maskControl) }
                event.setIntegerValueField(.keyboardEventKeycode, value: 59)
                event.flags = newFlags
                return Unmanaged.passUnretained(event)
            }
            return nil

        case .tapEscHoldCtrl:
            if type == .flagsChanged {
                if !capsIsHeld {
                    capsIsHeld = true
                    capsUsedAsModifier = false
                    capsDownTime = CFAbsoluteTimeGetCurrent()
                } else {
                    capsIsHeld = false
                    let elapsed = CFAbsoluteTimeGetCurrent() - capsDownTime
                    if !capsUsedAsModifier && elapsed < 0.25 {
                        postSyntheticKey(keyCode: 53, isKeyDown: true)
                        postSyntheticKey(keyCode: 53, isKeyDown: false)
                    }
                }
                return nil
            }
            return nil
        }
    }

    private func postSyntheticKey(keyCode: CGKeyCode, isKeyDown: Bool, flags: CGEventFlags? = nil) {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let ev = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: isKeyDown) else {
            return
        }
        if let flags { ev.flags = flags }
        ev.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        post(ev)
    }

    /// Maps F1-F12 CGKeyCodes to macOS NX_KEYTYPE media constants
    private func mediaKeyForFKey(_ keyCode: UInt16) -> Int32? {
        switch keyCode {
        case 122: return 3   // F1 -> NX_KEYTYPE_BRIGHTNESS_DOWN
        case 120: return 2   // F2 -> NX_KEYTYPE_BRIGHTNESS_UP
        case 98:  return 18  // F7 -> NX_KEYTYPE_PREVIOUS / REWIND
        case 100: return 16  // F8 -> NX_KEYTYPE_PLAY
        case 101: return 17  // F9 -> NX_KEYTYPE_NEXT / FAST
        case 109: return 7   // F10 -> NX_KEYTYPE_MUTE
        case 103: return 1   // F11 -> NX_KEYTYPE_SOUND_DOWN
        case 111: return 0   // F12 -> NX_KEYTYPE_SOUND_UP
        default:  return nil
        }
    }

    private func postSystemMediaKey(_ keyType: Int32, isKeyDown: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: isKeyDown ? 0x0A00 : 0x0B00)
        let data1 = Int((Int32(keyType) << 16) | (isKeyDown ? 0x0A00 : 0x0B00))
        if let nsEvent = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ), let cgEv = nsEvent.cgEvent {
            cgEv.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
            post(cgEv)
        }
    }
}
