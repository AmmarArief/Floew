import Carbon.HIToolbox
import Foundation

/// Visual appearance applied exclusively to Floew's own windows and popover.
public enum AppAppearance: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .system: return lang.t("System", id: "Sistem")
        case .light:  return lang.t("Light", id: "Terang")
        case .dark:   return lang.t("Dark", id: "Gelap")
        }
    }
}

/// Persisted user preferences for Settings → General.
public struct GeneralConfig: Codable, Equatable, Sendable {
    public static let defaultKeepAwakeShortcut = HotkeyBinding(
        keyCode: UInt32(kVK_ANSI_K),
        modifiers: [.control, .option, .command]
    )

    public static let defaultPopoverShortcut = HotkeyBinding(
        keyCode: UInt32(kVK_ANSI_F),
        modifiers: [.control, .option, .command]
    )

    public var appearance: AppAppearance
    public var translucentWindows: Bool
    public var translucentPopover: Bool
    public var keepAwakeShortcutEnabled: Bool
    public var keepAwakeShortcut: HotkeyBinding
    public var popoverShortcutEnabled: Bool
    public var popoverShortcut: HotkeyBinding
    /// Whether Window Layouts start active (`true`) or paused (`false`) when
    /// Floew launches. Defaults to `false` (paused on launch) so layouts only
    /// turn on when the user enables them or explicitly opts into auto-start.
    public var startWithLayoutsActive: Bool

    public static let `default` = GeneralConfig(
        appearance: .system,
        translucentWindows: true,
        translucentPopover: true,
        keepAwakeShortcutEnabled: false,
        keepAwakeShortcut: defaultKeepAwakeShortcut,
        popoverShortcutEnabled: false,
        popoverShortcut: defaultPopoverShortcut,
        startWithLayoutsActive: false
    )

    public init(
        appearance: AppAppearance = .system,
        translucentWindows: Bool = true,
        translucentPopover: Bool = true,
        keepAwakeShortcutEnabled: Bool = false,
        keepAwakeShortcut: HotkeyBinding = GeneralConfig.defaultKeepAwakeShortcut,
        popoverShortcutEnabled: Bool = false,
        popoverShortcut: HotkeyBinding = GeneralConfig.defaultPopoverShortcut,
        startWithLayoutsActive: Bool = false
    ) {
        self.appearance = appearance
        self.translucentWindows = translucentWindows
        self.translucentPopover = translucentPopover
        self.keepAwakeShortcutEnabled = keepAwakeShortcutEnabled
        self.keepAwakeShortcut = keepAwakeShortcut
        self.popoverShortcutEnabled = popoverShortcutEnabled
        self.popoverShortcut = popoverShortcut
        self.startWithLayoutsActive = startWithLayoutsActive
    }

    private enum CodingKeys: String, CodingKey {
        case appearance
        case translucentWindows
        case translucentPopover
        case keepAwakeShortcutEnabled
        case keepAwakeShortcut
        case popoverShortcutEnabled
        case popoverShortcut
        case startWithLayoutsActive
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.appearance = try c.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        self.translucentWindows = try c.decodeIfPresent(Bool.self, forKey: .translucentWindows) ?? true
        self.translucentPopover = try c.decodeIfPresent(Bool.self, forKey: .translucentPopover) ?? true
        self.keepAwakeShortcutEnabled = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeShortcutEnabled) ?? false
        self.keepAwakeShortcut = try c.decodeIfPresent(HotkeyBinding.self, forKey: .keepAwakeShortcut) ?? Self.defaultKeepAwakeShortcut
        self.popoverShortcutEnabled = try c.decodeIfPresent(Bool.self, forKey: .popoverShortcutEnabled) ?? false
        self.popoverShortcut = try c.decodeIfPresent(HotkeyBinding.self, forKey: .popoverShortcut) ?? Self.defaultPopoverShortcut
        self.startWithLayoutsActive = try c.decodeIfPresent(Bool.self, forKey: .startWithLayoutsActive) ?? false
    }
}
