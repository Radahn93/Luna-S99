import SwiftUI
import S99Core

/// The keyboard picture with one live hot spot per physical key.
struct KeyboardStage: View {
    enum Mode: Equatable {
        case showcase
        case keymap(S99KeyLayer)
        case lighting
        case paint
        /// The keys of a macro stand out, and a click adds one.
        case macro
    }

    struct KeyLabel: Equatable {
        var text: String
        var isPending: Bool
    }

    let mode: Mode
    @Binding var selection: Int?
    /// Nil while the keyboard's lighting is unknown.
    var lighting: S99LightingState?
    /// The app's own moonlight instead of an effect of the keyboard.
    var isMoonlit = false
    var glow = 1.0
    var labels: [Int: KeyLabel] = [:]
    /// Keys currently held down on the real keyboard.
    var heldKeys: Set<Int> = []
    var lamps = LampState()
    var onTap: ((Int) -> Void)?
    var toggleCaps: () -> Void = {}
    var toggleNum: () -> Void = {}
    /// Freezes every animation at one moment so the stage can be rendered as a still.
    var still: Double?
    /// Holds the light where it is.
    var isPaused = false
    /// How dark the shadow under the case is; less on a bright background.
    @Environment(\.colorScheme) private var scheme

    @State private var ripple = RippleSource()
    @State private var spotlight = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let artwork = S99ArtworkGeometry.size
    /// Height over width.
    static let proportion = S99ArtworkGeometry.size.height / S99ArtworkGeometry.size.width

    var body: some View {
        GeometryReader { geo in
            let scale = max(0.05, min(geo.size.width / Self.artwork.width, geo.size.height / Self.artwork.height))
            board(scale: scale)
                .frame(width: Self.artwork.width * scale, height: Self.artwork.height * scale)
                #if DEBUG
                .background(GeometryReader { board in Color.clear.onChange(of: board.frame(in: .global), initial: true) { ClickCheck.boardFrame = $1 } })
                #endif
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(Self.artwork.width / Self.artwork.height, contentMode: .fit)
        .onChange(of: selection) { _, key in react(to: key) }
        .onAppear { if selection != nil, picksKeys { spotlight = restingSpotlight } }
        .task { if still == nil { await BakedLight.prepare() } }
        .onChange(of: mode) { _, _ in
            withAnimation(.easeInOut(duration: 0.3)) { spotlight = selection == nil || !picksKeys ? 0 : restingSpotlight }
        }
    }

    private var picksKeys: Bool {
        if case .keymap = mode { return true } else { return false }
    }

    private var isInteractive: Bool { picksKeys || mode == .paint || mode == .macro }
    private var restingSpotlight: Double { 0.10 }
    /// On the Fn layer most keys do nothing; around a macro they only step back.
    private static let fnShade = 0.55, macroShade = 0.36
    private var labelledShade: Double { mode == .macro ? Self.macroShade : Self.fnShade }

    // MARK: - Layers

    private func board(scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            picture
            if isMoonlit {
                BacklightGlow(light: .moon, scale: scale, still: still, isPaused: isPaused).opacity(glow)
            } else if let lighting {
                BacklightGlow(light: .effect(lighting), scale: scale, still: still, isPaused: isPaused).opacity(glow)
            }
            shade(scale: scale)
            if picksKeys, !reduceMotion { RippleSheet(source: ripple, frozen: frozenRipple).allowsHitTesting(false).accessibilityHidden(true) }
            labelledKeys(scale: scale)
            if isInteractive { KeySensor(scale: scale, selection: selection, details: picksKeys ? labels.mapValues(\.text) : [:], tap: tap) }
            KeyboardLamps(lamps: lamps, scale: scale, still: still, toggleCaps: toggleCaps, toggleNum: toggleNum)
            heldKeyLights(scale: scale)
            // Only this layer is animated. An animation around the change itself would also run through the panels
            // and have every letter in them drawn again, frame by frame.
            ZStack(alignment: .topLeading) { selectedKey(scale: scale) }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selection)
            keyLabels(scale: scale)
        }
        .coordinateSpace(name: "board")
    }

    @ViewBuilder
    private var picture: some View {
        if let image = KeyboardArtwork.image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .background {
                    if let shadow = BakedLight.caseShadow {
                        let margin = BakedLight.caseMargin
                        GeometryReader { geo in
                            let k = geo.size.width / Self.artwork.width
                            Image(decorative: shadow, scale: 1)
                                .resizable()
                                .frame(width: geo.size.width + 2 * margin * k, height: geo.size.height + 2 * margin * k)
                                .offset(x: -margin * k, y: -margin * k)
                                .opacity(scheme == .dark ? 1 : 0.5)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .accessibilityHidden(true)
        }
    }

    /// Darkens the board; the keys that matter are drawn again on top, so this layer never has to be redrawn.
    @ViewBuilder
    private func shade(scale: CGFloat) -> some View {
        let body = S99ArtworkGeometry.caseRect.scaled(scale)
        RoundedRectangle(cornerRadius: S99ArtworkGeometry.caseCornerRadius * scale, style: .continuous)
            .fill(Color(red: 0.01, green: 0.015, blue: 0.045))
            .frame(width: body.width, height: body.height)
            .offset(x: body.minX, y: body.minY)
            .opacity(max(picksKeys ? spotlight : 0, showsOnlyLabelled ? labelledShade : 0))
            .animation(.easeInOut(duration: 0.25), value: showsOnlyLabelled)
            .allowsHitTesting(false)
    }

    /// On the Fn layer and for a macro the board is dark and only the keys that do something stand out.
    private var showsOnlyLabelled: Bool { mode == .keymap(.fn) || mode == .macro && !labels.isEmpty }

    @ViewBuilder
    private func labelledKeys(scale: CGFloat) -> some View {
        if showsOnlyLabelled {
            ForEach(labels.keys.sorted(), id: \.self) { key in
                if let cap = S99ArtworkGeometry.keycap(key) {
                    KeycapImage(cap: cap, scale: scale).offset(x: cap.base.minX * scale, y: cap.base.minY * scale)
                }
            }
        }
    }

    private var frozenRipple: (uniforms: RippleShader.Uniforms, time: Double)? {
        guard let still, let wave = selection.flatMap(wave) else { return nil }
        return (wave, still)
    }

    private func wave(from key: Int) -> RippleShader.Uniforms? {
        S99ArtworkGeometry.keycap(key).map {
            .init(cap: $0, shade: mode == .keymap(.fn) ? Self.fnShade : 0)
        }
    }

    private func heldKeyLights(scale: CGFloat) -> some View {
        ForEach(Array(heldKeys).sorted(), id: \.self) { key in
            if let cap = S99ArtworkGeometry.keycap(key), key != selection {
                let shape = KeyboardArtwork.capShape(scale: scale)
                shape.fill(Theme.ice.opacity(0.35))
                    .overlay(shape.strokeBorder(Theme.ice, lineWidth: max(1, 2.5 * scale)))
                    .shadow(color: Theme.ice.opacity(0.9), radius: 12 * scale)
                    .frame(width: cap.base.width * scale, height: cap.base.height * scale)
                    .offset(x: cap.base.minX * scale, y: cap.base.minY * scale)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.18), value: heldKeys)
    }

    @ViewBuilder
    private func selectedKey(scale: CGFloat) -> some View {
        if picksKeys, let key = selection, let cap = S99ArtworkGeometry.keycap(key) {
            ZStack {
                LiftedKeycap(
                    cap: cap,
                    scale: scale,
                    isPressed: heldKeys.contains(key),
                    animates: !reduceMotion && still == nil
                )
            }
            .frame(width: cap.base.width * scale, height: cap.base.height * scale)
            .offset(x: cap.base.minX * scale, y: cap.base.minY * scale)
            .allowsHitTesting(false)
            .id(key)
            .transition(.opacity)
        }
    }

    private func keyLabels(scale: CGFloat) -> some View {
        ForEach(labels.sorted { $0.key < $1.key }, id: \.key) { key, label in
            if let cap = S99ArtworkGeometry.keycap(key) {
                Text(label.text)
                    .font(.system(size: max(8.5, 19 * scale), weight: .semibold))
                    .foregroundStyle(label.isPending ? Color(red: 0.16, green: 0.10, blue: 0.0) : Theme.onIce)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, max(3, 5 * scale))
                    .frame(height: max(12.5, 27 * scale))
                    // On a small picture a label may reach a little into the gaps beside its key.
                    .frame(maxWidth: max(29, (mode == .macro ? min(84, cap.face.width + 14) : cap.face.width + 14) * scale))
                    .background(label.isPending ? Theme.gold : Theme.ice, in: Capsule())
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .position(x: cap.face.midX * scale, y: (cap.face.maxY - 11) * scale - (key == selection && picksKeys ? 5 * scale : 0))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.3), value: labels)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Interaction

    /// - Parameter key: nil for a click between the keys
    private func tap(_ key: Int?) {
        if let key { onTap?(key) }
        guard picksKeys, key != nil || selection != nil else { return }
        // The same key again puts it back.
        selection = selection == key ? nil : key
    }

    private func react(to key: Int?) {
        guard picksKeys else { return }
        guard let key, let wave = wave(from: key) else {
            withAnimation(.easeOut(duration: 0.3)) { spotlight = 0 }
            return
        }
        guard !reduceMotion else { spotlight = restingSpotlight; return }
        ripple.start(wave)
        withAnimation(.easeOut(duration: 0.09)) { spotlight = 0.58 }
        withAnimation(.easeInOut(duration: 0.95).delay(0.16)) { spotlight = restingSpotlight }
    }
}

/// Backlight spilling out between the keycaps. The caps are opaque, so their tops stay clean.
private struct BacklightGlow: View {
    enum Light: Equatable { case effect(S99LightingState), moon }

    let light: Light
    let scale: CGFloat
    let still: Double?
    var isPaused = false
    @State private var start = Date()
    /// Where it was held.
    @State private var paused: Date?
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.windowIsVisible) private var isVisible
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let start = start, paused = paused // read whether or not anything moves, so that SwiftUI follows them
        TimelineView(.animation(minimumInterval: windowState == .inactive ? 1 / 15 : 1 / 30, paused: !isAnimated)) { timeline in
            let time = still ?? (isMoving ? (paused ?? timeline.date).timeIntervalSince(start) : 1.4)
            Canvas { context, _ in
                var context = context
                var opening = Path(S99ArtworkGeometry.caseRect.insetBy(dx: 14, dy: 14).scaled(scale))
                for cap in S99ArtworkGeometry.keycaps {
                    opening.addPath(KeyboardArtwork.faceShape(cap, scale: scale).path(in: cap.face.scaled(scale)))
                }
                context.clip(to: opening, style: FillStyle(eoFill: true))
                guard case .effect(let lighting) = light else { return drawMoonlight(in: context, at: time) }
                var lamps: [(S99KeycapGeometry, Color)] = []
                context.drawLayer { layer in
                    // Bright in the gaps, fading as it climbs the sloped sides of the caps.
                    layer.addFilter(.blur(radius: 5 * scale))
                    for cap in S99ArtworkGeometry.keycaps {
                        guard let rgb = S99LightingPreview.color(
                            for: lighting, key: cap.index,
                            u: cap.base.midX / S99ArtworkGeometry.size.width,
                            v: cap.base.midY / S99ArtworkGeometry.size.height,
                            time: time
                        ) else { continue }
                        let outline = Path(roundedRect: cap.base.insetBy(dx: -2, dy: -2).scaled(scale), cornerRadius: 7 * scale)
                        let light = Color(rgb.onPlate)
                        layer.fill(outline, with: .color(light.opacity(0.18)))
                        layer.stroke(outline, with: .color(light), lineWidth: 9.5 * scale)
                        lamps.append((cap, Color(rgb)))
                    }
                }
                // Each switch has its lamp on the far side, so it peeks out above the middle of the key.
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 3.5 * scale))
                    for (cap, light) in lamps {
                        var glint = Path()
                        glint.move(to: CGPoint(x: (cap.base.midX - 13) * scale, y: (cap.base.minY - 1) * scale))
                        glint.addLine(to: CGPoint(x: (cap.base.midX + 13) * scale, y: (cap.base.minY - 1) * scale))
                        layer.stroke(glint, with: .color(light.opacity(0.9)), style: StrokeStyle(lineWidth: 6 * scale, lineCap: .round))
                    }
                }
            }
        }
        .onChange(of: isPaused) { _, now in
            if now { self.paused = Date() } else if let held = self.paused { self.start += Date().timeIntervalSince(held); self.paused = nil }
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The app's own light, for display only. A crest of moonlight wanders over the board and shows in the gaps it passes,
    /// with a faint seam along the front, icy on the left and violet on the right like the keycaps. The faces are cut out
    /// of the drawing, so the legends stay clear.
    private func drawMoonlight(in context: GraphicsContext, at time: Double) {
        let art = S99ArtworkGeometry.size, crest = S99MoonPath.crest(at: time)
        let icy = Color(red: 0.30, green: 0.68, blue: 1), violet = Color(red: 0.50, green: 0.42, blue: 1), white = Color(red: 0.74, green: 0.94, blue: 1)
        let left = CGPoint(x: 0, y: 0), right = CGPoint(x: art.width * scale, y: 0)
        var gaps = Path(), front = Path()
        for cap in S99ArtworkGeometry.keycaps {
            gaps.addPath(Path(roundedRect: cap.base.insetBy(dx: -2, dy: -2).scaled(scale), cornerRadius: 7 * scale))
            guard cap.base.maxY > 655 else { continue }
            front.move(to: CGPoint(x: cap.base.minX * scale, y: (cap.base.maxY + 3) * scale))
            front.addLine(to: CGPoint(x: cap.base.maxX * scale, y: (cap.base.maxY + 3) * scale))
        }
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 5 * scale))
            layer.stroke(gaps, with: .linearGradient(Gradient(colors: [icy.opacity(0.10), violet.opacity(0.13)]), startPoint: left, endPoint: right), lineWidth: 8 * scale)
            let breath = 0.72 + 0.12 * sin(time * 0.5)
            layer.stroke(front, with: .linearGradient(Gradient(colors: [icy.opacity(breath), icy.opacity(breath * 0.35), violet.opacity(breath * 1.15)]), startPoint: left, endPoint: right), style: StrokeStyle(lineWidth: 9 * scale, lineCap: .round))
        }
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.2 * scale))
            layer.stroke(front, with: .linearGradient(Gradient(colors: [icy.opacity(0.75), icy.opacity(0.2), violet.opacity(0.8)]), startPoint: left, endPoint: right), style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round))
        }
        guard crest.strength > 0 else { return }
        func place(_ u: Double) -> CGPoint { CGPoint(x: u * art.width * scale, y: S99MoonPath.v(at: u, time) * art.height * scale) }
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 6 * scale))
            layer.stroke(gaps, with: .radialGradient(
                Gradient(stops: [
                    .init(color: icy.opacity(0.95 * crest.strength), location: 0), .init(color: icy.opacity(0.55 * crest.strength), location: 0.42), .init(color: violet.opacity(0), location: 1)
                ]), center: place(crest.u), startRadius: 0, endRadius: 235 * scale
            ), lineWidth: 9 * scale)
        }
        // The crest itself, a fine bright line.
        let reach = 0.10, steps = 32
        for (width, blur, strength) in [(16.0, 9.0, 0.6), (3.6, 1.2, 1.0)] {
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: blur * scale))
                for i in 0..<steps {
                    let ends = [i, i + 1].map { place(crest.u + (Double($0) / Double(steps) * 2 - 1) * reach) }, along = (Double(i) + 0.5) / Double(steps) * 2 - 1
                    layer.stroke(
                        Path { $0.move(to: ends[0]); $0.addLine(to: ends[1]) },
                        with: .color(white.opacity(strength * crest.strength * pow(cos(along * .pi / 2), 1.4))),
                        style: StrokeStyle(lineWidth: width * scale * (1 - 0.6 * abs(along)), lineCap: .round)
                    )
                }
            }
        }
    }

    /// Whether time matters at all.
    private var isMoving: Bool {
        guard still == nil, !reduceMotion else { return false }
        switch light {
        case .effect(let lighting): return lighting.enabled && ![.constant, .united, .customPerKey, .off].contains(lighting.mode)
        case .moon: return true
        }
    }

    private var isAnimated: Bool { isMoving && isVisible && !isPaused }
}

extension CGRect {
    func scaled(_ k: CGFloat) -> CGRect { CGRect(x: minX * k, y: minY * k, width: width * k, height: height * k) }
}

extension CGSize {
    func scaled(_ k: CGFloat) -> CGSize { CGSize(width: width * k, height: height * k) }
}
