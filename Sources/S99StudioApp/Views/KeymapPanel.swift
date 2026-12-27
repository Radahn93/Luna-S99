import SwiftUI
import S99Core

enum KeymapCategory: String, CaseIterable {
    case keys = "按键", shortcuts = "快捷键", combo = "组合键", media = "多媒体", mouse = "鼠标系统", macro = "宏", rapid = "连发"
}

/// Everything below the keyboard on the keymap page: the chosen key and what it changes to on the left, what it can
/// become on the right, and all changes not written yet along the bottom.
struct KeymapPanel: View {
    @ObservedObject var vm: AppViewModel
    let layer: S99KeyLayer
    let selection: KeySelection
    var category = KeymapCategory.keys
    var query = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Laid over fixed ground, so that a click, which changes both, does not have either measured for the other:
                // that took as long as everything else in it.
                Color.clear.frame(width: 252).overlay { KeyInspector(vm: vm, selection: selection, layer: layer) }
                Hairline(isVertical: true).padding(.vertical, 16)
                Color.clear.overlay(alignment: .top) { AssignmentPalette(vm: vm, selection: selection, layer: layer, category: category, query: query) }
            }
            if !vm.draft.isEmpty {
                VStack(spacing: 0) {
                    Hairline().padding(.horizontal, 22)
                    PendingBar(vm: vm, layer: layer)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .mainPanel()
        .animation(.spring(duration: 0.35, bounce: 0.15), value: vm.draft.isEmpty)
        .onDisappear { selection.stopCapture() }
    }
}

/// What a key does, in words: the symbols first, then what people call it.
private func description(of value: S99KeyTuple, layer: S99KeyLayer) -> String {
    if layer == .fn, value.isDisabled { return "键盘自带的功能" }
    return value.shortDescription + (S99KeyCatalog.shortcutName(value).map { " \($0)" } ?? "")
}

// MARK: - Selected key

private struct KeyInspector: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var selection: KeySelection
    let layer: S99KeyLayer

    var body: some View {
        if let index = selection.key, let key = S99LayoutData.byIndex[index], let cap = S99ArtworkGeometry.keycap(index) {
            let now = vm.hardwareValue(layer: layer, index: index), next = vm.draft[layer, index]
            let factory = S99LayoutData.defaultValue(layer: layer, index: index), value = next ?? now
            // Narrow keys with a picture or a symbol do not say what they are.
            let nowText = description(of: now, layer: layer)
            VStack(spacing: 0) {
                Spacer(minLength: 4)
                closeUp(of: cap)
                if key.name != nowText { Text(key.name).font(.callout.weight(.medium)).foregroundStyle(.secondary).padding(.top, 9) }
                Spacer(minLength: 8)
                VStack(spacing: 0) {
                    row(layer == .fn ? "按住 Fn 时" : "当前功能") { Text(nowText) }
                    Hairline()
                    row("修改为") {
                        if let next {
                            Circle().fill(Theme.gold).frame(width: 8, height: 8)
                            Text(description(of: next, layer: layer)).fontWeight(.medium)
                        } else {
                            Text("未修改").foregroundStyle(.tertiary)
                        }
                    }
                    Hairline()
                }
                HStack(spacing: 6) {
                    Button(layer == .fn ? "恢复自带功能" : "恢复出厂") { vm.stageKey(layer: layer, index: index, value: factory) }
                        .disabled(value == factory)
                        .frame(maxWidth: .infinity)
                    if layer == .normal {
                        Button("禁用") { vm.stageKey(layer: layer, index: index, value: .disabled) }
                            .disabled(value.isDisabled)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(QuietButtonStyle())
                .padding(.top, 10)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 26)
            .padding(.vertical, 12)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "hand.tap").font(.system(size: 26, weight: .light)).foregroundStyle(Theme.accent)
                Text("选一个键").font(.headline)
                Text("点图上的键帽，或直接按下键盘上的键，再来一次取消")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 7) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 8)
            value()
        }
        .font(.body)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(minHeight: 38)
        .accessibilityElement(children: .combine)
    }

    private func closeUp(of cap: S99KeycapGeometry) -> some View {
        let scale = min(1.0, 170 / cap.base.width, 92 / cap.base.height)
        return ZStack {
            KeycapImage(cap: cap, scale: scale)
                .background { KeyboardArtwork.capShape(scale: scale).fill(.black).shadow(color: .black.opacity(0.35), radius: 8, y: 6) }
                .id(cap.index)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.18), value: cap.index)
    }
}

// MARK: - Pending changes

private struct PendingBar: View {
    @ObservedObject var vm: AppViewModel
    let layer: S99KeyLayer
    @State private var showsAll = false

    private var changes: [PendingChange] { PendingChange.all(in: vm) }

    var body: some View {
        let changes = changes, needMacros = vm.macroEditCount
        HStack(spacing: 12) {
            Circle().fill(Theme.gold).frame(width: 8, height: 8)
            Text("\(vm.draft.count) 处改动待写入").font(.body.weight(.medium)).fixedSize()
            Hairline(isVertical: true).frame(height: 20)
            if changes.count == 1, let only = changes.first {
                HStack(spacing: 8) {
                    // Said whenever it could be mistaken for a key of the layer on screen.
                    if only.layer == .fn || layer == .fn { LayerTag(layer: only.layer) }
                    Text(only.text).font(.body).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            } else {
                Button { showsAll.toggle() } label: {
                    HStack(spacing: 6) {
                        Text("逐条核对")
                        Image(systemName: "chevron.up").font(.system(size: 9, weight: .semibold))
                    }
                }
                .buttonStyle(QuietButtonStyle(isActive: showsAll))
                .popover(isPresented: $showsAll, arrowEdge: .top) { PendingList(vm: vm) }
            }
            if !vm.isReachable {
                Text("切到 USB 或 2.4G 后可写入").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            } else if needMacros > 0, needMacros < vm.draft.count {
                Button("\(needMacros) 个宏触发键在「宏」页写入") { vm.requestedPage = .macros }.buttonStyle(QuietButtonStyle()).lineLimit(1)
            }
            Spacer(minLength: 12)
            Button("撤销") { vm.undoKeymapEdit() }.disabled(!vm.draft.canUndo || vm.isBusy).buttonStyle(QuietButtonStyle())
            Button("放弃") { vm.discardKeymapEdits() }.disabled(vm.isBusy).buttonStyle(QuietButtonStyle())
            if needMacros == vm.draft.count {
                // The macros these keys play have to go along.
                Button("到「宏」页一起写入") { vm.requestedPage = .macros }
                    .glassButton(prominent: true)
                    .disabled(vm.isBusy)
            } else {
                Button { Task { await vm.writeKeymap() } } label: {
                    Text(vm.isBusy ? "正在写入…" : "写入键盘").frame(minWidth: 68)
                }
                .glassButton(prominent: true)
                .disabled(!vm.canWriteKeymap)
                .keyboardShortcut("s")
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .frame(height: 56)
    }
}

/// One key about to change, with what it holds now.
private struct PendingChange: Identifiable {
    let layer: S99KeyLayer
    let key: Int
    let before: S99KeyTuple
    let after: S99KeyTuple

    var id: Int { layer.rawValue * 1000 + key }
    var name: String { S99LayoutData.byIndex[key]?.name ?? "\(key)" }

    /// F → ⌘C. The key's own name is left out while it says the same as its present function.
    var text: String {
        let now = layer == .fn && before.isDisabled ? "自带功能" : before.shortDescription, next = layer == .fn && after.isDisabled ? "自带功能" : after.shortDescription
        return (now == name ? "" : "\(name)：") + "\(now) → \(next)"
    }

    @MainActor
    static func all(in vm: AppViewModel) -> [PendingChange] {
        S99KeyLayer.allCases.flatMap { layer in
            let edits = vm.draft.edits(on: layer)
            // From top left to bottom right, as they lie on the keyboard.
            return S99LayoutData.keys.compactMap { key in
                edits[key.index].map { PendingChange(layer: layer, key: key.index, before: vm.hardwareValue(layer: layer, index: key.index), after: $0) }
            }
        }
    }
}

private struct LayerTag: View {
    let layer: S99KeyLayer

    var body: some View {
        Text(layer.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(layer == .fn ? Theme.onIce : Color.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(layer == .fn ? AnyShapeStyle(Theme.ice) : AnyShapeStyle(Color.primary.opacity(0.13)), in: Capsule())
            .fixedSize()
    }
}

/// Every pending change, the two layers apart.
struct PendingList: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        let changes = PendingChange.all(in: vm)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(S99KeyLayer.allCases) { layer in
                    let own = changes.filter { $0.layer == layer }
                    if !own.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 7) {
                                LayerTag(layer: layer)
                                Text("\(own.count) 处").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.bottom, 5)
                            ForEach(own) { change in
                                HStack(spacing: 8) {
                                    Text(change.name).fontWeight(.medium).frame(width: 92, alignment: .leading)
                                    Text(description(of: change.before, layer: layer)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                                    Text(description(of: change.after, layer: layer)).frame(maxWidth: .infinity, alignment: .leading)
                                    Button("撤回这一处", systemImage: "arrow.uturn.backward") { vm.withdrawKey(layer: layer, index: change.key) }
                                        .disabled(vm.isBusy)
                                        .labelStyle(.iconOnly)
                                        .buttonStyle(.plain)
                                        .foregroundStyle(.secondary)
                                        .help("撤回这一处")
                                }
                                .font(.callout)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(height: 32)
                                Hairline()
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 430)
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Palette

private struct AssignmentPalette: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject var selection: KeySelection
    let layer: S99KeyLayer
    @State var category: KeymapCategory
    @State var query: String

    private var isEnabled: Bool { selection.key != nil }
    private var current: S99KeyTuple? { selection.key.map { vm.effectiveValue(layer: layer, index: $0) } }

    private func assign(_ value: S99KeyTuple) {
        guard let key = selection.key else { return }
        vm.stageKey(layer: layer, index: key, value: value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                search
                captureButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            if selection.isCapturing {
                CaptureHint(selection: selection)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    UnderlineTabs(options: KeymapCategory.allCases.map { ($0, $0.rawValue) }, selection: query.isEmpty ? category : nil) { category = $0; query = "" }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .padding(.leading, 13)
                .padding(.trailing, 20)
                .padding(.top, 6)
                ScrollView {
                    content
                        .padding(.leading, 20)
                        .padding(.trailing, 12)
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                        .slimScroller()
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        // Not `disabled`, which would have every one of the hundred keys laid out again.
                        .allowsHitTesting(isEnabled)
                        .accessibilityHidden(!isEnabled)
                        .opacity(isEnabled ? 1 : 0.45)
                }
                .id(query.isEmpty ? category.rawValue : "search")
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.visible)
                .padding(.trailing, 6)
            }
        }
    }

    private var search: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索按键、快捷键或宏", text: $query)
                .textFieldStyle(.plain)
                .onSubmit { TextFocus.release() }
                .onExitCommand { query = ""; TextFocus.release() }
            if !query.isEmpty {
                Button("清除", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .font(.body)
        .padding(.horizontal, 13)
        .frame(height: 32)
        .background(Color.primary.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06)))
        .disabled(selection.isCapturing)
    }

    private var captureButton: some View {
        Button {
            if selection.isCapturing { selection.stopCapture() } else {
                query = ""
                selection.capture(assign)
            }
        } label: {
            Label(selection.isCapturing ? "取消录入" : "直接录入", systemImage: "keyboard").labelStyle(.titleAndIcon)
        }
        .buttonStyle(QuietButtonStyle(tint: Theme.accent, isActive: selection.isCapturing))
        .disabled(!isEnabled)
        .help(isEnabled ? "在键盘上按出想要的键或组合键" : "先选一个键")
    }

    @ViewBuilder
    private var content: some View {
        if query.isEmpty {
            switch category {
            case .keys:
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(KeyGroup.all, id: \.title) { group in
                        titled(group.title) { chips(group.items) }
                    }
                }
            case .shortcuts: functions(S99KeyCatalog.macShortcutItems)
            case .media: functions(S99KeyCatalog.mediaItems)
            case .mouse: functions(S99KeyCatalog.mouseAndSystemItems)
            case .combo: ComboBuilder(current: current, assign: assign)
            case .macro: MacroBinder(macros: vm.persisted.macros, assign: assign)
            case .rapid: RapidFireBuilder(assign: assign)
            }
        } else {
            let found = S99KeyCatalog.search(query, macros: vm.persisted.macros.map(\.name))
            if found.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("没有找到「\(query)」")
                    Text("组合键可以直接写，例如 cmd shift k").foregroundStyle(.secondary)
                }
                .font(.callout)
                .padding(.top, 6)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(found) { section in
                        titled(section.title) {
                            if section.title == KeymapCategory.keys.rawValue { chips(section.items) } else { functions(section.items) }
                        }
                    }
                }
            }
        }
    }

    private func titled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }

    private func chips(_ items: [S99CatalogItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 7)], alignment: .leading, spacing: 7) {
            ForEach(items) { item in
                KeyChip(label: item.label, isActive: item.tuple == current, layer: layer) { assign(item.tuple) }.equatable()
            }
        }
    }

    private func functions(_ items: [S99CatalogItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 236), spacing: 26)], alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                FunctionRow(item: item, isActive: item.tuple == current, layer: layer) { assign(item.tuple) }.equatable()
            }
        }
        .padding(.leading, -8)
    }
}

/// A function with a name: symbol, name and, for shortcuts, the keys it sends.
private struct FunctionRow: View, Equatable {
    let item: S99CatalogItem
    let isActive: Bool
    /// What `action` writes to, so a change of layer must replace it.
    let layer: S99KeyLayer
    let action: () -> Void
    @State private var isHovered = false

    static func == (a: Self, b: Self) -> Bool { a.item == b.item && a.isActive == b.isActive && a.layer == b.layer }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accent).opacity(isActive ? 1 : 0).frame(width: 14)
                Image(systemName: item.symbol).font(.system(size: 15)).frame(width: 24)
                Text(item.label)
                Spacer(minLength: 8)
                if item.tuple.isComboKey, item.label != item.tuple.shortDescription { Text(item.tuple.shortDescription).foregroundStyle(isActive ? .primary : .secondary) }
            }
            .font(.body.weight(isActive ? .medium : .regular))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(isActive ? AnyShapeStyle(Theme.chosenRow) : AnyShapeStyle(Color.primary.opacity(isHovered ? 0.07 : 0)), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .overlay(alignment: .bottom) { Hairline().padding(.leading, 10) }
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// While the next key press is being waited for.
private struct CaptureHint: View {
    @ObservedObject var selection: KeySelection

    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 7) {
                ForEach([(0x01, "⌃"), (0x04, "⌥"), (0x02, "⇧"), (0x08, "⌘")] as [(UInt8, String)], id: \.0) { bit, symbol in
                    let isDown = selection.capturedModifiers & bit != 0
                    Text(symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(isDown ? Theme.onIce : Color.secondary)
                        .frame(width: 38, height: 34)
                        .background(isDown ? AnyShapeStyle(Theme.ice) : AnyShapeStyle(Color.primary.opacity(0.08)), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            Text("在键盘上按出想要的键或组合键").font(.headline)
            Text("按 Esc 取消。⌘Tab、⌘空格这类被系统占用的录不到，请到「快捷键」或「组合键」里选。")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One entry of the palette; skipped by SwiftUI unless it becomes, or stops being, the current value.
private struct KeyChip: View, Equatable {
    let label: String
    let isActive: Bool
    /// What `action` writes to, so a change of layer must replace it.
    let layer: S99KeyLayer
    let action: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.label == b.label && a.isActive == b.isActive && a.layer == b.layer }

    var body: some View {
        if let print = KeycapLettering.print(label) {
            let chip = button { Text(print.text).font(print.font) }.accessibilityLabel(label)
            if print.text == label { chip } else { chip.help(label) }
        } else {
            button { Text(label) }
        }
    }

    private func button(@ViewBuilder label: () -> some View) -> some View {
        Button(action: action, label: label)
            .buttonStyle(ChipStyle(isActive: isActive))
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Small keycap-like button used throughout the palettes.
struct ChipStyle: ButtonStyle {
    var isActive: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration.label
            .font(.callout.weight(isActive ? .semibold : .regular))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: 32)
            .foregroundStyle(isActive ? Theme.onIce : Color.primary)
            .background(isActive ? AnyShapeStyle(Theme.ice) : AnyShapeStyle(Color.primary.opacity(isHovered ? 0.15 : 0.075)), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(isHovered && !isActive ? 0.16 : 0.05)))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .animation(.spring(duration: 0.2, bounce: 0.4), value: configuration.isPressed)
    }
}

private struct KeyGroup {
    let title: String
    let items: [S99CatalogItem]

    static let all: [KeyGroup] = [
        group("字母", Array(4...29)),
        group("数字", Array(30...39)),
        group("F 区", Array(58...69)),
        group("编辑与导航", [41, 43, 57, 44, 40, 42, 76, 73, 74, 77, 75, 78, 82, 81, 80, 79]),
        group("符号", [45, 46, 47, 48, 49, 51, 52, 53, 54, 55, 56]),
        group("修饰键", Array(224...231)),
        group("小键盘", Array(83...99))
    ]

    private static func group(_ title: String, _ usages: [UInt8]) -> KeyGroup {
        let byUsage = Dictionary(S99KeyCatalog.basicItems.map { ($0.hidUsage, $0) }, uniquingKeysWith: { a, _ in a })
        return KeyGroup(title: title, items: usages.compactMap { byUsage[$0] })
    }
}

private struct ComboBuilder: View {
    let current: S99KeyTuple?
    let assign: (S99KeyTuple) -> Void
    @State private var modifiers: UInt8 = 0x08
    @State private var target: UInt8 = 6

    private static let choices: [(bit: UInt8, title: String)] = [(0x01, "⌃ Control"), (0x04, "⌥ Option"), (0x02, "⇧ Shift"), (0x08, "⌘ Command")]

    var body: some View {
        let tuple = S99KeyTuple.normalKey(hidUsage: target, modifiers: modifiers)
        VStack(alignment: .leading, spacing: 16) {
            Text("按一下就发出整组按键。组合存在键盘里，换电脑也有效。").font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(Self.choices, id: \.bit) { choice in
                    Button(choice.title) { modifiers ^= choice.bit }
                        .buttonStyle(ChipStyle(isActive: modifiers & choice.bit != 0))
                        .accessibilityAddTraits(modifiers & choice.bit != 0 ? .isSelected : [])
                }
            }
            .frame(maxWidth: 460)
            HStack(spacing: 12) {
                Picker("主键", selection: $target) {
                    ForEach(S99KeyCatalog.basicItems.filter { $0.hidUsage < 224 }) { Text($0.label).tag($0.hidUsage) }
                }
                .frame(width: 190)
                Button("设为 \(tuple.shortDescription)") { assign(tuple) }
                    .glassButton(prominent: true)
                    .disabled(modifiers == 0 || tuple == current)
            }
        }
    }
}

private struct MacroBinder: View {
    let macros: [S99MacroDefinition]
    let assign: (S99KeyTuple) -> Void
    @State private var index = 0
    @State private var mode: S99MacroTriggerMode = .repeatCount
    @State private var repeats = 1

    var body: some View {
        if macros.isEmpty {
            Text("还没有宏。先到「宏」页录一个。").font(.callout).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("绑好后到「宏」页和宏一起写入。那里也能直接选触发键；这里适合绑到 Fn 层或指定次数。").font(.callout).foregroundStyle(.secondary)
                Picker("宏", selection: $index) {
                    ForEach(Array(macros.enumerated()), id: \.offset) { Text("\($1.name)（\($1.events.count) 步）").tag($0) }
                }
                .frame(width: 300)
                Picker("触发", selection: $mode) {
                    ForEach(S99MacroTriggerMode.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 300)
                if mode == .repeatCount { Stepper("执行 \(repeats) 次", value: $repeats, in: 1...254) }
                Button("绑定到这个键") {
                    assign(.macro(index: UInt8(clamping: min(index, macros.count - 1)), mode: mode, repeatCount: UInt8(clamping: repeats)))
                }
                .glassButton(prominent: true)
            }
        }
    }
}

private struct RapidFireBuilder: View {
    let assign: (S99KeyTuple) -> Void
    @State private var delay = 30.0
    @State private var count = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("按住时由键盘自己重复触发。").font(.callout).foregroundStyle(.secondary)
            LabeledContent("间隔 \(Int(delay)) 毫秒") { Slider(value: $delay, in: 5...250, step: 5).frame(width: 240) }
            LabeledContent(count == 0 ? "一直重复到松开" : "重复 \(Int(count)) 次") { Slider(value: $count, in: 0...50, step: 1).frame(width: 240) }
            Button("设为连发") { assign(.rapidFire(delayMs: UInt8(delay), count: UInt8(count))) }.glassButton(prominent: true)
        }
        .frame(maxWidth: 440, alignment: .leading)
    }
}
