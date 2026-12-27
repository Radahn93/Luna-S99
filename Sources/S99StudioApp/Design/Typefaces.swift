import SwiftUI
import CoreText

/// Typefaces that come with the app. They are registered for this process only; nothing is installed on the Mac.
enum Typeface {
    /// - Returns: whether the typeface can be used
    static func register(_ name: String, file: String) -> Bool {
        if let url = Bundle.main.url(forResource: file, withExtension: "ttf") ?? Bundle.module.url(forResource: file, withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: name, size: 12) != nil
    }
}

/// The lettering of the keycaps, taken from the picture of the keyboard by `Scripts/keycap_font.swift`. Like the caps it
/// has capitals only.
enum KeycapLettering {
    private static let name = "S99Keycaps-Regular"
    private static let isThere = Typeface.register(name, file: "S99Keycaps")

    /// Longer names as short as the caps have them.
    private static let short = ["CapsLock": "Caps", "Backspace": "Bksp", "Insert": "Ins", "Delete": "Del", "NumLock": "Num", "Num Enter": "Num Ent"]

    /// What to print for a key, and in which size: single characters large, words small, as on the caps.
    /// - Returns: nil for keys that no cap of this kind names, such as arrows
    static func print(_ label: String) -> (text: String, font: Font)? {
        let text = short[label] ?? label
        guard isThere, text.utf8.allSatisfy({ (32..<127).contains($0) }) else { return nil }
        let size: CGFloat = text.count > 1 ? (text.count < 4 && text.last!.isNumber ? 14.5 : 11.5) : text.last!.isLetter || text.last!.isNumber ? 16 : 18
        return (text, .custom(name, fixedSize: size))
    }
}
