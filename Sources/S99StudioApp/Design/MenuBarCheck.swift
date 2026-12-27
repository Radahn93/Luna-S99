#if DEBUG
import SwiftUI
import AppKit

/// Development aid: `S99Studio --demo --show-menu-bar <file.png> [light]` closes the main window, opens the menu bar panel for a
/// moment, saves what it looks like over a stand-in desktop, brings the window back, and quits.
@MainActor
enum MenuBarCheck {
    static func start(_ item: StatusItem, vm: AppViewModel) {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--show-menu-bar"), i + 1 < arguments.count else { return }
        let target = URL(fileURLWithPath: arguments[i + 1])
        NSApp.appearance = NSAppearance(named: arguments.contains("light") ? .aqua : .darkAqua)
        func main() -> NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible } }
        Task {
            var waited = 0.0
            while main() == nil, waited < 6 { try? await Task.sleep(for: .seconds(0.2)); waited += 0.2 }
            print("main window at launch:", main() != nil, "after", waited, NSApp.windows.map { "\(type(of: $0)) \($0.identifier?.rawValue ?? "-") \($0.isVisible)" })
            try? await Task.sleep(for: .seconds(0.5))
            main()?.close()
            try? await Task.sleep(for: .seconds(0.8))
            print("still running after it closed, window:", main() != nil)
            item.toggle()
            guard let panel = item.panel else { print("no panel; button in", item.whereabouts); exit(1) }
            guard let blur = item.blur else { print("no blur"); exit(1) }
            let backdrop = NSWindow(contentRect: blur.frame.insetBy(dx: -30, dy: -30), styleMask: [.borderless], backing: .buffered, defer: false)
            // Glass needs something to refract: a picture named in the environment, or hills at dusk.
            let picture = ProcessInfo.processInfo.environment["BACKDROP"].flatMap(NSImage.init(contentsOfFile:))
            backdrop.contentView = NSHostingView(rootView: ZStack {
                Dusk()
                if let picture { Image(nsImage: picture).resizable().scaledToFill().frame(width: blur.frame.width + 60, height: blur.frame.height + 60).clipped() }
            })
            backdrop.level = NSWindow.Level(rawValue: blur.level.rawValue - 1)
            backdrop.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(0.7))
            typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
            var numbers = [panel.windowNumber, blur.windowNumber, backdrop.windowNumber].map { UnsafeRawPointer(bitPattern: $0) }
            if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"), let list = CFArrayCreate(nil, &numbers, 3, nil),
               let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 1 << 0 | 1 << 3)?.takeRetainedValue() {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: target)
            }
            backdrop.orderOut(nil)
            item.toggle()
            try? await Task.sleep(for: .seconds(0.4))
            print("panel closed:", item.panel == nil)
            vm.openMainWindow()
            try? await Task.sleep(for: .seconds(0.8))
            print("window is back:", main() != nil)
            exit(0)
        }
    }
    /// A desktop picture of our own, with enough edges to show what the glass does to them.
    private struct Dusk: View {
        var body: some View {
            Canvas { context, size in
                let sky = Gradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.36), Color(red: 0.42, green: 0.33, blue: 0.62), Color(red: 0.96, green: 0.62, blue: 0.46)])
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.7)))
                for i in 0..<70 {
                    let x = Double((i * 7919) % 997) / 997 * size.width, y = Double((i * 6007) % 991) / 991 * size.height * 0.4, r = 0.6 + Double(i % 3) * 0.4
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.7)))
                }
                context.fill(Path(ellipseIn: CGRect(x: size.width * 0.03, y: size.height * 0.13, width: 74, height: 74)), with: .color(Color(red: 0.93, green: 0.95, blue: 1)))
                for (n, tint) in [(0.0, Color(red: 0.55, green: 0.36, blue: 0.60)), (1, Color(red: 0.33, green: 0.27, blue: 0.54)), (2, Color(red: 0.18, green: 0.19, blue: 0.42)), (3, Color(red: 0.08, green: 0.10, blue: 0.24))] {
                    var hill = Path()
                    hill.move(to: CGPoint(x: 0, y: size.height))
                    for x in stride(from: 0.0, through: size.width, by: 3) {
                        let wave = sin(x / (60 + 22 * n) + n * 1.9) * (34 - 5 * n) + sin(x / (19 + 6 * n) + n * 4.1) * 8
                        hill.addLine(to: CGPoint(x: x, y: size.height * (0.46 + 0.135 * n) - wave))
                    }
                    hill.addLine(to: CGPoint(x: size.width, y: size.height))
                    context.fill(hill, with: .color(tint))
                }
            }
        }
    }
}
#endif
