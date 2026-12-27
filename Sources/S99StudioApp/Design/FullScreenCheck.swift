#if DEBUG
import SwiftUI
import AppKit

/// Development aid: `S99Studio --demo --show-full-screen <folder>` takes the window full screen for a moment, saves what
/// each page looks like there, and quits. In full screen macOS moves the title bar into a window of its own, which no
/// still picture of the main window can show.
/// With `ROUNDS=3` in the environment it goes in and out three times instead and saves every frame of the animation.
@MainActor
enum FullScreenCheck {
    static func start(vm: AppViewModel) {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--show-full-screen"), i + 1 < arguments.count else { return }
        let folder = URL(fileURLWithPath: arguments[i + 1])
        let pages = ProcessInfo.processInfo.environment["PAGES"]?.split(separator: ",").compactMap { AppPage(rawValue: String($0)) } ?? [.keymap, .overview, .settings]
        func main() -> NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible } }
        // Started without its bundle, the app may not own a full-screen space.
        NSApp.setActivationPolicy(.regular)
        Task {
            var waited = 0.0
            while main() == nil, waited < 6 { try? await Task.sleep(for: .seconds(0.2)); waited += 0.2 }
            guard let window = main() else { print("no window"); exit(1) }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(1.5))
            save([window], folder, "窗口")
            if let rounds = ProcessInfo.processInfo.environment["ROUNDS"].flatMap(Int.init) {
                vm.requestedPage = pages.first
                try? await Task.sleep(for: .seconds(1))
                window.collectionBehavior.insert(.fullScreenPrimary)
                await record(window, rounds: rounds, folder)
                exit(0)
            }
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.toggleFullScreen(nil)
            waited = 0
            Task {
                // On the way in, before the bar has settled.
                for step in 1...3 {
                    try? await Task.sleep(for: .seconds(0.3))
                    save((window.childWindows ?? []).filter { $0.isVisible } + [window], folder, "进入中\(step)")
                }
            }
            while !window.styleMask.contains(.fullScreen), waited < 6 { try? await Task.sleep(for: .seconds(0.2)); waited += 0.2 }
            try? await Task.sleep(for: .seconds(1.5))
            print("full screen:", window.styleMask.contains(.fullScreen), "after", waited, "policy", NSApp.activationPolicy().rawValue, "active", NSApp.isActive)
            for look in [NSAppearance.Name.darkAqua, .aqua] {
                NSApp.appearance = NSAppearance(named: look)
                // Nobody changes the look and the page in the same instant, and the toolbar does not take it well.
                try? await Task.sleep(for: .seconds(0.5))
                for page in pages {
                    vm.requestedPage = page
                    try? await Task.sleep(for: .seconds(0.9))
                    let name = "全屏-\(page.rawValue)-\(look == .aqua ? "浅色" : "深色")"
                    let bars = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.frame.width > 600 }
                    save(bars + [window], folder, name)
                    guard page == pages.first else { continue }
                    if look == .darkAqua { save(bars, folder, "全屏标题栏"); save([window], folder, "全屏页面") }
                    NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
                    try? await Task.sleep(for: .seconds(0.8))
                    save(bars + [window], folder, name + "-收起侧栏")
                    NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
                    try? await Task.sleep(for: .seconds(0.8))
                }
            }
            if arguments.contains("--tree") {
                for w in NSApp.windows where w.isVisible && w.frame.width > 600 {
                    print("\n##", type(of: w), w.frame, "level", w.level.rawValue, "opaque", w.isOpaque, w.backgroundColor ?? "-", "transparent titlebar", w.titlebarAppearsTransparent)
                    if let frame = w.contentView?.superview { tree(frame, 0) }
                }
            }
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(2))
            save([window], folder, "退出全屏后")
            print("back in a window:", !window.styleMask.contains(.fullScreen))
            exit(0)
        }
    }

    /// Goes in and out of full screen and looks at every single frame on the way: what the title bar is made of when Core
    /// Animation takes it, and what the window server shows.
    private static func record(_ window: NSWindow, rounds: Int, _ folder: URL) async {
        var began = CACurrentMediaTime(), commits = 0, seen: [String] = []
        // Core Animation commits at 2,000,000; this looks at the views right before.
        let watcher = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue, true, 1_999_999) { _, _ in
            MainActor.assumeIsolated {
                commits += 1
                for w in NSApp.windows where w.isVisible && w.frame.width > 600 {
                    guard let root = w.contentView?.superview else { continue }
                    for strip in strips(in: root) where !strip.isHiddenOrHasHiddenAncestor && strip.alphaValue > 0 {
                        seen.append(String(format: "%.3f %@ %@ alpha %.2f full %d", CACurrentMediaTime() - began, w.className, NSStringFromRect(strip.frame), strip.alphaValue, window.styleMask.contains(.fullScreen) ? 1 : 0))
                    }
                }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), watcher, .commonModes)
        for round in 0..<rounds * 2 {
            if round % 2 == 0 {
                NSApp.appearance = NSAppearance(named: round % 4 == 0 ? .darkAqua : .aqua)
                try? await Task.sleep(for: .seconds(0.4))
            }
            let name = String(format: "%02d-%@", round / 2 + 1, round % 2 == 0 ? "进" : "出")
            began = CACurrentMediaTime(); commits = 0; seen = []
            let film = Film(); film.start()
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(2.2))
            let frames = film.stop()
            print(name, "frames", frames.count, "commits", commits, "with a strip", seen.count)
            seen.prefix(6).forEach { print("   ", $0) }
            for (i, frame) in frames.enumerated() { try? NSBitmapImageRep(cgImage: frame.image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(String(format: "%@-%03d-%.2f.png", name, i, frame.time))) }
        }
    }

    private static func strips(in view: NSView, _ depth: Int = 0) -> [NSView] {
        if view.className.contains("TitlebarBackground") { return [view] }
        return depth < 12 ? view.subviews.flatMap { strips(in: $0, depth + 1) } : []
    }

    /// Pictures of all our windows, taken off the main thread so that the animation goes on.
    private final class Film: @unchecked Sendable {
        private var running = true, frames: [(time: Double, image: CGImage)] = []
        private let done = DispatchSemaphore(value: 0)

        func start() {
            let began = CACurrentMediaTime()
            Thread.detachNewThread { [self] in
                while running {
                    autoreleasepool {
                        let mine = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
                            .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == getpid() && (($0[kCGWindowBounds as String] as? [String: Double])?["Width"] ?? 0) > 600 }
                            .compactMap { ($0[kCGWindowNumber as String] as? Int).flatMap(UnsafeRawPointer.init(bitPattern:)) }
                        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
                        var numbers = mine.map(Optional.some)
                        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"), let list = CFArrayCreate(nil, &numbers, numbers.count, nil),
                           let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 1 << 0 | 1 << 4)?.takeRetainedValue(), image.width > 600 {
                            // Only the top is of interest, and drawing it settles the picture.
                            let h = min(200, image.height)
                            if let c = CGContext(data: nil, width: 960, height: 960 * h / image.width, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let top = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: h)) {
                                c.draw(top, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
                                if let small = c.makeImage() { frames.append((CACurrentMediaTime() - began, small)) }
                            }
                        }
                    }
                }
                done.signal()
            }
        }

        func stop() -> [(time: Double, image: CGImage)] { running = false; done.wait(); return frames }
    }

    private static func tree(_ view: NSView, _ depth: Int) {
        guard depth < 9 else { return }
        let effect = (view as? NSVisualEffectView).map { " material \($0.material.rawValue) state \($0.state.rawValue)" } ?? ""
        print(String(repeating: "  ", count: depth) + "\(type(of: view)) \(NSStringFromRect(view.frame)) hidden \(view.isHidden) alpha \(view.alphaValue)\(effect) bg \(view.layer?.backgroundColor.map { "\($0.components ?? [])" } ?? "-")")
        view.subviews.forEach { tree($0, depth + 1) }
    }

    private static func save(_ windows: [NSWindow], _ folder: URL, _ name: String) {
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        // Front to back, as the window server wants them.
        var numbers = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"), let list = CFArrayCreate(nil, &numbers, numbers.count, nil),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 1 << 0 | 1 << 3)?.takeRetainedValue() else { print("no picture of", name); return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
#endif
