import AppKit
import S99Core

/// Follows key presses while the app is frontmost, so the picture can light up the key under the
/// user's finger. Only events already sent to this app are seen; no permission is needed.
@MainActor
final class KeyPressMonitor: ObservableObject {
    @Published private(set) var held: Set<Int> = []
    private var token: Any?

    /// - Parameter isPaused: true while the keys pressed are meant for something else
    func start(macMode: @escaping () -> Bool, isPaused: @escaping () -> Bool = { false }, onPress: @escaping (Int) -> Void) {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, !isPaused() else { return event }
            // Typing in a text field and using menu shortcuts must keep working.
            if NSApp.keyWindow?.firstResponder is NSTextView || NSApp.keyWindow?.attachedSheet != nil { return event }
            guard let key = S99LayoutData.keyIndex(forCGKeyCode: event.keyCode, macMode: macMode()) else { return event }

            switch event.type {
            case .keyDown where !event.isARepeat:
                if event.modifierFlags.contains(.command) {
                    flash(key) // macOS sends no key-up while Command is down
                } else {
                    held.insert(key)
                    onPress(key)
                }
            case .keyUp:
                held.remove(key)
            case .flagsChanged:
                if event.keyCode == 57 { // Caps Lock reports its state, not the press
                    flash(key)
                    onPress(key)
                } else if Self.isModifierDown(event) {
                    held.insert(key)
                    onPress(key)
                } else {
                    held.remove(key)
                }
            default:
                break
            }
            let passesThrough = event.type == .flagsChanged || event.modifierFlags.contains(.command)
            return passesThrough ? event : nil
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
        held = []
    }

    private func flash(_ key: Int) {
        held.insert(key)
        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            held.remove(key)
        }
    }

    /// Left and right modifiers share one flag, so check the device-specific bit.
    static func isModifierDown(_ event: NSEvent) -> Bool {
        let bits: [UInt16: UInt] = [
            59: 0x0001, 56: 0x0002, 60: 0x0004, 55: 0x0008, 54: 0x0010, 58: 0x0020, 61: 0x0040, 62: 0x2000
        ]
        guard let bit = bits[event.keyCode] else { return false }
        return event.modifierFlags.rawValue & bit != 0
    }
}
