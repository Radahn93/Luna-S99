import SwiftUI
import AppKit

// swift Scripts/dmg/background.swift <out.tiff>: what the disk image shows behind its icons.

struct Background: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.97, blue: 1), Color(red: 0.80, green: 0.85, blue: 0.97)], startPoint: .top, endPoint: .bottom)
            Circle().fill(.white.opacity(0.55)).frame(width: 420).blur(radius: 60).offset(x: 40, y: -150)
            VStack(spacing: 6) {
                Text("Luna").font(.system(size: 26, weight: .semibold, design: .serif))
                Text("把左边的图标拖到右边").font(.system(size: 13)).opacity(0.65)
            }
            .foregroundStyle(Color(red: 0.13, green: 0.17, blue: 0.38))
            .offset(y: -145)
            Image(systemName: "arrow.right").font(.system(size: 34, weight: .light)).foregroundStyle(Color(red: 0.33, green: 0.42, blue: 0.80)).offset(y: -22)
        }
        .frame(width: 640, height: 420)
    }
}

MainActor.assumeIsolated {
    var images: [NSBitmapImageRep] = []
    for scale in [1.0, 2.0] {
        let renderer = ImageRenderer(content: Background())
        renderer.scale = scale
        let rep = NSBitmapImageRep(cgImage: renderer.cgImage!)
        rep.size = NSSize(width: 640, height: 420)
        images.append(rep)
    }
    let image = NSImage(size: NSSize(width: 640, height: 420))
    images.forEach(image.addRepresentation)
    try! image.tiffRepresentation!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
