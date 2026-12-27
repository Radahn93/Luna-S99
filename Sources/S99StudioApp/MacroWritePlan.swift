import Foundation
import S99Core

/// What writing the macros would do, worked out once: this is what the user is asked about, and exactly this is written.
struct MacroWritePlan {
    let write: S99KeyWrite
    /// The keys that play a macro in the keyboard now.
    let triggersNow: [S99KeyLayer: [Int: S99KeyTuple]]
    /// For asking first.
    let summary: String
    /// For saying afterwards that it worked.
    let thanks: String

    @MainActor
    init(vm: AppViewModel) {
        let macros = vm.persisted.macros
        var keys: [S99KeyLayer: [Int: S99KeyTuple]] = [:], now: [S99KeyLayer: [Int: S99KeyTuple]] = [:], orphans = 0
        for layer in S99KeyLayer.allCases {
            let stored = vm.deviceState.map(of: layer), edits = vm.draft.edits(on: layer)
            now[layer] = stored.filter { S99LayoutData.byIndex[$0.key] != nil && $0.value.isMacro }
            // Every pending change that gives a key a macro or takes one away.
            var own = edits.filter { $0.value.isMacro || stored[$0.key]?.isMacro == true }
            // Writing replaces every macro in the keyboard, so a key that plays one beyond the list has lost it.
            for key in S99LayoutData.keys where (vm.effectiveValue(layer: layer, index: key.index).macroTrigger?.index ?? -1) >= macros.count {
                own[key.index] = S99LayoutData.defaultValue(layer: layer, index: key.index)
                orphans += 1
            }
            keys[layer] = own
        }
        write = S99KeyWrite(keys: keys, macros: macros)
        triggersNow = now

        func name(_ layer: S99KeyLayer, _ key: Int) -> String { (layer == .fn ? "Fn + " : "") + (S99LayoutData.byIndex[key]?.name ?? "\(key)") }
        let bound = macros.indices.map { position in
            vm.triggers(ofMacroAt: position).map { name($0.layer, $0.key) }
        }
        let freed = S99KeyLayer.allCases.flatMap { layer in
            S99LayoutData.keys.compactMap { key -> String? in
                guard let new = keys[layer]?[key.index], !new.isMacro else { return nil }
                return "· \(name(layer, key.index)) 不再播放宏，改为\(layer == .fn && new.isDisabled ? "自带功能" : " " + new.shortDescription)"
            }
        }
        let total = bound.map(\.count).reduce(0, +)
        var lines: [String]
        if macros.isEmpty {
            lines = ["没有宏要写入。绑过宏的键会恢复原来的功能；旧的宏还留在键盘里，只是没有键会播放它们。"]
        } else {
            lines = ["写入 \(macros.count) 个宏和 \(total) 个触发键，键盘里原有的宏会全部被替换。"]
            lines += zip(macros, bound).prefix(6).map { macro, keys in
                let text = S99MacroReading.text(macro.events)
                return "· \(macro.name.isEmpty ? "未命名" : macro.name)：\(text.isEmpty ? "还没有内容" : text.count > 30 ? text.prefix(30) + "…" : text)，\(keys.isEmpty ? "没选触发键" : "按 \(keys.joined(separator: "、"))")"
            }
            if macros.count > 6 { lines.append("· 还有 \(macros.count - 6) 个宏") }
        }
        lines += freed.prefix(6)
        if freed.count > 6 { lines.append("· 还有 \(freed.count - 6) 个键不再播放宏") }
        summary = lines.joined(separator: "\n")

        if macros.isEmpty {
            thanks = "绑过宏的键已恢复原来的功能"
        } else {
            let idle = zip(macros, bound).filter { !$0.events.isEmpty && $1.isEmpty }.count
            var text = "\(macros.count) 个宏已发送" + (total > 0 ? "，\(total) 个触发键已核对" : "")
            if idle > 0 { text += "，还有 \(idle) 个没选触发键" }
            if orphans > 0 { text += "，\(orphans) 个绑着旧宏的键已恢复出厂" }
            thanks = text + "。宏的内容读不回来，按一下试试"
        }
    }

    /// The keys that play a macro, in a table as the keyboard reports it.
    static func triggers(in bytes: [UInt8]) -> [Int: S99KeyTuple] {
        S99Protocol.decodeKeymap(bytes: bytes).filter { S99LayoutData.byIndex[$0.key] != nil && $0.value.isMacro }
    }
}
