import Foundation

public enum WorkspaceEnforcementMode: String, Codable, CaseIterable, Hashable, Sendable {
    /// Persist the pinned app list and launch it during activation, but do not
    /// police other running apps while the Workspace is active.
    case off
    /// Switch Desktop / launch / arrange only. This is intentionally non-
    /// destructive and leaves other Workspaces' pinned apps alone.
    case arrangeOnly
    /// Hide apps pinned to other Workspaces while this Workspace is active.
    case hideWhenInactive
    /// Ask apps pinned to other Workspaces to quit while this Workspace is active.
    case quitWhenInactive
}

/// A Scene Workspace ("情境") bundles a layout + apps to launch + apps to quit
/// + Focus mode + hotkey + triggers. Activating a Workspace = one-click switch
/// between productivity contexts (Coding / Meeting / Reading / Streaming).
///
/// Pure value type; `WorkspaceStore` manages persistence and identity; the
/// FloewApp `WorkspaceActivator` consumes an instance and performs the apply.
public struct Workspace: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    /// Optional SF Symbol name shown on the preset card in the menu bar and Settings.
    /// When `nil` or empty, `resolvedIconName` returns a contextual default.
    public var iconName: String?
    /// References `CustomLayout.id`. If the referenced layout is deleted,
    /// `referencedLayout(in:)` returns nil; UI should flag the Workspace red
    /// and prevent activation until user re-picks.
    public var layoutID: UUID
    /// Optional Mission Control Desktop number. Scene switches via the user's
    /// macOS "Switch to Desktop N" keyboard shortcut; macOS does not expose a
    /// public API for assigning arbitrary third-party windows to Spaces.
    public var assignedDesktop: Int?
    /// Bundle IDs treated as belonging to this Workspace. They are launched on
    /// activation and may be hidden/quit when another Workspace is active,
    /// depending on that active Workspace's `enforcementMode`.
    public var pinnedApps: [String]
    /// Bundle IDs, e.g., "com.google.Chrome". Stable across app moves.
    public var appsToLaunch: [String]
    public var appsToQuit: [String]
    public var enforcementMode: WorkspaceEnforcementMode
    public var focusMode: FocusModeReference?
    public var hotkey: HotkeyBinding?
    public var triggers: [WorkspaceTrigger]
    /// Per-display layout overrides. When non-empty, workspace activation
    /// applies the matched layout to each connected screen instead of applying
    /// `layoutID` to the screen under the mouse. Screens not listed here fall
    /// back to `layoutID`.
    public var displayLayouts: [DisplayLayoutAssignment]
    /// When `true`, Fast Launch records window positions/sizes/displays for
    /// this preset's apps and restores them instead of forcing the preset layout.
    public var rememberWindowPositions: Bool
    /// Last captured normalized window positions per app bundle ID.
    public var savedWindowPositions: [WindowPlacementSnapshot]
    public var isPinned: Bool
    public var isPresetSeed: Bool
    public var isModified: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String? = nil,
        layoutID: UUID,
        assignedDesktop: Int? = nil,
        pinnedApps: [String] = [],
        appsToLaunch: [String] = [],
        appsToQuit: [String] = [],
        enforcementMode: WorkspaceEnforcementMode = .off,
        focusMode: FocusModeReference? = nil,
        hotkey: HotkeyBinding? = nil,
        triggers: [WorkspaceTrigger] = [],
        displayLayouts: [DisplayLayoutAssignment] = [],
        rememberWindowPositions: Bool = false,
        savedWindowPositions: [WindowPlacementSnapshot] = [],
        isPinned: Bool = false,
        isPresetSeed: Bool = false,
        isModified: Bool = false
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.layoutID = layoutID
        self.assignedDesktop = assignedDesktop
        self.pinnedApps = pinnedApps
        self.appsToLaunch = appsToLaunch
        self.appsToQuit = appsToQuit
        self.enforcementMode = enforcementMode
        self.focusMode = focusMode
        self.hotkey = hotkey
        self.triggers = triggers
        self.displayLayouts = displayLayouts
        self.rememberWindowPositions = rememberWindowPositions
        self.savedWindowPositions = savedWindowPositions
        self.isPinned = isPinned
        self.isPresetSeed = isPresetSeed
        self.isModified = isModified
    }

    /// Returns workspaces with pinned/starred items first while preserving
    /// original relative order within each group.
    public static func sortedWithPinnedFirst(_ workspaces: [Workspace]) -> [Workspace] {
        workspaces.filter(\.isPinned) + workspaces.filter { !$0.isPinned }
    }

    /// How an editor change to a `Workspace` should be persisted.
    public enum AutoSaveMode: Equatable, Sendable {
        case none
        case immediate
        case debounced
    }

    /// Classifies transitioning from `previous` to `self` so discrete controls
    /// (icons, toggles, layouts, hotkeys, app lists, adding/removing triggers)
    /// save right away while free-text typing (`name`, `focusMode`, trigger text)
    /// coalesces briefly before hitting disk.
    public func autoSaveMode(comparedTo previous: Workspace) -> AutoSaveMode {
        if self == previous { return .none }

        let discreteChanged =
            id != previous.id ||
            iconName != previous.iconName ||
            layoutID != previous.layoutID ||
            assignedDesktop != previous.assignedDesktop ||
            pinnedApps != previous.pinnedApps ||
            appsToLaunch != previous.appsToLaunch ||
            appsToQuit != previous.appsToQuit ||
            enforcementMode != previous.enforcementMode ||
            hotkey != previous.hotkey ||
            displayLayouts != previous.displayLayouts ||
            rememberWindowPositions != previous.rememberWindowPositions ||
            savedWindowPositions != previous.savedWindowPositions ||
            isPinned != previous.isPinned ||
            !Self.triggersDifferOnlyInText(triggers, previous.triggers)

        return discreteChanged ? .immediate : .debounced
    }

    private static func triggersDifferOnlyInText(
        _ lhs: [WorkspaceTrigger],
        _ rhs: [WorkspaceTrigger]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            if a == b { continue }
            switch (a, b) {
            case (.monitorConnect, .monitorConnect),
                 (.monitorDisconnect, .monitorDisconnect),
                 (.calendarEvent, .calendarEvent):
                continue
            default:
                return false
            }
        }
        return true
    }

    /// Returns the layout ID to use for a given display name.
    /// If the display has an explicit assignment in `displayLayouts`, that ID
    /// is returned; otherwise falls back to the workspace's primary `layoutID`.
    public func resolvedLayoutID(forDisplay name: String) -> UUID {
        displayLayouts.first(where: { $0.displayName == name })?.layoutID ?? layoutID
    }

    /// Effective SF Symbol icon name for this preset: explicit user choice if set,
    /// otherwise a sensible default inferred from the preset name.
    public var resolvedIconName: String {
        if let custom = iconName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        let lower = name.lowercased()
        if lower.contains("cod") || lower.contains("dev") || lower.contains("term") {
            return "terminal.fill"
        }
        if lower.contains("music") || lower.contains("audio") || lower.contains("spotify") {
            return "music.note"
        }
        if lower.contains("design") || lower.contains("art") || lower.contains("figma") {
            return "paintbrush.fill"
        }
        if lower.contains("read") || lower.contains("write") || lower.contains("doc") {
            return "book.fill"
        }
        if lower.contains("game") || lower.contains("play") {
            return "gamecontroller.fill"
        }
        if lower.contains("meet") || lower.contains("call") {
            return "video.fill"
        }
        return "bolt.fill"
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case iconName
        case layoutID
        case assignedDesktop
        case pinnedApps
        case appsToLaunch
        case appsToQuit
        case enforcementMode
        case focusMode
        case hotkey
        case triggers
        case displayLayouts
        case rememberWindowPositions
        case savedWindowPositions
        case isPinned
        case isPresetSeed
        case isModified
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.iconName = try c.decodeIfPresent(String.self, forKey: .iconName)
        self.layoutID = try c.decode(UUID.self, forKey: .layoutID)
        self.assignedDesktop = try c.decodeIfPresent(Int.self, forKey: .assignedDesktop)
        self.pinnedApps = try c.decodeIfPresent([String].self, forKey: .pinnedApps) ?? []
        self.appsToLaunch = try c.decodeIfPresent([String].self, forKey: .appsToLaunch) ?? []
        self.appsToQuit = try c.decodeIfPresent([String].self, forKey: .appsToQuit) ?? []
        self.enforcementMode = try c.decodeIfPresent(
            WorkspaceEnforcementMode.self,
            forKey: .enforcementMode
        ) ?? .off
        self.focusMode = try c.decodeIfPresent(FocusModeReference.self, forKey: .focusMode)
        self.hotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .hotkey)
        self.triggers = try c.decodeIfPresent([WorkspaceTrigger].self, forKey: .triggers) ?? []
        self.displayLayouts = try c.decodeIfPresent(
            [DisplayLayoutAssignment].self,
            forKey: .displayLayouts
        ) ?? []
        self.rememberWindowPositions = try c.decodeIfPresent(Bool.self, forKey: .rememberWindowPositions) ?? false
        self.savedWindowPositions = try c.decodeIfPresent(
            [WindowPlacementSnapshot].self,
            forKey: .savedWindowPositions
        ) ?? []
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.isPresetSeed = try c.decodeIfPresent(Bool.self, forKey: .isPresetSeed) ?? false
        self.isModified = try c.decodeIfPresent(Bool.self, forKey: .isModified) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(iconName, forKey: .iconName)
        try c.encode(layoutID, forKey: .layoutID)
        try c.encodeIfPresent(assignedDesktop, forKey: .assignedDesktop)
        try c.encode(pinnedApps, forKey: .pinnedApps)
        try c.encode(appsToLaunch, forKey: .appsToLaunch)
        try c.encode(appsToQuit, forKey: .appsToQuit)
        try c.encode(enforcementMode, forKey: .enforcementMode)
        try c.encodeIfPresent(focusMode, forKey: .focusMode)
        try c.encodeIfPresent(hotkey, forKey: .hotkey)
        try c.encode(triggers, forKey: .triggers)
        try c.encode(displayLayouts, forKey: .displayLayouts)
        try c.encode(rememberWindowPositions, forKey: .rememberWindowPositions)
        try c.encode(savedWindowPositions, forKey: .savedWindowPositions)
        try c.encode(isPinned, forKey: .isPinned)
        try c.encode(isPresetSeed, forKey: .isPresetSeed)
        try c.encode(isModified, forKey: .isModified)
    }
}
