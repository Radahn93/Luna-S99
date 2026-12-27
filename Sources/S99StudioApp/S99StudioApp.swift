import SwiftUI
import AppKit
import S99Core

@main
enum Launcher {
    static func main() {
        #if DEBUG
        if let directory = StillRenderer.requestedDirectory {
            MainActor.assumeIsolated { StillRenderer.run(into: directory) }
            return
        }
        if CommandLine.arguments.contains("--time-clicks") {
            MainActor.assumeIsolated { ClickTiming.run() }
            return
        }
        if CommandLine.arguments.contains("--check-clicks") {
            exit(MainActor.assumeIsolated { ClickCheck.run() } ? 0 : 1)
        }
        #endif
        KeyboardArtwork.prepare()
        RippleShader.prepare()
        S99StudioApp.main()
    }
}

/// The app lives on in the menu bar after its window closes.
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItem?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A click on the Dock icon while the window is closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { MainActor.assumeIsolated { S99StudioApp.model.openMainWindow() } }
        return true
    }

    /// Quitting in the middle of writing would leave the keyboard with half of it.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let vm = S99StudioApp.model
            guard vm.isWriting else { return .terminateNow }
            Task {
                // Should the keyboard have fallen silent, every request gives up by itself; this is only the last resort.
                let patience = Task { try? await Task.sleep(nanoseconds: 12_000_000_000); if !Task.isCancelled { sender.reply(toApplicationShouldTerminate: true) } }
                await vm.finishWriting()
                guard !patience.isCancelled else { return }
                patience.cancel()
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            let item = StatusItem(vm: S99StudioApp.model)
            statusItem = item
            // With nothing but this one window, SwiftUI leaves it closed after some launches.
            DispatchQueue.main.async {
                if !NSApp.windows.contains(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible }) { S99StudioApp.model.openMainWindow() }
            }
            AppMenu.dress()
            #if DEBUG
            AppMenu.startCheck()
            MenuBarCheck.start(item, vm: S99StudioApp.model)
            FullScreenCheck.start(vm: S99StudioApp.model)
            FrontCheck.start(vm: S99StudioApp.model)
            #endif
        }
    }
}

struct S99StudioApp: App {
    /// `--demo` shows sample data without reading or writing the keyboard.
    @MainActor static let model = AppViewModel(demo: CommandLine.arguments.contains("--demo"))

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var vm = S99StudioApp.model
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        // The menu bar panel lives outside the scenes and has no other way to bring the window back.
        let _ = vm.openMainWindow = { openWindow(id: "main") }
        Window("Luna", id: "main") {
            MainWindowView(vm: vm).frame(minWidth: 980, minHeight: 700)
        }
        .defaultSize(width: 1240, height: 820)
        .windowResizability(.contentMinSize)
        .commands { SettingsCommand(vm: vm) }
    }
}

private struct SettingsCommand: Commands {
    let vm: AppViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("设置…", systemImage: "gearshape") {
                vm.requestedPage = .settings
                openWindow(id: "main")
            }
            .keyboardShortcut(",")
        }
    }
}
