#if DEBUG
import SwiftUI
import AppKit
import S99Core

/// Development aid: `S99Studio --time-clicks` clicks through a dozen keys on the full keymap page and
/// reports how long the main thread is kept busy by each one.
@MainActor
enum ClickTiming {
    nonisolated(unsafe) private static var frames: [CFTimeInterval] = []
    nonisolated private static let lock = NSLock()

    nonisolated(unsafe) private static var costs: [CFTimeInterval] = []

    /// Seconds the graphics chip spent on one frame of the ripple.
    nonisolated static func noteCost(_ cost: CFTimeInterval) {
        lock.lock()
        costs.append(cost * 1000)
        lock.unlock()
    }

    nonisolated static func noteFrame(at time: CFTimeInterval) {
        lock.lock()
        frames.append(time)
        lock.unlock()
    }

    static func run() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let size = NSSize(width: 1240, height: 820)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let vm = AppViewModel(demo: true)
        window.contentViewController = NSHostingController(rootView: MainWindowView(vm: vm, page: .keymap))
        window.setContentSize(size)
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        guard let board = ClickCheck.boardFrame, let height = window.contentView?.bounds.height else { print("keyboard not found"); return }

        var woke = CACurrentMediaTime(), blocks: [Double] = []
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, activity in
            if activity == .afterWaiting { woke = CACurrentMediaTime() } else { blocks.append(CACurrentMediaTime() - woke) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)

        func measure(_ name: String, _ seconds: Double, _ action: () -> Void) -> (busy: Double, longest: Double) {
            blocks = []
            woke = CACurrentMediaTime()
            action()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            let late = blocks.filter { $0 > 1.0 / 60 }.count
            let result = (blocks.reduce(0, +) * 1000, (blocks.max() ?? 0) * 1000)
            print(String(format: "%@  busy %6.1f ms of %.0f, longest %5.1f ms, blocks over a frame: %d", name.padding(toLength: 12, withPad: " ", startingAt: 0), result.0, seconds * 1000, result.1, late))
            return result
        }

        _ = measure("idle", 1) {}
        print("window on screen: \(window.occlusionState.contains(.visible))")
        var totals: [(Double, Double)] = []
        for index in [52, 52, 52, 61, 61, 61, 5, 85, 48, 13, 41, 111, 20, 70, 33, 90] {
            guard let cap = S99ArtworkGeometry.keycap(index) else { continue }
            let scale = board.width / S99ArtworkGeometry.size.width
            let point = NSPoint(x: board.minX + cap.base.midX * scale, y: height - (board.minY + cap.base.midY * scale))
            totals.append(measure(S99LayoutData.byIndex[index]?.name ?? "\(index)", 0.7) {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: index, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0
                    ) { window.sendEvent(event) }
                }
            })
        }
        lock.lock()
        // Zero: never reached the screen.
        let shown = frames.filter { $0 > 0 }.sorted(), dropped = frames.count - shown.count
        lock.unlock()
        let gaps = zip(shown.dropFirst(), shown).map { ($0 - $1) * 1000 }.filter { $0 < 200 }
        if !gaps.isEmpty {
            print(String(format: "ripple on the graphics chip: average %.1f ms, longest %.1f ms", costs.reduce(0, +) / Double(max(1, costs.count)), costs.max() ?? 0))
            print(String(format: "ripple: %d frames shown, %d not, average %.1f per second, longest gap %.1f ms, gaps over two frames: %d", shown.count, dropped, 1000 * Double(gaps.count) / gaps.reduce(0, +), gaps.max() ?? 0, gaps.filter { $0 > 34 }.count))
        }
        print("window on screen: \(window.occlusionState.contains(.visible))")
        _ = measure("selected", 1) {}
        print(String(format: "average busy %.1f ms, average longest %.1f ms", totals.map(\.0).reduce(0, +) / Double(totals.count), totals.map(\.1).reduce(0, +) / Double(totals.count)))
    }
}
#endif
