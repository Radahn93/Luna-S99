import SwiftUI
import S99Core

/// What drops down from the menu bar: pieces of clear glass over the blurred desktop, on the grid of Control
/// Center (round controls of 64 points, 12 apart, four to a row).
struct MenuBarPanel: View {
    @ObservedObject var vm: AppViewModel
    let close: () -> Void

    fileprivate static let unit: CGFloat = 64
    fileprivate static let gap: CGFloat = 12
    /// Around the pieces, for their shadows.
    static let margin: CGFloat = 20

    private var pair: CGFloat { 2 * Self.unit + Self.gap }
    private var canChange: Bool { vm.canWriteSettings && !vm.isBusy }

    var body: some View {
        VStack(spacing: Self.gap) {
            HStack(spacing: Self.gap) {
                VStack(spacing: Self.gap) {
                    Pill(title: "背光", detail: vm.deviceState.lighting.enabled ? "打开" : "关闭", icon: "light.max", isOn: vm.deviceState.lighting.enabled) {
                        vm.deviceState.lighting.enabled.toggle()
                        apply()
                    }
                    .disabled(!canChange)
                    Pill(title: "Mac 增强", detail: vm.macEngineRunning ? "运行中" : "关闭", icon: "command", isOn: vm.persisted.macEnhancement.engineEnabled) {
                        vm.persisted.macEnhancement.engineEnabled.toggle()
                        vm.applyMacEnhancement()
                    }
                }
                keyboard
            }
            HStack(spacing: Self.gap) {
                Pill(title: "系统布局", detail: vm.deviceState.performance.osModeIsMac ? "Mac" : "Windows", icon: vm.deviceState.performance.osModeIsMac ? "apple.logo" : "pc", isOn: vm.deviceState.performance.osModeIsMac) {
                    vm.deviceState.performance.osModeIsMac.toggle()
                    apply()
                }
                .disabled(!canChange)
                RoundControl(title: "灯效：\(lightingName)", icon: "sparkles") { open(.lighting) }
                RoundControl(title: "重新读取键盘", icon: "arrow.triangle.2.circlepath") { Task { await vm.rescanAndSync() } }.disabled(vm.isBusy)
            }
            LevelModule(
                title: "按键背光", level: vm.deviceState.lighting.brightness, low: "light.min", high: "light.max",
                change: { vm.deviceState.lighting.brightness = $0 }, commit: apply
            )
            .disabled(!canChange || !vm.deviceState.lighting.enabled)
            LevelModule(
                title: "灯条", level: vm.deviceState.lightBar.brightness, low: "sun.min.fill", high: "sun.max.fill",
                change: { vm.deviceState.lightBar.brightness = $0 }, commit: apply
            )
            .disabled(!canChange)
            HStack(spacing: 10) {
                smallButton("打开 Luna") { open(nil) }
                smallButton("退出") { NSApp.terminate(nil) }
            }
            .padding(.top, 4)
        }
        .frame(width: 4 * Self.unit + 3 * Self.gap)
        .padding(Self.margin)
        .foregroundStyle(.white)
        // Clear glass is made for white symbols in either appearance.
        .environment(\.colorScheme, .dark)
    }

    /// Where Control Center shows what is playing: the keyboard, how it is connected and how full it is.
    private var keyboard: some View {
        Button { open(.overview) } label: {
            VStack(spacing: 0) {
                GlassKeyboard(width: pair - 24).opacity(isConnected ? 1 : 0.5)
                // The words sit in the middle of what is left below the picture.
                Spacer(minLength: 0)
                Text("VGN S99").font(.system(size: 13, weight: .semibold))
                Text(isConnected ? vm.deviceState.connectionMode.displayName : "未连接").font(.system(size: 12)).opacity(0.75).padding(.top, 1)
                HStack(spacing: 5) {
                    if let percent = vm.deviceState.batteryPercent {
                        BatteryBar(share: Double(percent) / 100)
                        if vm.deviceState.isCharging { Image(systemName: "bolt.fill").font(.system(size: 9)) }
                        Text("\(percent)%").font(.system(size: 11, weight: .medium)).monospacedDigit()
                    }
                }
                .padding(.top, 7)
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.top, 14)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .frame(width: pair, height: pair)
            .controlGlass(cornerRadius: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(ControlPress())
        .accessibilityLabel("VGN S99")
    }

    private var isConnected: Bool { vm.deviceState.connectionMode != .disconnected }

    private var lightingName: String {
        vm.deviceState.loaded.contains(.functionInfo) ? vm.deviceState.lighting.mode.displayName : "未读取"
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .medium)).opacity(0.85).padding(.horizontal, 13).frame(height: 26)
                .controlGlass(cornerRadius: 13)
                .contentShape(Capsule())
        }
        .buttonStyle(ControlPress())
    }

    private func apply() { Task { await vm.applyFunctionSettings() } }

    private func open(_ page: AppPage?) {
        if let page { vm.requestedPage = page }
        close()
        vm.openMainWindow()
        NSApp.activate(ignoringOtherApps: true)
    }
}

private extension View {
    /// The glass of Control Center itself.
    @ViewBuilder
    func controlGlass(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26.0, *) {
            background(ControlGlass(cornerRadius: cornerRadius))
        } else {
            glassSurface(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

/// macOS has some twenty kinds of glass for its own parts. The public interface offers two, and next to the real
/// Control Center those look milky. Control Center asks for the kind of the same name and does not let it adapt to
/// what lies behind; so does this. Both are chosen by number, and any other system keeps the clear glass.
@available(macOS 26.0, *)
private struct ControlGlass: NSViewRepresentable {
    let cornerRadius: CGFloat
    private static let controlCenter = 9, adaptationOff = 1

    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .clear
        func set(_ name: String, to value: Int) {
            let setter = NSSelectorFromString(name)
            guard glass.responds(to: setter) else { return }
            typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
            unsafeBitCast(glass.method(for: setter), to: Setter.self)(glass, setter, value)
        }
        // The numbers belong to macOS 26. A later system may count differently.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26 {
            set("set_variant:", to: Self.controlCenter)
            set("set_adaptiveAppearance:", to: Self.adaptationOff)
        }
        return glass
    }

    func updateNSView(_ glass: NSGlassEffectView, context: Context) { glass.cornerRadius = cornerRadius }
}

/// Gives way a little under the finger.
private struct ControlPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.12 : 0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
    }
}

/// A round symbol, white when the thing is on, with its name and state beside it.
private struct Pill: View {
    let title: String
    let detail: String
    let icon: String
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .foregroundStyle(isOn ? Theme.controlSymbol : .white)
                    .background(.white.opacity(isOn ? 1 : 0.2), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 12)).opacity(0.8)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(width: 2 * MenuBarPanel.unit + MenuBarPanel.gap, height: MenuBarPanel.unit)
            .controlGlass(cornerRadius: MenuBarPanel.unit / 2)
            .contentShape(Capsule())
        }
        .buttonStyle(ControlPress())
        .opacity(isEnabled ? 1 : 0.5)
        .animation(.easeOut(duration: 0.18), value: isOn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

private struct RoundControl: View {
    let title: String
    let icon: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).frame(width: MenuBarPanel.unit, height: MenuBarPanel.unit)
                .controlGlass(cornerRadius: MenuBarPanel.unit / 2)
                .contentShape(Circle())
        }
        .buttonStyle(ControlPress())
        .opacity(isEnabled ? 1 : 0.5)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The keyboard reduced to its outline: a thin pane with every key where it really is. The photographed one is
/// for the main window; this small it would only be a dark patch.
private struct GlassKeyboard: View {
    let width: CGFloat

    var body: some View {
        let body = S99ArtworkGeometry.caseRect, scale = width / body.width, height = body.height * scale
        let pane = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Canvas { context, _ in
            context.translateBy(x: -body.minX * scale, y: -body.minY * scale)
            for cap in S99ArtworkGeometry.keycaps {
                let key = cap.base.scaled(scale).insetBy(dx: 0.42, dy: 0.42)
                context.fill(Path(roundedRect: key, cornerRadius: 1.1, style: .continuous), with: .color(.white.opacity(0.5)))
            }
            context.fill(Path(roundedRect: S99ArtworkGeometry.lightBar.scaled(scale), cornerRadius: 1), with: .color(.white))
        }
        .frame(width: width, height: height)
        .background(.white.opacity(0.14), in: pane)
        .overlay(pane.strokeBorder(.white.opacity(0.45), lineWidth: 0.6))
        .accessibilityHidden(true)
    }
}

/// How full the battery is, as a small bar.
private struct BatteryBar: View {
    let share: Double

    var body: some View {
        Capsule().fill(.white.opacity(0.25)).frame(width: 40, height: 5)
            .overlay(alignment: .leading) { Capsule().fill(share <= 0.2 ? Color.red : .white).frame(width: max(5, 40 * share), height: 5) }
            .accessibilityHidden(true)
    }
}

/// A title over a thin line between two symbols, like the display and sound controls.
private struct LevelModule: View {
    let title: String
    /// 0...4, all the keyboard knows.
    let level: Int
    let low: String
    let high: String
    let change: (Int) -> Void
    let commit: () -> Void
    @State private var dragged: Double?
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    private static let steps = 4.0

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 13, weight: .semibold))
            HStack(spacing: 9) {
                Image(systemName: low).font(.system(size: 12, weight: .medium)).opacity(0.75).frame(width: 16)
                line
                Image(systemName: high).font(.system(size: 14, weight: .medium)).opacity(0.75).frame(width: 18)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(height: MenuBarPanel.unit)
        .controlGlass(cornerRadius: 26)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement()
        .accessibilityLabel(title + "亮度")
        .accessibilityValue("\(level)")
        .accessibilityAdjustableAction { direction in
            let new = min(Int(Self.steps), max(0, level + (direction == .increment ? 1 : -1)))
            if new != level { change(new); commit() }
        }
    }

    private var line: some View {
        GeometryReader { geo in
            let share = dragged ?? Double(level) / Self.steps, showsKnob = isHovered || dragged != nil
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28)).frame(height: 4)
                Capsule().fill(.white).frame(width: max(4, geo.size.width * share), height: 4)
                Capsule().fill(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .frame(width: 20, height: 13)
                    .offset(x: (geo.size.width - 20) * share)
                    .opacity(showsKnob ? 1 : 0)
                    .scaleEffect(showsKnob ? 1 : 0.6, anchor: UnitPoint(x: share, y: 0.5))
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let share = min(1, max(0, drag.location.x / geo.size.width))
                    dragged = share
                    let new = Int((share * Self.steps).rounded())
                    if new != level { change(new) }
                }
                .onEnded { _ in
                    withAnimation(.spring(duration: 0.3, bounce: 0.2)) { dragged = nil }
                    commit()
                })
            .animation(.spring(duration: 0.3, bounce: 0.15), value: level)
            .animation(.easeOut(duration: 0.15), value: showsKnob)
        }
        .frame(height: 16)
        .onHover { isHovered = $0 }
    }
}
