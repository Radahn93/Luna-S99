import SwiftUI
import S99Core

struct LightingPanel: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var trial: ColourTrial
    @Binding var brush: Color
    @State var target = Target.keys
    @State private var filter = Filter.all

    enum Target: Hashable { case keys, bar }

    enum Filter: String, CaseIterable {
        case all = "全部", moving = "动态", typing = "按键响应", custom = "自定义"

        func includes(_ mode: S99LightingMode) -> Bool {
            switch self {
            case .all: return true
            case .moving: return mode.kind == .moving
            case .typing: return mode.kind == .typing
            case .custom: return mode.kind == .custom
            }
        }
    }

    /// Below this height the cards move closer together: two rows fit, and a third can be seen to follow.
    private static let lowPanel: CGFloat = 396

    private var lighting: S99LightingState { vm.deviceState.lighting }
    private var bar: S99LightBarState { vm.deviceState.lightBar }

    var body: some View {
        GeometryReader { room in
            // A low window has less air between things, never smaller lettering.
            let isTight = room.size.height < Self.lowPanel
            HStack(alignment: .top, spacing: 0) {
                effects(in: room.size, isTight: isTight).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                Hairline(isVertical: true).padding(.vertical, 18)
                settings(spacing: isTight ? 11 : 17).frame(width: room.size.width < 760 ? 304 : 314)
            }
        }
        .isCheckedAs("lighting panel")
        .mainPanel()
        .onChange(of: target) { _, _ in trial.colour = nil }
    }

    /// What can be set, and below it, always in sight, when it takes effect.
    private func settings(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                Group {
                    if target == .keys { controls(spacing: spacing) } else { barControls(spacing: spacing) }
                }
                .padding(.leading, 22)
                .padding(.trailing, 20)
                .padding(.top, 18)
                .padding(.bottom, 8)
                .slimScroller()
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.visible)
            .padding(.trailing, 2)
            VStack(alignment: .leading, spacing: 12) {
                Hairline()
                statusLine.isCheckedAs("status")
            }
            .padding(.leading, 22)
            .padding(.trailing, 22)
            .padding(.bottom, 16)
        }
    }

    // MARK: - Effects

    private func effects(in room: CGSize, isTight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                PillPicker(options: [(.keys, "按键背光"), (.bar, "灯条")], selection: $target, isTinted: true)
                Spacer(minLength: 0)
                if target == .keys {
                    UnderlineTabs(options: Filter.allCases.map { ($0, $0.rawValue) }, selection: filter) { filter = $0 }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.top, 14)
            .padding(.bottom, 5)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 0) {
                        if target == .bar { barModes(isTight: isTight) } else {
                            ForEach(S99LightingMode.gallery.filter(filter.includes)) { mode in
                                EffectCard(title: mode.displayName, isChosen: lighting.mode == mode && lighting.enabled, isTight: isTight, action: { choose(mode) }) { plays in
                                    EffectThumbnail(lighting: sample(of: mode), isPlaying: plays)
                                }
                                .help(mode.needsTyping ? "按键时才亮，图上重放实拍时的按键" : "按实拍的键盘灯效重放，快慢跟随速度滑杆")
                            }
                        }
                    }
                    // Both lists number their modes from zero; one shared grid would reuse the other's cells.
                    .id("\(target) \(filter)")
                    .padding(.leading, 16)
                    .padding(.trailing, 6)
                    .slimScroller()
                }
                .contentMargins(.bottom, 14, for: .scrollContent)
                .isCheckedAs("effects")
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.visible)
                .padding(.trailing, 4)
                .onAppear { reveal(proxy, fromTop: true) }
                .onChange(of: "\(target) \(filter)") { _, _ in reveal(proxy, fromTop: true) }
                .onChange(of: chosenCard) { _, _ in withAnimation(.easeOut(duration: 0.2)) { reveal(proxy) } }
                .onChange(of: room) { old, new in
                    let isOtherWidth = new.width != old.width, isOtherHeight = (new.height < Self.lowPanel) != (old.height < Self.lowPanel)
                    guard isOtherWidth || isOtherHeight || new.height < old.height else { return }
                    // Once the cards lie in their new places: another width may mean another number of columns.
                    DispatchQueue.main.async { reveal(proxy, fromTop: isOtherWidth) }
                }
            }
        }
    }

    private var chosenCard: UInt8? { target == .bar ? shownBarMode?.id : lighting.enabled ? lighting.mode.id : nil }

    /// Scrolls until the whole chosen card is in sight, and no further.
    /// - Parameter fromTop: as if the list stood at its beginning; it stays there if the card is among the first rows. Otherwise from
    ///   where it stands, so that nothing moves if the card is in sight already.
    private func reveal(_ proxy: ScrollViewProxy, fromTop: Bool = false) {
        guard let chosenCard else { return }
        // Near the lower end of the list, a little above its edge.
        proxy.scrollTo(chosenCard, anchor: fromTop ? UnitPoint(x: 0.5, y: 0.96) : nil)
    }

    private func choose(_ mode: S99LightingMode) {
        trial.colour = nil
        vm.deviceState.lighting.mode = mode
        vm.deviceState.lighting.enabled = true
        commit()
    }

    /// The keyboard's own settings with another effect. Of these the card shows the speed, the direction and the painted keys.
    private func sample(of mode: S99LightingMode) -> S99LightingState {
        var sample = lighting
        sample.mode = mode
        sample.enabled = true
        sample.brightness = 4
        if mode == .customPerKey, !lighting.customPerKeyColors.values.contains(where: { $0 != .black }) {
            // Nothing painted yet: a few dots say what it is for.
            sample.customPerKeyColors = Self.dots
        }
        return sample
    }

    private static let dots: [Int: S99RGBColor] = {
        // Every eleventh key of the picture, in turn.
        return Dictionary(uniqueKeysWithValues: S99ArtworkGeometry.keycaps.enumerated().filter { $0.offset % 11 == 4 }.map { ($1.index, S99EffectMotion.family[[1, 0, 2][($0 / 11) % 3]]) })
    }()

    // MARK: - When it takes effect

    private var statusLine: some View {
        let status = status
        return Label { Text(status.text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: status.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(status.tint)
        }
        .font(.body)
        .foregroundStyle(.secondary)
    }

    private var status: (icon: String, text: String, tint: Color) {
        if trial.colour != nil { return ("eye", "自选颜色只在图上预览，点「应用」才写入", Theme.pending) }
        if !vm.isDemo {
            if !vm.deviceState.connectionMode.supportsHardwareHID { return ("eye", "现在只在图上预览，切到 USB 或 2.4G 后可写入", Theme.pending) }
            if !vm.deviceState.loaded.contains(.functionInfo) { return ("arrow.triangle.2.circlepath", "先点右上角同步，再来调整", Theme.pending) }
        }
        if target == .keys, lighting.mode == .customPerKey { return ("checkmark", "点键帽上色，停笔后自动写入", Theme.accent) }
        return ("checkmark", "调整后立即生效", Theme.accent)
    }

    // MARK: - Light bar

    private func barModes(isTight: Bool) -> some View {
        ForEach(S99LightBarMode.allCases) { mode in
            EffectCard(title: mode.displayName, isChosen: shownBarMode == mode, isTight: isTight, action: { Task { await vm.selectLightBarMode(mode) } }) { plays in
                LightBarThumbnail(bar: sample(of: mode), isPlaying: plays && mode.supportsSpeed)
            }
        }
    }

    private var shownBarMode: S99LightBarMode? { bar.isOff ? .off : bar.mode }

    private func sample(of mode: S99LightBarMode) -> S99LightBarState {
        var sample = bar
        sample.mode = mode
        sample.brightness = 4
        return sample
    }

    private func barControls(spacing: CGFloat) -> some View {
        let mode = shownBarMode
        return VStack(alignment: .leading, spacing: spacing) {
            Text(mode?.displayName ?? "灯条").font(.title3.weight(.semibold))
            if mode?.supportsBrightness ?? true { level("亮度", value: $vm.deviceState.lightBar.brightness) }
            if mode?.supportsSpeed ?? true { level("速度", value: $vm.deviceState.lightBar.speed) }
            if mode?.supportsColor ?? true {
                toggle("炫彩", Binding(get: { bar.rainbow }, set: { vm.deviceState.lightBar.rainbow = $0; commit() }))
                VStack(alignment: .leading, spacing: 9) {
                    Text("颜色")
                    swatches(S99LightBarState.palette.map(\.color), selected: bar.rainbow ? nil : bar.color, shown: { $0 }) { color in
                        vm.deviceState.lightBar.rawColor = UInt8(S99LightBarState.palette.firstIndex { $0.color == color } ?? 0)
                        vm.deviceState.lightBar.rainbow = false
                        commit()
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                toggle("插线时亮灯提示", Binding(get: { vm.signalsCable }, set: { vm.setSignalsCable($0) }))
                Text("键盘只为 2.4G 和蓝牙定义了连接颜色。打开后，接上数据线时由 App 亮一下黄灯。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.body)
    }

    private func level(_ title: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue)/4").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }), in: 0...4, step: 1) {
                Text(title)
            } onEditingChanged: { editing in if !editing { commit() } }
            .labelsHidden()
        }
    }

    // MARK: - Controls

    private func controls(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(lighting.enabled ? lighting.mode.displayName : "背光已关闭").font(.title3.weight(.semibold))
                    Spacer()
                    Toggle("背光", isOn: binding(\.enabled)).labelsHidden()
                }
                if lighting.enabled, lighting.mode.needsTyping {
                    Text("按键时才亮，图上是模拟按键").font(.caption).foregroundStyle(.secondary)
                }
            }
            Group {
                slider("亮度", value: \.brightness, enabled: lighting.mode.supportsBrightness)
                if lighting.mode == .customPerKey {
                    painter
                } else {
                    if lighting.mode.supportsSpeed { slider("速度", value: \.speed, enabled: true) }
                    if lighting.mode.supportsDirection { toggle("反向流动", binding(\.directionForward, inverted: true)) }
                    if lighting.mode.supportsChroma { toggle("炫彩", rainbow) }
                    if lighting.mode.supportsColor { singleColour }
                }
            }
            .disabled(!lighting.enabled)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.body)
    }

    /// Turning it on gives up a colour that was only being tried.
    private var rainbow: Binding<Bool> {
        Binding(get: { lighting.rainbowChroma && trial.colour == nil }, set: { trial.colour = nil; vm.deviceState.lighting.rainbowChroma = $0; commit() })
    }

    private func slider(_ title: String, value: WritableKeyPath<S99LightingState, Int>, enabled: Bool) -> some View {
        level(title, value: Binding(get: { lighting[keyPath: value] }, set: { vm.deviceState.lighting[keyPath: value] = $0 }))
            .disabled(!enabled)
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden()
        }
    }

    private var singleColour: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("颜色")
                Spacer()
                if trial.colour != nil {
                    Button("取消") { trial.colour = nil }.buttonStyle(QuietButtonStyle())
                    Button("应用") { if let colour = trial.colour { apply(colour) } }.glassButton(prominent: true)
                }
                well("自选颜色", Binding(get: { Color(trial.colour ?? lighting.color) }, set: { trial.colour = $0.s99RGB }))
                    .help("自选颜色：先在图上预览，点「应用」才写入")
            }
            .frame(height: 24)
            swatches(S99RGBColor.officialPresets, selected: lighting.rainbowChroma || trial.colour != nil ? nil : lighting.color, action: apply)
        }
    }

    private var painter: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("点键帽上色")
                Spacer()
                well("画笔颜色", $brush)
            }
            swatches(S99RGBColor.perKeyPalette, selected: brush.s99RGB) { brush = Color($0) }
            HStack(spacing: 8) {
                Button("全部填充") { let c = brush.s99RGB; Task { await vm.applyCustomPreset { _ in c } } }
                Button("月光渐变") { Task { await vm.applyCustomPreset(Self.moonlight) } }
                Button("清空") { Task { await vm.applyCustomPreset { _ in .black } } }
            }
            .glassButton()
            .disabled(vm.isBusy)
        }
    }

    /// Follows the keycaps' own fade from bright blue to near-black indigo.
    private static func moonlight(_ key: S99KeyDefinition) -> S99RGBColor {
        let t = (S99ArtworkGeometry.keycap(key.index)?.base.midX ?? 0) / S99ArtworkGeometry.size.width
        func mix(_ a: Double, _ b: Double) -> UInt8 { UInt8(a + (b - a) * t) }
        return S99RGBColor(r: mix(70, 150), g: mix(170, 90), b: 255)
    }

    /// The system's colour well, covered with the colour as the keyboard will show it.
    private func well(_ title: String, _ colour: Binding<Color>) -> some View {
        ColorPicker(title, selection: colour, supportsOpacity: false)
            .labelsHidden()
            .opacity(0.02)
            .overlay {
                Capsule().fill(Color(colour.wrappedValue.s99RGB.onKeyboard))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.25)))
                    .padding(.vertical, 1)
                    .allowsHitTesting(false)
            }
    }

    private func swatches(
        _ colours: [S99RGBColor], selected: S99RGBColor?, shown: @escaping (S99RGBColor) -> S99RGBColor = \.onKeyboard, action: @escaping (S99RGBColor) -> Void
    ) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: colours.count < 8 ? colours.count : 8), spacing: 7) {
            ForEach(colours, id: \.self) { colour in
                Button { action(colour) } label: {
                    Circle().fill(Color(shown(colour)))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25)))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected == colour ? Theme.accent : .clear, lineWidth: 2))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(colour.hexString)
                .accessibilityAddTraits(selected == colour ? .isSelected : [])
            }
        }
    }

    // MARK: - Writing

    private func apply(_ colour: S99RGBColor) {
        trial.colour = nil
        vm.deviceState.lighting.rainbowChroma = false
        vm.deviceState.lighting.color = colour
        commit()
    }

    private func binding(_ path: WritableKeyPath<S99LightingState, Bool>, inverted: Bool = false) -> Binding<Bool> {
        Binding(
            get: { lighting[keyPath: path] != inverted },
            set: { vm.deviceState.lighting[keyPath: path] = $0 != inverted; commit() }
        )
    }

    private func commit() { Task { await vm.applyFunctionSettings() } }
}
