import SwiftUI
import S99Core

/// The chosen keycap, raised off the board and lit like moonlight.
struct LiftedKeycap: View {
    let cap: S99KeycapGeometry
    let scale: CGFloat
    var isPressed = false
    var animates = true

    @State private var isRaised = false

    /// Every key grows by about the same distance, so the space bar does not balloon.
    private var lift: CGFloat { 1 + 15 / max(cap.base.width, cap.base.height) }

    var body: some View {
        let shape = KeyboardArtwork.capShape(scale: scale), tint = Theme.ice
        let isUp = (isRaised || !animates) && !isPressed
        ZStack {
            // The light stays where the raised key will be; only the key itself moves.
            if let halo = BakedLight.halo(for: cap.base.size) {
                BreathingImage(image: halo.image, animates: animates)
                    .frame(width: (cap.base.width * lift + 2 * halo.margin) * scale, height: (cap.base.height * lift + 2 * halo.margin) * scale)
                    .offset(y: -3.5 * scale)
            }
            KeycapImage(cap: cap, scale: scale)
                .overlay {
                    // Light catching the edge, strongest at the top like the artwork's own rim.
                    shape.fill(.white.opacity(0.05))
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.95), tint, tint.opacity(0.45)], startPoint: .top, endPoint: .bottom),
                        lineWidth: max(1, 2.2 * scale)
                    )
                }
                .scaleEffect(isUp ? lift : 1)
                .offset(y: isUp ? -3.5 * scale : 0)
                .animation(.spring(duration: 0.32, bounce: 0.45), value: isUp)
        }
        .onAppear { isRaised = true }
    }
}

/// Slowly brightens and dims. Core Animation runs it, so a chosen key costs the app nothing while it waits.
private struct BreathingImage: NSViewRepresentable {
    let image: CGImage
    let animates: Bool

    func makeNSView(context: Context) -> Sheet { Sheet() }

    func updateNSView(_ view: Sheet, context: Context) {
        view.picture.contents = image
        view.animates = animates
    }

    final class Sheet: NSView {
        let picture = CALayer()
        var animates = false { didSet { if animates != oldValue { breathe() } } }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(picture)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = bounds
            CATransaction.commit()
        }

        /// Animations are lost when the view leaves its window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            breathe()
        }

        private func breathe() {
            picture.removeAnimation(forKey: "breath")
            guard animates, window != nil else { return }
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 0.62
            breath.toValue = 1
            breath.duration = 1.7
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(breath, forKey: "breath")
        }
    }
}
