import Foundation

/// Official VGN S99 99-key physical layout (Tc) and default Fn layer (Mc),
/// extracted directly from VGN Web HUB (drive.vgnlab.com.cn).

public enum S99LayoutData {
    public static let canvasWidth: Double = 972.0
    public static let canvasHeight: Double = 328.0

    public static let keys: [S99KeyDefinition] = [
        S99KeyDefinition(index: 0, name: "Esc", code: "Escape", defaultValue: S99KeyTuple(32, 0, 41), isFnDisable: true, left: 16.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 1, name: "F1", code: "F1", defaultValue: S99KeyTuple(32, 0, 58), isFnDisable: true, left: 70.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 2, name: "F2", code: "F2", defaultValue: S99KeyTuple(32, 0, 59), isFnDisable: true, left: 120.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 3, name: "F3", code: "F3", defaultValue: S99KeyTuple(32, 0, 60), isFnDisable: true, left: 170.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 4, name: "F4", code: "F4", defaultValue: S99KeyTuple(32, 0, 61), isFnDisable: true, left: 220.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 5, name: "F5", code: "F5", defaultValue: S99KeyTuple(32, 0, 62), isFnDisable: true, left: 276.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 6, name: "F6", code: "F6", defaultValue: S99KeyTuple(32, 0, 63), isFnDisable: true, left: 326.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 7, name: "F7", code: "F7", defaultValue: S99KeyTuple(32, 0, 64), isFnDisable: true, left: 376.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 8, name: "F8", code: "F8", defaultValue: S99KeyTuple(32, 0, 65), isFnDisable: true, left: 426.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 9, name: "F9", code: "F9", defaultValue: S99KeyTuple(32, 0, 66), isFnDisable: true, left: 482.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 10, name: "F10", code: "F10", defaultValue: S99KeyTuple(32, 0, 67), isFnDisable: true, left: 532.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 11, name: "F11", code: "F11", defaultValue: S99KeyTuple(32, 0, 68), isFnDisable: true, left: 582.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 12, name: "F12", code: "F12", defaultValue: S99KeyTuple(32, 0, 69), isFnDisable: true, left: 632.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 13, name: "Insert", code: "Insert", defaultValue: S99KeyTuple(32, 0, 73), isFnDisable: true, left: 760.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 14, name: "Home", code: "Home", defaultValue: S99KeyTuple(32, 0, 74), isFnDisable: false, left: 810.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 15, name: "PgUp", code: "PageUp", defaultValue: S99KeyTuple(32, 0, 75), isFnDisable: true, left: 860.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 16, name: "`~", code: "Backquote", defaultValue: S99KeyTuple(32, 0, 53), isFnDisable: true, left: 16.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 17, name: "1!", code: "Digit1", defaultValue: S99KeyTuple(32, 0, 30), isFnDisable: true, left: 66.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 18, name: "2@", code: "Digit2", defaultValue: S99KeyTuple(32, 0, 31), isFnDisable: true, left: 116.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 19, name: "3#", code: "Digit3", defaultValue: S99KeyTuple(32, 0, 32), isFnDisable: true, left: 166.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 20, name: "4$", code: "Digit4", defaultValue: S99KeyTuple(32, 0, 33), isFnDisable: true, left: 216.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 21, name: "5%", code: "Digit5", defaultValue: S99KeyTuple(32, 0, 34), isFnDisable: false, left: 266.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 22, name: "6^", code: "Digit6", defaultValue: S99KeyTuple(32, 0, 35), isFnDisable: false, left: 316.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 23, name: "7&", code: "Digit7", defaultValue: S99KeyTuple(32, 0, 36), isFnDisable: false, left: 366.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 24, name: "8*", code: "Digit8", defaultValue: S99KeyTuple(32, 0, 37), isFnDisable: false, left: 416.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 25, name: "9(", code: "Digit9", defaultValue: S99KeyTuple(32, 0, 38), isFnDisable: false, left: 466.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 26, name: "0)", code: "Digit0", defaultValue: S99KeyTuple(32, 0, 39), isFnDisable: false, left: 516.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 27, name: "-_", code: "Minus", defaultValue: S99KeyTuple(32, 0, 45), isFnDisable: true, left: 566.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 28, name: "=+", code: "Equal", defaultValue: S99KeyTuple(32, 0, 46), isFnDisable: true, left: 616.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 29, name: "Backspace", code: "Backspace", defaultValue: S99KeyTuple(32, 0, 42), isFnDisable: false, left: 666.0, top: 66.0, width: 68.0, height: 46.0),
        S99KeyDefinition(index: 30, name: "PgDn", code: "PageDown", defaultValue: S99KeyTuple(32, 0, 78), isFnDisable: true, left: 910.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 31, name: "Del", code: "Delete", defaultValue: S99KeyTuple(32, 0, 76), isFnDisable: true, left: 688.0, top: 16.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 32, name: "Tab", code: "Tab", defaultValue: S99KeyTuple(32, 0, 43), isFnDisable: false, left: 16.0, top: 116.0, width: 58.0, height: 46.0),
        S99KeyDefinition(index: 33, name: "Q", code: "KeyQ", defaultValue: S99KeyTuple(32, 0, 20), isFnDisable: false, left: 78.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 34, name: "W", code: "KeyW", defaultValue: S99KeyTuple(32, 0, 26), isFnDisable: false, left: 128.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 35, name: "E", code: "KeyE", defaultValue: S99KeyTuple(32, 0, 8), isFnDisable: false, left: 178.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 36, name: "R", code: "KeyR", defaultValue: S99KeyTuple(32, 0, 21), isFnDisable: false, left: 228.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 37, name: "T", code: "KeyT", defaultValue: S99KeyTuple(32, 0, 23), isFnDisable: false, left: 278.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 38, name: "Y", code: "KeyY", defaultValue: S99KeyTuple(32, 0, 28), isFnDisable: false, left: 328.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 39, name: "U", code: "KeyU", defaultValue: S99KeyTuple(32, 0, 24), isFnDisable: false, left: 378.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 40, name: "I", code: "KeyI", defaultValue: S99KeyTuple(32, 0, 12), isFnDisable: false, left: 428.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 41, name: "O", code: "KeyO", defaultValue: S99KeyTuple(32, 0, 18), isFnDisable: false, left: 478.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 42, name: "P", code: "KeyP", defaultValue: S99KeyTuple(32, 0, 19), isFnDisable: false, left: 528.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 43, name: "[{", code: "BracketLeft", defaultValue: S99KeyTuple(32, 0, 47), isFnDisable: true, left: 578.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 44, name: "]}", code: "BracketRight", defaultValue: S99KeyTuple(32, 0, 48), isFnDisable: true, left: 628.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 45, name: "\\|", code: "Backslash", defaultValue: S99KeyTuple(32, 0, 49), isFnDisable: true, left: 678.0, top: 116.0, width: 56.0, height: 46.0),
        S99KeyDefinition(index: 48, name: "Caps Lock", code: "CapsLock", defaultValue: S99KeyTuple(32, 0, 57), isFnDisable: false, left: 16.0, top: 166.0, width: 71.0, height: 46.0),
        S99KeyDefinition(index: 49, name: "A", code: "KeyA", defaultValue: S99KeyTuple(32, 0, 4), isFnDisable: true, left: 91.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 50, name: "S", code: "KeyS", defaultValue: S99KeyTuple(32, 0, 22), isFnDisable: true, left: 141.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 51, name: "D", code: "KeyD", defaultValue: S99KeyTuple(32, 0, 7), isFnDisable: false, left: 191.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 52, name: "F", code: "KeyF", defaultValue: S99KeyTuple(32, 0, 9), isFnDisable: false, left: 241.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 53, name: "G", code: "KeyG", defaultValue: S99KeyTuple(32, 0, 10), isFnDisable: false, left: 291.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 54, name: "H", code: "KeyH", defaultValue: S99KeyTuple(32, 0, 11), isFnDisable: false, left: 341.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 55, name: "J", code: "KeyJ", defaultValue: S99KeyTuple(32, 0, 13), isFnDisable: false, left: 391.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 56, name: "K", code: "KeyK", defaultValue: S99KeyTuple(32, 0, 14), isFnDisable: false, left: 441.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 57, name: "L", code: "KeyL", defaultValue: S99KeyTuple(32, 0, 15), isFnDisable: false, left: 491.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 58, name: ";:", code: "Semicolon", defaultValue: S99KeyTuple(32, 0, 51), isFnDisable: false, left: 541.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 59, name: "'\"", code: "Quote", defaultValue: S99KeyTuple(32, 0, 52), isFnDisable: false, left: 591.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 61, name: "Enter", code: "Enter", defaultValue: S99KeyTuple(32, 0, 40), isFnDisable: false, left: 641.0, top: 166.0, width: 93.0, height: 46.0),
        S99KeyDefinition(index: 64, name: "Left Shift", code: "ShiftLeft", defaultValue: S99KeyTuple(32, 2, 0), isFnDisable: false, left: 16.0, top: 216.0, width: 80.0, height: 46.0),
        S99KeyDefinition(index: 66, name: "Z", code: "KeyZ", defaultValue: S99KeyTuple(32, 0, 29), isFnDisable: false, left: 100.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 67, name: "X", code: "KeyX", defaultValue: S99KeyTuple(32, 0, 27), isFnDisable: false, left: 150.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 68, name: "C", code: "KeyC", defaultValue: S99KeyTuple(32, 0, 6), isFnDisable: false, left: 200.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 69, name: "V", code: "KeyV", defaultValue: S99KeyTuple(32, 0, 25), isFnDisable: false, left: 250.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 70, name: "B", code: "KeyB", defaultValue: S99KeyTuple(32, 0, 5), isFnDisable: false, left: 300.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 71, name: "N", code: "KeyN", defaultValue: S99KeyTuple(32, 0, 17), isFnDisable: false, left: 350.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 72, name: "M", code: "KeyM", defaultValue: S99KeyTuple(32, 0, 16), isFnDisable: false, left: 400.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 73, name: ",<", code: "Comma", defaultValue: S99KeyTuple(32, 0, 54), isFnDisable: false, left: 450.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 74, name: ".>", code: "Period", defaultValue: S99KeyTuple(32, 0, 55), isFnDisable: false, left: 500.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 75, name: "/?", code: "Slash", defaultValue: S99KeyTuple(32, 0, 56), isFnDisable: false, left: 550.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 77, name: "Right Shift", code: "ShiftRight", defaultValue: S99KeyTuple(32, 32, 0), isFnDisable: false, left: 600.0, top: 216.0, width: 78.0, height: 46.0),
        S99KeyDefinition(index: 78, name: "↑", code: "ArrowUp", defaultValue: S99KeyTuple(32, 0, 82), isFnDisable: true, left: 694.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 79, name: "Num 1", code: "Numpad1", defaultValue: S99KeyTuple(32, 0, 89), isFnDisable: true, left: 760.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 80, name: "Left Ctrl", code: "ControlLeft", defaultValue: S99KeyTuple(32, 1, 0), isFnDisable: false, left: 16.0, top: 266.0, width: 56.0, height: 46.0),
        S99KeyDefinition(index: 81, name: "Left Win", code: "MetaLeft", defaultValue: S99KeyTuple(32, 8, 0), isFnDisable: true, left: 76.0, top: 266.0, width: 56.0, height: 46.0),
        S99KeyDefinition(index: 82, name: "Left Alt", code: "AltLeft", defaultValue: S99KeyTuple(32, 4, 0), isFnDisable: false, left: 136.0, top: 266.0, width: 56.0, height: 46.0),
        S99KeyDefinition(index: 85, name: "Space", code: "Space", defaultValue: S99KeyTuple(32, 0, 44), isFnDisable: true, left: 196.0, top: 266.0, width: 288.0, height: 46.0),
        S99KeyDefinition(index: 89, name: "Right Alt", code: "AltRight", defaultValue: S99KeyTuple(32, 64, 0), isFnDisable: false, left: 488.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 90, name: "Fn", code: "Fn", defaultValue: S99KeyTuple(160, 1, 0), isFnDisable: true, left: 538.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 92, name: "Right Ctrl", code: "ControlRight", defaultValue: S99KeyTuple(32, 16, 0), isFnDisable: true, left: 588.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 93, name: "←", code: "ArrowLeft", defaultValue: S99KeyTuple(32, 0, 80), isFnDisable: true, left: 644.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 94, name: "↓", code: "ArrowDown", defaultValue: S99KeyTuple(32, 0, 81), isFnDisable: true, left: 694.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 95, name: "→", code: "ArrowRight", defaultValue: S99KeyTuple(32, 0, 79), isFnDisable: true, left: 744.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 96, name: "Num Lock", code: "NumLock", defaultValue: S99KeyTuple(32, 0, 83), isFnDisable: false, left: 760.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 97, name: "Num /", code: "NumpadDivide", defaultValue: S99KeyTuple(32, 0, 84), isFnDisable: false, left: 810.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 98, name: "Num *", code: "NumpadMultiply", defaultValue: S99KeyTuple(32, 0, 85), isFnDisable: false, left: 860.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 99, name: "Num -", code: "NumpadSubtract", defaultValue: S99KeyTuple(32, 0, 86), isFnDisable: false, left: 910.0, top: 66.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 100, name: "Num 7", code: "Numpad7", defaultValue: S99KeyTuple(32, 0, 95), isFnDisable: false, left: 760.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 101, name: "Num 8", code: "Numpad8", defaultValue: S99KeyTuple(32, 0, 96), isFnDisable: false, left: 810.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 102, name: "Num 9", code: "Numpad9", defaultValue: S99KeyTuple(32, 0, 97), isFnDisable: false, left: 860.0, top: 116.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 103, name: "Num 4", code: "Numpad4", defaultValue: S99KeyTuple(32, 0, 92), isFnDisable: false, left: 760.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 104, name: "Num 5", code: "Numpad5", defaultValue: S99KeyTuple(32, 0, 93), isFnDisable: false, left: 810.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 105, name: "Num 6", code: "Numpad6", defaultValue: S99KeyTuple(32, 0, 94), isFnDisable: false, left: 860.0, top: 166.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 106, name: "Num +", code: "NumpadAdd", defaultValue: S99KeyTuple(32, 0, 87), isFnDisable: false, left: 910.0, top: 116.0, width: 46.0, height: 96.0),
        S99KeyDefinition(index: 107, name: "Num 2", code: "Numpad2", defaultValue: S99KeyTuple(32, 0, 90), isFnDisable: true, left: 810.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 108, name: "Num 3", code: "Numpad3", defaultValue: S99KeyTuple(32, 0, 91), isFnDisable: true, left: 860.0, top: 216.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 109, name: "Num 0", code: "Numpad0", defaultValue: S99KeyTuple(32, 0, 98), isFnDisable: false, left: 810.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 110, name: "Num .", code: "NumpadDecimal", defaultValue: S99KeyTuple(32, 0, 99), isFnDisable: false, left: 860.0, top: 266.0, width: 46.0, height: 46.0),
        S99KeyDefinition(index: 111, name: "Num enter", code: "NumpadEnter", defaultValue: S99KeyTuple(32, 0, 88), isFnDisable: false, left: 910.0, top: 216.0, width: 46.0, height: 96.0),
    ]

    public static let byIndex: [Int: S99KeyDefinition] =
        Dictionary(uniqueKeysWithValues: keys.map { ($0.index, $0) })

    public static func defaultValue(layer: S99KeyLayer, index: Int) -> S99KeyTuple {
        switch layer {
        case .normal: return defaultNormalMap[index] ?? .disabled
        // An empty Fn entry leaves the combination to the keyboard's built-in function.
        case .fn: return .disabled
        }
    }

    /// The physical key that produced a macOS key code, assuming that key still has its factory
    /// mapping. In the keyboard's Mac mode the Win and Alt positions send Option and Command.
    public static func keyIndex(forCGKeyCode code: UInt16, macMode: Bool) -> Int? {
        S99KeyCatalog.cgKeyCodeToHID[code].flatMap { keyIndex(forHID: $0, macMode: macMode) }
    }

    /// The physical key that sends a HID usage, assuming that key still has its factory mapping.
    public static func keyIndex(forHID usage: UInt8, macMode: Bool) -> Int? {
        guard macMode else { return indexByHID[usage] }
        switch usage {
        case 226: return indexByHID[227] // Option comes from the Win key
        case 227: return indexByHID[226] // Command comes from the Alt key
        case 231: return indexByHID[230] // right Command comes from the right Alt key
        default: return indexByHID[usage]
        }
    }

    /// What a key sends with its factory mapping; nil for Fn, which stays inside the keyboard.
    public static func hidUsage(ofKey index: Int, macMode: Bool) -> UInt8? {
        guard let usage = hidByIndex[index] else { return nil }
        guard macMode else { return usage }
        switch usage {
        case 226: return 227
        case 227: return 226
        case 230: return 231
        default: return usage
        }
    }

    private static let hidByIndex = Dictionary(uniqueKeysWithValues: indexByHID.map { ($1, $0) })

    private static let indexByHID: [UInt8: Int] = {
        var map: [UInt8: Int] = [:]
        for key in keys where key.defaultValue.b0 == 32 {
            if key.defaultValue.b1 == 0 {
                map[key.defaultValue.b2] = key.index
            } else {
                // Modifiers are stored as one bit; bit n is HID usage 224 + n.
                map[224 + UInt8(key.defaultValue.b1.trailingZeroBitCount)] = key.index
            }
        }
        return map
    }()

    public static let defaultNormalMap: [Int: S99KeyTuple] = {
        var map: [Int: S99KeyTuple] = [:]
        for k in keys { map[k.index] = k.defaultValue }
        return map
    }()

    public static let defaultNormalBytes: [UInt8] = {
        var bytes = [UInt8](repeating: 0, count: S99Protocol.matrixByteCount)
        for k in keys {
            let o = k.index * 3
            bytes[o] = k.defaultValue.b0
            bytes[o + 1] = k.defaultValue.b1
            bytes[o + 2] = k.defaultValue.b2
        }
        return bytes
    }()
}

public struct S99CatalogItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let category: String
    public let tuple: S99KeyTuple
    public let hidUsage: UInt8
    /// SF Symbol for lists; empty for single keys.
    public let symbol: String
    /// Other words that find this item.
    public let keywords: String

    public init(label: String, category: String, tuple: S99KeyTuple, hidUsage: UInt8 = 0, symbol: String = "", keywords: String = "") {
        self.id = "\(category)-\(label)-\(tuple.b0)-\(tuple.b1)-\(tuple.b2)"
        self.label = label
        self.category = category
        self.tuple = tuple
        self.hidUsage = hidUsage
        self.symbol = symbol
        self.keywords = keywords
    }

    func matches(_ query: String) -> Bool {
        // Other words count from their beginning; otherwise a single letter would find nearly everything.
        label.localizedCaseInsensitiveContains(query) || (" " + keywords).localizedCaseInsensitiveContains(" " + query)
            || tuple.isComboKey && S99KeyCatalog.hidUsageName(tuple.b2).lowercased() == query.lowercased()
    }
}

public enum S99KeyCatalog {
    public static let hidNames: [UInt8: String] = [
        4: "A", 5: "B", 6: "C", 7: "D", 8: "E", 9: "F", 10: "G", 11: "H",
        12: "I", 13: "J", 14: "K", 15: "L", 16: "M", 17: "N", 18: "O", 19: "P",
        20: "Q", 21: "R", 22: "S", 23: "T", 24: "U", 25: "V", 26: "W", 27: "X",
        28: "Y", 29: "Z",
        30: "1", 31: "2", 32: "3", 33: "4", 34: "5", 35: "6", 36: "7", 37: "8", 38: "9", 39: "0",
        40: "Enter", 41: "Esc", 42: "Backspace", 43: "Tab", 44: "Space",
        45: "-", 46: "=", 47: "[", 48: "]", 49: "\\", 51: ";", 52: "'", 53: "`",
        54: ",", 55: ".", 56: "/", 57: "CapsLock",
        58: "F1", 59: "F2", 60: "F3", 61: "F4", 62: "F5", 63: "F6",
        64: "F7", 65: "F8", 66: "F9", 67: "F10", 68: "F11", 69: "F12",
        70: "PrtSc", 71: "ScrLk", 72: "Pause", 73: "Insert", 74: "Home", 75: "PgUp",
        76: "Delete", 77: "End", 78: "PgDn", 79: "→", 80: "←", 81: "↓", 82: "↑",
        83: "NumLock", 84: "Num /", 85: "Num *", 86: "Num -", 87: "Num +", 88: "Num Enter",
        89: "Num 1", 90: "Num 2", 91: "Num 3", 92: "Num 4", 93: "Num 5",
        94: "Num 6", 95: "Num 7", 96: "Num 8", 97: "Num 9", 98: "Num 0", 99: "Num .",
        101: "Menu",
        224: "左 ⌃", 225: "左 ⇧", 226: "左 ⌥", 227: "左 ⌘",
        228: "右 ⌃", 229: "右 ⇧", 230: "右 ⌥", 231: "右 ⌘"
    ]

    /// Maps macOS virtual keyCode (Carbon/CGKeyCode) to USB HID Usage ID for macro recording
    public static let cgKeyCodeToHID: [UInt16: UInt8] = [
        0: 4, 11: 5, 8: 6, 2: 7, 14: 8, 3: 9, 5: 10, 4: 11, 34: 12, 38: 13,
        40: 14, 37: 15, 46: 16, 45: 17, 31: 18, 35: 19, 12: 20, 15: 21, 1: 22, 17: 23,
        32: 24, 9: 25, 13: 26, 7: 27, 16: 28, 6: 29,
        18: 30, 19: 31, 20: 32, 21: 33, 23: 34, 22: 35, 26: 36, 28: 37, 25: 38, 29: 39,
        36: 40, 53: 41, 51: 42, 48: 43, 49: 44,
        27: 45, 24: 46, 33: 47, 30: 48, 42: 49, 41: 51, 39: 52, 50: 53,
        43: 54, 47: 55, 44: 56, 57: 57,
        122: 58, 120: 59, 99: 60, 118: 61, 96: 62, 97: 63,
        98: 64, 100: 65, 101: 66, 109: 67, 103: 68, 111: 69,
        114: 73, 115: 74, 116: 75, 117: 76, 119: 77, 121: 78,
        124: 79, 123: 80, 125: 81, 126: 82,
        65: 99, 67: 85, 69: 87, 71: 83, 75: 84, 76: 88, 78: 86,
        82: 98, 83: 89, 84: 90, 85: 91, 86: 92, 87: 93, 88: 94, 89: 95, 91: 96, 92: 97,
        59: 224, 56: 225, 58: 226, 55: 227,
        62: 228, 60: 229, 61: 230, 54: 231
    ]

    public static let cgKeyCodeNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";",
        42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space",
        50: "`", 51: "Backspace", 53: "Escape",
        54: "R-Cmd", 55: "L-Cmd", 56: "L-Shift", 57: "CapsLock", 58: "L-Option",
        59: "L-Control", 60: "R-Shift", 61: "R-Option", 62: "R-Control",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12",
        115: "Home", 116: "PageUp", 117: "Forward Delete", 118: "F4",
        119: "End", 120: "F2", 121: "PageDown", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        65: "Num .", 67: "Num *", 69: "Num +", 71: "NumLock", 75: "Num /", 76: "Num Enter", 78: "Num -",
        82: "Num 0", 83: "Num 1", 84: "Num 2", 85: "Num 3", 86: "Num 4", 87: "Num 5",
        88: "Num 6", 89: "Num 7", 91: "Num 8", 92: "Num 9", 114: "Insert"
    ]

    public static func hidUsageName(_ usage: UInt8) -> String {
        hidNames[usage] ?? String(format: "HID 0x%02X", usage)
    }

    public static func cgKeyName(_ code: UInt16) -> String {
        cgKeyCodeNames[code] ?? "Key #\(code)"
    }

    public static let mediaNames: [UInt16: String] = [
        0x00CD: "播放/暂停",
        0x00B5: "下一曲",
        0x00B6: "上一曲",
        0x00B7: "停止播放",
        0x00E2: "静音",
        0x00E9: "音量 +",
        0x00EA: "音量 -",
        0x006F: "亮度 +",
        0x0070: "亮度 -",
        0x0183: "播放器",
        0x018A: "邮件",
        0x0192: "计算器",
        0x0194: "访达/文件",
        0x0221: "搜索",
        0x0223: "主页",
        0x0224: "后退",
        0x0225: "前进",
        0x0227: "刷新"
    ]

    public static func mediaUsageName(_ code: UInt16) -> String {
        mediaNames[code] ?? String(format: "媒体 0x%04X", code)
    }

    public static let basicItems: [S99CatalogItem] = {
        let ordered: [UInt8] = Array(4...29) + Array(30...39) + Array(58...69) + [
            41, 43, 57, 44, 40, 42, 76, 73, 74, 77, 75, 78,
            82, 81, 80, 79,
            45, 46, 47, 48, 49, 51, 52, 53, 54, 55, 56,
            224, 225, 226, 227, 228, 229, 230, 231,
            83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99
        ]
        return ordered.map { u in
            S99CatalogItem(label: hidUsageName(u), category: "基础按键", tuple: .key(hidUsage: u), hidUsage: u)
        }
    }()

    public static let mediaItems: [S99CatalogItem] = [
        S99CatalogItem(label: "播放/暂停", category: "多媒体", tuple: .consumerMedia(usage16: 0x00CD), symbol: "playpause", keywords: "play pause bofang"),
        S99CatalogItem(label: "上一曲", category: "多媒体", tuple: .consumerMedia(usage16: 0x00B6), symbol: "backward.end", keywords: "previous"),
        S99CatalogItem(label: "下一曲", category: "多媒体", tuple: .consumerMedia(usage16: 0x00B5), symbol: "forward.end", keywords: "next"),
        S99CatalogItem(label: "停止播放", category: "多媒体", tuple: .consumerMedia(usage16: 0x00B7), symbol: "stop", keywords: "stop"),
        S99CatalogItem(label: "静音", category: "多媒体", tuple: .consumerMedia(usage16: 0x00E2), symbol: "speaker.slash", keywords: "mute"),
        S99CatalogItem(label: "音量 +", category: "多媒体", tuple: .consumerMedia(usage16: 0x00E9), symbol: "speaker.plus", keywords: "volume up 加"),
        S99CatalogItem(label: "音量 -", category: "多媒体", tuple: .consumerMedia(usage16: 0x00EA), symbol: "speaker.minus", keywords: "volume down 减"),
        S99CatalogItem(label: "亮度 +", category: "多媒体", tuple: .consumerMedia(usage16: 0x006F), symbol: "sun.max", keywords: "brightness up 加"),
        S99CatalogItem(label: "亮度 -", category: "多媒体", tuple: .consumerMedia(usage16: 0x0070), symbol: "sun.min", keywords: "brightness down 减"),
        S99CatalogItem(label: "计算器", category: "多媒体", tuple: .consumerMedia(usage16: 0x0192), symbol: "plus.forwardslash.minus", keywords: "calculator"),
        S99CatalogItem(label: "搜索", category: "多媒体", tuple: .consumerMedia(usage16: 0x0221), symbol: "magnifyingglass", keywords: "search"),
        S99CatalogItem(label: "浏览器主页", category: "多媒体", tuple: .consumerMedia(usage16: 0x0223), symbol: "house", keywords: "browser home")
    ]

    public static let mouseAndSystemItems: [S99CatalogItem] = [
        S99CatalogItem(label: "鼠标左键", category: "鼠标系统", tuple: .mouseButton(mask: 1), symbol: "computermouse", keywords: "left click"),
        S99CatalogItem(label: "鼠标右键", category: "鼠标系统", tuple: .mouseButton(mask: 2), symbol: "contextualmenu.and.cursorarrow", keywords: "right click"),
        S99CatalogItem(label: "鼠标中键", category: "鼠标系统", tuple: .mouseButton(mask: 4), symbol: "scroll", keywords: "middle click"),
        S99CatalogItem(label: "鼠标后退", category: "鼠标系统", tuple: .mouseButton(mask: 8), symbol: "arrow.left", keywords: "back"),
        S99CatalogItem(label: "鼠标前进", category: "鼠标系统", tuple: .mouseButton(mask: 16), symbol: "arrow.right", keywords: "forward"),
        S99CatalogItem(label: "Fn 键", category: "鼠标系统", tuple: .fnKey, symbol: "fn", keywords: "function"),
        S99CatalogItem(label: "休眠", category: "鼠标系统", tuple: .systemPower(mask: 4), symbol: "moon.zzz", keywords: "sleep"),
        S99CatalogItem(label: "唤醒", category: "鼠标系统", tuple: .systemPower(mask: 2), symbol: "sunrise", keywords: "wake"),
        S99CatalogItem(label: "禁用按键", category: "鼠标系统", tuple: .disabled, symbol: "nosign", keywords: "disable off none")
    ]

    public static let macShortcutItems: [S99CatalogItem] = [
        S99CatalogItem(label: "复制", category: "快捷键", tuple: .normalKey(hidUsage: 6, modifiers: 0x08), symbol: "doc.on.doc", keywords: "copy"),
        S99CatalogItem(label: "粘贴", category: "快捷键", tuple: .normalKey(hidUsage: 25, modifiers: 0x08), symbol: "clipboard", keywords: "paste"),
        S99CatalogItem(label: "剪切", category: "快捷键", tuple: .normalKey(hidUsage: 27, modifiers: 0x08), symbol: "scissors", keywords: "cut"),
        S99CatalogItem(label: "撤销", category: "快捷键", tuple: .normalKey(hidUsage: 29, modifiers: 0x08), symbol: "arrow.uturn.backward", keywords: "undo"),
        S99CatalogItem(label: "全选", category: "快捷键", tuple: .normalKey(hidUsage: 4, modifiers: 0x08), symbol: "rectangle.dashed", keywords: "select all"),
        S99CatalogItem(label: "保存", category: "快捷键", tuple: .normalKey(hidUsage: 22, modifiers: 0x08), symbol: "square.and.arrow.down", keywords: "save"),
        S99CatalogItem(label: "Spotlight", category: "快捷键", tuple: .normalKey(hidUsage: 44, modifiers: 0x08), symbol: "magnifyingglass", keywords: "聚焦 搜索 search"),
        S99CatalogItem(label: "截屏", category: "快捷键", tuple: .normalKey(hidUsage: 33, modifiers: 0x0A), symbol: "camera.viewfinder", keywords: "screenshot 截图"),
        S99CatalogItem(label: "锁屏", category: "快捷键", tuple: .normalKey(hidUsage: 20, modifiers: 0x09), symbol: "lock", keywords: "lock screen"),
        S99CatalogItem(label: "切换应用", category: "快捷键", tuple: .normalKey(hidUsage: 43, modifiers: 0x08), symbol: "square.on.square", keywords: "switch app")
    ]

    /// What people call a key combination, for instance 复制 for ⌘C.
    public static func shortcutName(_ tuple: S99KeyTuple) -> String? { macShortcutItems.first { $0.tuple == tuple }?.label }

    // MARK: - Search

    public struct Section: Identifiable, Equatable, Sendable {
        public let title: String
        public let items: [S99CatalogItem]
        public var id: String { title }
    }

    /// Looks through every kind of function a key can have. An exact name comes first.
    /// - Parameter macros: names of the macros, in the order the keyboard knows them by
    public static func search(_ text: String, macros: [String] = []) -> [Section] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let macroItems = macros.enumerated().map { position, name in
            S99CatalogItem(
                label: name.isEmpty ? "未命名" : name, category: "宏", tuple: .macro(index: UInt8(clamping: position), mode: .repeatCount),
                symbol: "record.circle", keywords: "宏 macro #\(position + 1)"
            )
        }
        var combos: [S99CatalogItem] = []
        if let tuple = combo(from: query), shortcutName(tuple) == nil {
            combos = [S99CatalogItem(label: tuple.shortDescription, category: "组合键", tuple: tuple, symbol: "command")]
        }
        // ⌘C is found however it is spelled.
        let spelled = combo(from: query)
        let sections: [(String, [S99CatalogItem])] = [
            ("按键", basicItems.filter { $0.matches(query) || $0.tuple == spelled }),
            ("快捷键", macShortcutItems.filter { $0.matches(query) || $0.tuple == spelled }),
            ("组合键", combos),
            ("多媒体", mediaItems.filter { $0.matches(query) }),
            ("鼠标系统", mouseAndSystemItems.filter { $0.matches(query) }),
            ("宏", macroItems.filter { $0.matches(query) })
        ]
        return sections.compactMap { title, found in
            guard !found.isEmpty else { return nil }
            let exact = found.filter { $0.label.compare(query, options: .caseInsensitive) == .orderedSame }
            return Section(title: title, items: exact + found.filter { !exact.contains($0) })
        }
    }

    /// Reads "⇧⌘4", "cmd shift 4" or "ctrl+alt+delete". Nil without a modifier or without exactly one key.
    public static func combo(from text: String) -> S99KeyTuple? {
        var spaced = text.lowercased()
        for (symbol, word) in [("⌘", " cmd "), ("⌃", " ctrl "), ("⌥", " alt "), ("⇧", " shift ")] { spaced = spaced.replacingOccurrences(of: symbol, with: word) }
        let words: [String: UInt8] = [
            "ctrl": 0x01, "control": 0x01, "shift": 0x02, "alt": 0x04, "option": 0x04, "opt": 0x04, "cmd": 0x08, "command": 0x08, "win": 0x08
        ]
        var modifiers: UInt8 = 0, rest: [String] = []
        // A plus sign joins the keys unless it is the last thing typed.
        for part in spaced.split(whereSeparator: { $0 == " " || $0 == "+" }).map(String.init) {
            if let bit = words[part] { modifiers |= bit } else { rest.append(part) }
        }
        guard modifiers != 0, !rest.isEmpty else { return nil }
        let name = rest.joined(separator: " ")
        guard let key = basicItems.first(where: { $0.hidUsage < 224 && $0.label.lowercased() == name }) else { return nil }
        return .normalKey(hidUsage: key.hidUsage, modifiers: modifiers)
    }
}
