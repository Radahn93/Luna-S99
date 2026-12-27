import AppKit

/// The menu named after the app. SwiftUI builds it, and macOS 26 gives its standard entries signs of its own; Services gets
/// another here, because its gears look too much like the gear of the settings above.
@MainActor
enum AppMenu {
    static let servicesSymbol = "puzzlepiece.extension"

    static func dress() {
        change()
        // SwiftUI may build the menu anew at any time, so it is looked at whenever somebody opens one.
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { change() }
        }
    }

    private static func change() {
        // Before macOS 26 the entries of this menu have no signs at all.
        guard #available(macOS 26, *), let services = NSApp.servicesMenu,
              let item = NSApp.mainMenu?.items.first?.submenu?.items.first(where: { $0.submenu === services }) else { return }
        guard item.image?.name() != servicesSymbol else { return }
        let image = NSImage(systemSymbolName: servicesSymbol, accessibilityDescription: nil)
        image?.setName(servicesSymbol)
        item.image = image
    }

    #if DEBUG
    /// Development aid: `S99Studio --demo --show-app-menu <file.png>` opens the menu for a moment, saves what it looks like, and quits.
    static func startCheck() {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--show-app-menu"), i + 1 < arguments.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard let menu = NSApp.mainMenu?.items.first?.submenu else { print("no menu"); exit(1) }
            let timer = Timer(timeInterval: 0.6, repeats: false) { _ in
                MainActor.assumeIsolated {
                    guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
                    for item in menu.items where !item.isSeparatorItem { print("  \(item.title): \(item.image.map { $0.name() ?? "\($0.size)" } ?? "no sign")") }
                    let own = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter {
                        $0[kCGWindowOwnerPID as String] as? Int32 == getpid() && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow))
                    }
                    typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
                    var numbers = own.compactMap { ($0[kCGWindowNumber as String] as? Int).flatMap { UnsafeRawPointer(bitPattern: $0) } } as [UnsafeRawPointer?]
                    if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"), let list = CFArrayCreate(nil, &numbers, numbers.count, nil),
                       let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 1 << 0 | 1 << 3)?.takeRetainedValue() {
                        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[i + 1]))
                    }
                    menu.cancelTracking()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            menu.popUp(positioning: nil, at: NSPoint(x: 200, y: (NSScreen.main?.frame.height ?? 900) - 120), in: nil)
            exit(0)
        }
    }
    #endif
}
