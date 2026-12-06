import Foundation

/// User-selected display language for Floew's UI. Defaults to `.english`
/// regardless of macOS system locale so English stays the baseline unless
/// the user explicitly switches to Bahasa Indonesia.
public enum AppLanguage: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case english = "en"
    case indonesian = "id"

    public static let `default`: AppLanguage = .english

    public var id: String { rawValue }

    public var shortCode: String {
        switch self {
        case .english:    return "EN"
        case .indonesian: return "ID"
        }
    }

    public var displayName: String {
        switch self {
        case .english:    return "English"
        case .indonesian: return "Bahasa Indonesia"
        }
    }

    /// Picks the localized copy for the active app language.
    public func t(_ english: String, id indonesian: String) -> String {
        self == .indonesian ? indonesian : english
    }
}
