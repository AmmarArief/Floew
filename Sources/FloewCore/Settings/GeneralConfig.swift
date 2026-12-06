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

    public static let `default` = GeneralConfig(
        appearance: .system,
        translucentWindows: true,
        translucentPopover: true,
        keepAwakeShortcutEnabled: false,
        keepAwakeShortcut: defaultKeepAwakeShortcut,
        popoverShortcutEnabled: false,
        popoverShortcut: defaultPopoverShortcut
    )

    public init(
        appearance: AppAppearance = .system,
        translucentWindows: Bool = true,
        translucentPopover: Bool = true,
        keepAwakeShortcutEnabled: Bool = false,
        keepAwakeShortcut: HotkeyBinding = GeneralConfig.defaultKeepAwakeShortcut,
        popoverShortcutEnabled: Bool = false,
        popoverShortcut: HotkeyBinding = GeneralConfig.defaultPopoverShortcut
    ) {
        self.appearance = appearance
        self.translucentWindows = translucentWindows
        self.translucentPopover = translucentPopover
        self.keepAwakeShortcutEnabled = keepAwakeShortcutEnabled
        self.keepAwakeShortcut = keepAwakeShortcut
        self.popoverShortcutEnabled = popoverShortcutEnabled
        self.popoverShortcut = popoverShortcut
    }
}
