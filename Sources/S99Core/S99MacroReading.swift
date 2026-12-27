import Foundation

/// What a macro does, the way somebody would say it: ⌘C → ⌘V, or hello → Enter.
public enum S99MacroReading {
    /// Modifiers in the order macOS writes them.
    private static let signs: [(usages: Set<UInt8>, sign: String)] = [([224, 228], "⌃"), ([226, 230], "⌥"), ([225, 229], "⇧"), ([227, 231], "⌘")]
    private static let shift: Set<UInt8> = [225, 229]
    /// Their usual signs would look like the arrows between the steps.
    private static let arrows: [UInt8: String] = [79: "右箭头", 80: "左箭头", 81: "下箭头", 82: "上箭头"]

    public static func text(_ events: [S99MacroEvent]) -> String {
        var steps: [String] = [], typed = ""
        /// Modifiers held now, and whether another key has been pressed meanwhile.
        var held: [UInt8: Bool] = [:]
        func finishTyping() {
            guard !typed.isEmpty else { return }
            // A space at either end could not be seen.
            var characters = Array(typed)
            for i in characters.indices { if characters[i] == " " { characters[i] = "␣" } else { break } }
            for i in characters.indices.reversed() { if characters[i] == " " { characters[i] = "␣" } else { break } }
            steps.append(String(characters))
            typed = ""
        }
        for event in events {
            if event.isMouse {
                if event.isKeyDown { finishTyping(); steps.append("鼠标键") }
                continue
            }
            let usage = event.hidKeyCode
            if let sign = signs.first(where: { $0.usages.contains(usage) })?.sign {
                if event.isKeyDown {
                    held[usage] = false
                } else if held.removeValue(forKey: usage) == false {
                    finishTyping()
                    steps.append(sign)
                }
                continue
            }
            guard event.isKeyDown else { continue }
            for modifier in held.keys { held[modifier] = true }
            let name = arrows[usage] ?? S99KeyCatalog.hidUsageName(usage), modifiers = Set(held.keys)
            let isLetter = (4...29).contains(usage), isPlain = isLetter || (30...39).contains(usage) || (45...56).contains(usage) && name.count == 1 || usage == 44
            if isPlain, modifiers.isEmpty || isLetter && modifiers.isSubset(of: shift) {
                typed += usage == 44 ? " " : modifiers.isEmpty ? name.lowercased() : name.uppercased()
            } else {
                finishTyping()
                steps.append(signs.filter { !$0.usages.isDisjoint(with: modifiers) }.map(\.sign).joined() + name)
            }
        }
        finishTyping()
        for (usage, isUsed) in held.sorted(by: { $0.key < $1.key }) where !isUsed { steps.append(signs.first { $0.usages.contains(usage) }?.sign ?? "") }

        // The same several times over is said once.
        var said: [(step: String, times: Int)] = []
        for step in steps {
            if said.last?.step == step { said[said.count - 1].times += 1 } else { said.append((step, 1)) }
        }
        return said.map { $0.times > 1 ? "\($0.step) × \($0.times)" : $0.step }.joined(separator: " → ")
    }
}
