#if DEBUG
import SwiftUI
import AppKit
import S99Core

/// Development aid: `S99Studio --demo --check-front <folder>` comes to the front for a few seconds and tries what only
/// works there: dragging the bar between keyboard and panel, taking a shortcut from the keyboard, asking before macros are written, and
/// the showcase with its way out. The window is given its usual size first, so that the places of the buttons are known.
@MainActor
enum FrontCheck {
    static func start(vm: AppViewModel) {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--check-front"), i + 1 < arguments.count else { return }
        let folder = URL(fileURLWithPath: arguments[i + 1])
        NSApp.setActivationPolicy(.regular)
        func main() -> NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible } }
        Task {
            var waited = 0.0
            while main() == nil || !NSApp.isActive, waited < 6 {
                NSApp.activate(ignoringOtherApps: true)
                try? await Task.sleep(for: .seconds(0.2)); waited += 0.2
            }
            guard let window = main() else { print("no window"); exit(1) }
            window.setContentSize(NSSize(width: 1240, height: 820))
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(0.8))
            print("active:", NSApp.isActive, "key:", window.isKeyWindow)
            vm.requestedPage = .keymap
            try? await Task.sleep(for: .seconds(1))
            var wrong = ClickCheck.runOnTheHandle(in: window, vm: vm)

            // A shortcut pressed on the keyboard, through the same listener as in use. It also has to leave the chosen key alone.
            vm.discardKeymapEdits()
            ClickCheck.click(on: 52, in: window)
            try? await Task.sleep(for: .seconds(0.4))
            ClickCheck.drag(in: window, from: capture, by: .zero)
            try? await Task.sleep(for: .seconds(0.4))
            save(window, folder.appendingPathComponent("capture.png"))
            for event in [ClickCheck.key(.flagsChanged, 55, 0x100008), ClickCheck.key(.keyDown, 8, 0x100008), ClickCheck.key(.flagsChanged, 55)] { if let event { NSApp.sendEvent(event) } }
            try? await Task.sleep(for: .seconds(0.4))
            print("  captured:", vm.draft[.normal, 52]?.shortDescription ?? "nothing", "changes:", vm.draft.count)
            if vm.draft[.normal, 52] != .normalKey(hidUsage: 6, modifiers: 0x08) || vm.draft.count != 1 { wrong.append("capture: F became \(vm.draft[.normal, 52]?.shortDescription ?? "nothing")") }
            vm.stageKey(layer: .fn, index: 5, value: .consumerMedia(usage16: 0x00E2))
            try? await Task.sleep(for: .seconds(0.5))
            ClickCheck.drag(in: window, from: review, by: .zero)
            try? await Task.sleep(for: .seconds(0.8))
            if !NSApp.windows.contains(where: { $0.className.contains("Popover") && $0.isVisible }) { wrong.append("pending changes: the list does not open") }
            save(window, folder.appendingPathComponent("pending.png"), alone: false)
            ClickCheck.drag(in: window, from: CGPoint(x: 700, y: 30), by: .zero) // anywhere else closes it
            vm.discardKeymapEdits()

            // The macros are written only after saying what that does.
            vm.requestedPage = .macros
            try? await Task.sleep(for: .seconds(1))
            vm.setTrigger(ofMacroAt: 0, key: 13, mode: .repeatCount, repeatCount: 1)
            try? await Task.sleep(for: .seconds(0.4))
            ClickCheck.drag(in: window, from: write, by: .zero)
            try? await Task.sleep(for: .seconds(0.9))
            save(window, folder.appendingPathComponent("confirm.png"), alone: false)
            if vm.deviceState.normalLayer[13]?.isMacro == true { wrong.append("macros: written without asking") }
            if let dialog = window.attachedSheet {
                if let enter = ClickCheck.key(.keyDown, 36, window: dialog.windowNumber, characters: "\r") { NSApp.sendEvent(enter) }
                try? await Task.sleep(for: .seconds(1))
                print("  after agreeing:", vm.deviceState.normalLayer[13]?.shortDescription ?? "nothing", vm.toastMessage ?? "")
                if vm.deviceState.normalLayer[13]?.isMacro != true { wrong.append("macros: not written after agreeing") }
            } else { wrong.append("macros: nothing was asked, app active: \(NSApp.isActive), window key: \(window.isKeyWindow)") }

            // The small keyboards stand still until the pointer comes.
            let probe = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 400, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
            probe.isReleasedWhenClosed = false
            probe.level = .floating
            @MainActor func moves(_ plays: Bool) async -> Bool {
                probe.contentView = NSHostingView(rootView: PlayingThumbnail(lighting: vm.deviceState.lighting, plays: plays))
                probe.orderFrontRegardless()
                try? await Task.sleep(for: .seconds(0.7))
                guard let first = picture(of: probe) else { return !plays }
                try? await Task.sleep(for: .seconds(0.5))
                return first != picture(of: probe)
            }
            let resting = await moves(false), playing = await moves(true)
            probe.contentView = NSHostingView(rootView: PausingStage())
            probe.setContentSize(NSSize(width: 400, height: 150))
            try? await Task.sleep(for: .seconds(0.7)) // paused after 0.4 seconds, for half a second
            let held = picture(of: probe)
            try? await Task.sleep(for: .seconds(0.15))
            let stillHeld = held == picture(of: probe)
            try? await Task.sleep(for: .seconds(0.6))
            let goesOn = held != picture(of: probe)
            print("  moonlight holds while paused: \(stillHeld), goes on after: \(goesOn)")
            if !stillHeld || !goesOn { wrong.append("moonlight: holds \(stillHeld), goes on \(goesOn)") }
            save(probe, folder.appendingPathComponent("thumbnail.png"))
            probe.orderOut(nil)
            print("  thumbnail moves at rest: \(resting), under the pointer: \(playing)")
            if resting || !playing { wrong.append("thumbnail: moves at rest \(resting), under the pointer \(playing)") }

            vm.requestedPage = .overview
            try? await Task.sleep(for: .seconds(1))
            Showcase.shared.open(vm)
            try? await Task.sleep(for: .seconds(1.6))
            guard let stage = Showcase.shared.window else { print("showcase did not open"); exit(1) }
            if !stage.isKeyWindow { wrong.append("showcase: does not take the keyboard") }
            if stage.frame != stage.screen?.frame { wrong.append("showcase: covers \(stage.frame) of \(String(describing: stage.screen?.frame))") }
            print("  showcase covers \(stage.frame.size), menu bar hidden: \(NSApp.currentSystemPresentationOptions.contains(.hideMenuBar))")
            save(stage, folder.appendingPathComponent("showcase-1.png"))
            // Three and a half seconds without the pointer: nothing but the keyboard. The time it takes to draw says whether it runs smoothly.
            var blocks: [Double] = [], woke = CACurrentMediaTime()
            let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, activity in
                if activity == .afterWaiting { woke = CACurrentMediaTime() } else { blocks.append((CACurrentMediaTime() - woke) * 1000) }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            try? await Task.sleep(for: .seconds(3.5))
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
            print(String(format: "  showcase: main thread busy %.0f%%, longest %.1f ms", blocks.reduce(0, +) / 35, blocks.max() ?? 0))
            save(stage, folder.appendingPathComponent("showcase-2.png"))
            @MainActor func escape(_ stage: NSWindow) async {
                if let escape = ClickCheck.key(.keyDown, 53, window: stage.windowNumber, characters: "\u{1b}") { NSApp.sendEvent(escape) }
                try? await Task.sleep(for: .seconds(1))
            }
            await escape(stage)
            if Showcase.shared.window != nil || stage.isVisible { wrong.append("showcase: Esc does not end it") }
            if !window.isKeyWindow { wrong.append("showcase: the main window does not get the keyboard back") }
            if NSApp.presentationOptions.contains(.hideMenuBar) { wrong.append("showcase: the menu bar stays hidden") }

            // The same from the ordinary full screen, which has to be there again afterwards.
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(2.5))
            Showcase.shared.open(vm)
            try? await Task.sleep(for: .seconds(1.4))
            if let stage = Showcase.shared.window {
                if !stage.isKeyWindow || !stage.isOnActiveSpace || stage.frame != stage.screen?.frame { wrong.append("showcase in full screen: key \(stage.isKeyWindow), here \(stage.isOnActiveSpace), \(stage.frame)") }
                save(stage, folder.appendingPathComponent("showcase-full.png"))
                await escape(stage)
            } else { wrong.append("showcase in full screen: does not open") }
            if !window.styleMask.contains(.fullScreen) || !window.isKeyWindow || Showcase.shared.window != nil { wrong.append("showcase in full screen: does not go back to it") }
            print("  showcase from full screen, back in it: \(window.styleMask.contains(.fullScreen))")
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(1.8))
            print("in front: \(wrong.count) wrong")
            wrong.forEach { print("  \($0)") }
            exit(wrong.isEmpty ? 0 : 1)
        }
    }

    private struct PlayingThumbnail: View {
        let lighting: S99LightingState
        let plays: Bool
        @State private var isPlaying = false
        var body: some View { EffectThumbnail(lighting: lighting, isPlaying: isPlaying).onAppear { DispatchQueue.main.async { isPlaying = plays } } }
    }

    /// From the top left of the window.
    private static let capture = CGPoint(x: 1158, y: 421), review = CGPoint(x: 432, y: 770), write = CGPoint(x: 1157, y: 420)

    private struct PausingStage: View {
        @State private var isPaused = false
        var body: some View {
            KeyboardStage(mode: .showcase, selection: .constant(nil), isMoonlit: true, isPaused: isPaused)
                .task {
                    try? await Task.sleep(for: .seconds(0.4)); isPaused = true
                    try? await Task.sleep(for: .seconds(0.5)); isPaused = false
                }
        }
    }

    // MARK: - Pictures

    private static func image(_ windows: [NSWindow]) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        var numbers = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"), let list = CFArrayCreate(nil, &numbers, numbers.count, nil) else { return nil }
        return unsafeBitCast(symbol, to: Capture.self)(.null, list, 1 << 0 | 1 << 3)?.takeRetainedValue()
    }

    private static func picture(of window: NSWindow) -> Data? { image([window]).flatMap { NSBitmapImageRep(cgImage: $0).tiffRepresentation } }

    /// - Parameter alone: without the popovers and sheets in front of it
    private static func save(_ window: NSWindow, _ url: URL, alone: Bool = true) {
        let others = alone ? [] : NSApp.windows.filter { $0 !== window && $0.isVisible && $0.frame.intersects(window.frame) && $0.frame.width > 120 && $0.level != .statusBar }
        guard let image = image(others + [window]) else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
