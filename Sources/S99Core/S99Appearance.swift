import Foundation

public enum S99Appearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case light, dark, system
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .light: return "浅色"
        case .dark: return "深色"
        case .system: return "跟随系统"
        }
    }
}
