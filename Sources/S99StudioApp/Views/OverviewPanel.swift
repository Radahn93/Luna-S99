import SwiftUI
import S99Core

struct OverviewPanel: View {
    @ObservedObject var vm: AppViewModel
    @Binding var page: AppPage

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Signature()
                ConnectionLine(vm: vm)
            }
            if vm.deviceState.connectionMode.supportsHardwareHID && !vm.hasInputMonitoring {
                permissionCard
            }
            HStack(spacing: 0) {
                battery
                Hairline(isVertical: true)
                system
                Hairline(isVertical: true)
                effect
                Hairline(isVertical: true)
                enhancement
            }
            .frame(height: 54)
            .padding(.vertical, 15)
            .glassPanel(cornerRadius: 22)
            .frame(maxWidth: 920)
        }
        .padding(.horizontal, 30)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }

    private var lightingText: String {
        guard vm.deviceState.loaded.contains(.functionInfo) else { return "未读取" }
        return vm.deviceState.lighting.enabled ? vm.deviceState.lighting.mode.displayName : "已关闭"
    }

    // MARK: - Control strip

    private var battery: some View {
        Button { Task { await vm.pollBatteryNow() } } label: {
            HStack(spacing: 14) {
                BatteryRing(percent: vm.deviceState.batteryPercent, isCharging: vm.deviceState.isCharging, lineWidth: 3.5, showsNumber: false)
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                caption("电量", vm.deviceState.batteryPercent.map { "\($0)%" } ?? "未知")
            }
            .stripCell()
        }
        .buttonStyle(.plain)
        .help("重新读取电量")
    }

    private var system: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("系统布局").font(.callout).foregroundStyle(.secondary).padding(.leading, 3)
            PillPicker(options: [(true, "Mac"), (false, "Win")], selection: Binding(
                get: { vm.deviceState.performance.osModeIsMac },
                set: { vm.deviceState.performance.osModeIsMac = $0; Task { await vm.applyFunctionSettings() } }
            ))
            .accessibilityLabel("系统布局")
            .disabled(!vm.canWriteSettings || vm.isBusy)
        }
        .stripCell()
    }

    /// The arrow says that there is more behind it.
    private var effect: some View {
        Button { page = .lighting } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("灯效").font(.callout).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Text(lightingText).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                }
            }
            .stripCell()
        }
        .buttonStyle(.plain)
        .help("打开灯光页")
    }

    /// The switch starts and stops it right here.
    private var enhancement: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Image(systemName: "command").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 28)
                    enhancementName
                }
                // The words matter more than the picture where there is room for only one.
                enhancementName
            }
            Spacer(minLength: 0)
            Toggle("Mac 增强", isOn: Binding(
                get: { vm.persisted.macEnhancement.engineEnabled },
                set: { if $0 != vm.persisted.macEnhancement.engineEnabled { vm.toggleMacEngineQuick() } }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .stripCell()
        .help("在系统层改键，具体规则在「Mac 增强」页")
    }

    private var enhancementName: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Mac 增强").font(.body).lineLimit(1).fixedSize()
            if vm.persisted.macEnhancement.engineEnabled, !vm.hasAccessibility {
                Text("等待授权").font(.caption).foregroundStyle(Theme.pending).fixedSize()
            }
        }
    }

    private func caption(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.system(size: 18, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var permissionCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.title2).foregroundStyle(Theme.pending)
            VStack(alignment: .leading, spacing: 2) {
                Text("允许「输入监控」后才能读写键盘").font(.callout.weight(.semibold))
                Text("S99 的设置通道和按键走同一个接口，macOS 因此要求这项授权。").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("前往授权", action: vm.requestInputMonitoring).glassButton(prominent: true)
        }
        .padding(16)
        .frame(maxWidth: 920)
        .glassPanel(cornerRadius: 22)
    }
}

/// Set in Great Vibes, the typeface of the line printed on the space bar.
private struct Signature: View {
    @Environment(\.colorScheme) private var scheme

    private static let typeface = Typeface.register("GreatVibes-Regular", file: "GreatVibes-Regular") ? "GreatVibes-Regular" : "SnellRoundhand"

    private static let size: CGFloat = 50

    /// The usual W opens with a wide loop that breaks the line apart. The face has a narrower one; set a
    /// touch smaller it stands level with the R.
    private static let words: AttributedString = {
        var text = AttributedString("Ranni the Witch")
        if let range = text.range(of: "W"), let base = NSFont(name: typeface, size: size * 0.92) {
            let narrow: [NSFontDescriptor.FeatureKey: Any] = [
                .init(rawValue: kCTFontOpenTypeFeatureTag as String): "salt",
                .init(rawValue: kCTFontOpenTypeFeatureValue as String): 1
            ]
            let font = NSFont(descriptor: base.fontDescriptor.addingAttributes([.featureSettings: [narrow]]), size: size * 0.92) ?? base
            text[range].font = Font(font as CTFont)
        }
        for (word, kern) in [("i ", 8.0), ("e ", 9.5)] {
            if let range = text.range(of: word) { text[text.index(beforeCharacter: range.upperBound)..<range.upperBound].kern = kern }
        }
        return text
    }()

    var body: some View {
        Text(Self.words)
            .font(.custom(Self.typeface, size: Self.size))
            // The script's swashes reach past the text's own bounds.
            .padding(.horizontal, 18)
            .padding(.vertical, 4)
            .foregroundStyle(LinearGradient(
                colors: scheme == .dark
                    ? [.white, Color(red: 0.70, green: 0.80, blue: 0.98)]
                    : [Color(red: 0.24, green: 0.30, blue: 0.56), Color(red: 0.13, green: 0.16, blue: 0.36)],
                startPoint: .top, endPoint: .bottom
            ))
            .shadow(color: Theme.iceDeep.opacity(scheme == .dark ? 0.45 : 0), radius: 14)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One quiet line: a point of light in the connection's own colour, its name, and what to do next if
/// anything.
private struct ConnectionLine: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        let light = S99ConnectionCue(mode: vm.deviceState.connectionMode, productName: vm.deviceState.productName).map { Color($0.color) }
        HStack(spacing: 9) {
            Circle()
                .fill(light ?? Color.secondary.opacity(0.5))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5))
                .frame(width: 7, height: 7)
                .shadow(color: light?.opacity(0.9) ?? .clear, radius: 5)
            Text(name).fontWeight(.medium)
            if let hint {
                Text(hint).foregroundStyle(.secondary).padding(.leading, 3)
            }
        }
        .font(.system(size: 13))
        .frame(minHeight: 18)
        .contentTransition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: hint)
        .accessibilityElement(children: .combine)
    }

    private var name: String {
        if vm.isDemo { return "演示" }
        switch vm.deviceState.connectionMode {
        case .disconnected: return "未连接"
        case .wired: return "有线已连接"
        case .dongle24G: return vm.deviceState.isSyncedWithHardware ? "2.4G 已连接" : "2.4G 接收器"
        case .bluetoothLE:
            let slot = vm.deviceState.productName.last.flatMap { $0.isNumber && vm.deviceState.productName.contains("-") ? " \($0)" : nil }
            return "蓝牙" + (slot ?? "") + " 已连接"
        }
    }

    private var hint: String? {
        if vm.isDemo { return nil }
        if vm.isBusy { return vm.statusMessage }
        switch vm.deviceState.connectionMode {
        case .disconnected: return "插线，或把底部开关拨到 2.4G"
        case .bluetoothLE: return "写入设置时切到有线或 2.4G"
        case .wired, .dongle24G:
            // The card below already asks for the permission.
            guard vm.hasInputMonitoring, !vm.deviceState.isSyncedWithHardware else { return nil }
            return vm.deviceState.connectionMode == .dongle24G ? "把底部开关拨到 2.4G 后同步" : "点右上角同步"
        }
    }
}

private extension View {
    func stripCell() -> some View {
        padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}
