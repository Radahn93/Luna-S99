import SwiftUI
import S99Core

/// The lamps on the case itself: Caps Lock at the left edge, Num Lock above the number pad and the
/// long light bar between them.
struct LampState: Equatable {
    var caps = false
    var num = false
    /// Nil while the bar's settings are unknown.
    var bar: S99LightBarState?
    var flash: ConnectionFlash?
}

/// Three slow pulses in the colour of the connection that was just made.
struct ConnectionFlash: Equatable {
    static let duration = 3.0
    let id = UUID()
    let color: S99RGBColor
    let start = Date()

    func strength(at date: Date) -> Double {
        let t = date.timeIntervalSince(start)
        guard t >= 0, t < Self.duration else { return 0 }
        return pow(sin(.pi * t), 2)
    }
}

struct KeyboardLamps: View {
    let lamps: LampState
    let scale: CGFloat
    var still: Double?
    let toggleCaps: () -> Void
    let toggleNum: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            LightBarGlow(bar: lamps.bar, flash: lamps.flash, scale: scale, still: still)
            lamp(S99ArtworkGeometry.capsLamp, isOn: lamps.caps, name: "大写锁定", target: CGSize(width: 40, height: 60), action: toggleCaps)
            lamp(S99ArtworkGeometry.numLamp, isOn: lamps.num, name: "Num Lock", target: CGSize(width: 60, height: 27), action: toggleNum)
        }
    }

    private func lamp(_ rect: CGRect, isOn: Bool, name: String, target: CGSize, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Capsule()
                .fill(.white)
                .frame(width: rect.width * scale, height: rect.height * scale)
                .shadow(color: .white, radius: 3 * scale)
                .background {
                    // White light washing over the case around the lens.
                    Ellipse()
                        .fill(RadialGradient(
                            colors: [.white.opacity(0.95), .white.opacity(0.42), Theme.ice.opacity(0.14), .clear],
                            center: .center, startRadius: 0, endRadius: 46 * scale
                        ))
                        .frame(width: 92 * scale, height: 92 * scale)
                        .blendMode(.plusLighter)
                }
                .opacity(isOn ? 1 : 0)
                .frame(width: target.width * scale, height: target.height * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: isOn ? 0.06 : 0.22), value: isOn)
        .help("\(name)：\(isOn ? "开" : "关")")
        .accessibilityLabel("\(name)指示灯")
        .accessibilityValue(isOn ? "开" : "关")
        .position(x: rect.midX * scale, y: rect.midY * scale)
    }
}

private struct LightBarGlow: View {
    let bar: S99LightBarState?
    let flash: ConnectionFlash?
    let scale: CGFloat
    let still: Double?
    @State private var start = Date()
    @State private var isFlashing = false
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.windowIsVisible) private var isVisible
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: windowState == .inactive ? 1 / 15 : 1 / 30, paused: !(isAnimated || isFlashing))) { timeline in
            let time = still ?? (isAnimated ? timeline.date.timeIntervalSince(start) : 1.4)
            let pulse = flash?.strength(at: timeline.date) ?? 0
            Canvas { context, _ in
                let rect = S99ArtworkGeometry.lightBar.scaled(scale)
                let steps = 72, height = rect.height / CGFloat(steps)
                func paint(_ layer: GraphicsContext, spread: CGFloat, strength: Double) {
                    for i in 0..<steps {
                        let y = (Double(i) + 0.5) / Double(steps)
                        let color = isFlashing ? (pulse > 0.02 ? flash?.color : nil) : bar?.previewColor(at: y, time: time)
                        guard let color else { continue }
                        let slice = CGRect(x: rect.minX - spread, y: rect.minY + CGFloat(i) * height - 0.5, width: rect.width + 2 * spread, height: height + 1)
                        layer.fill(Path(slice), with: .color(Color(color).opacity(strength * (isFlashing ? pulse : 1))))
                    }
                }
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: 13 * scale))
                    paint(glow, spread: 5 * scale, strength: 0.85)
                }
                context.drawLayer { lens in
                    lens.clip(to: Path(roundedRect: rect, cornerRadius: rect.width / 2))
                    paint(lens, spread: 0, strength: 1)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: flash?.id) {
            guard let flash, still == nil, Date().timeIntervalSince(flash.start) < ConnectionFlash.duration else { isFlashing = false; return }
            isFlashing = true
            try? await Task.sleep(for: .seconds(ConnectionFlash.duration))
            isFlashing = false
        }
    }

    private var isAnimated: Bool {
        guard let mode = bar?.mode else { return false }
        return still == nil && !reduceMotion && isVisible && mode.supportsSpeed
    }
}
