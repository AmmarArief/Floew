import Foundation

/// Feature tabs that can appear inside Floew's menu bar popover.
public enum MenuBarFeatureTab: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case fastLaunch
    case layouts
    case awake
    case sound
    case ports
    case controls

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .fastLaunch: return "play.square.stack.fill"
        case .layouts:    return "rectangle.split.2x2"
        case .awake:      return "sun.max.fill"
        case .sound:      return "speaker.wave.2.fill"
        case .ports:      return "network"
        case .controls:   return "switch.2"
        }
    }

    public func title(in lang: AppLanguage) -> String {
        switch self {
        case .fastLaunch: return "Fast Launch"
        case .layouts:    return lang.t("Window Layouts", id: "Tata Letak Jendela")
        case .awake:      return "Keep Awake"
        case .sound:      return lang.t("Sound Studio", id: "Sound Studio")
        case .ports:      return lang.t("Ports & Tunnels", id: "Port & Tunnel")
        case .controls:   return lang.t("Controls", id: "Kontrol")
        }
    }

    public func shortLabel(in lang: AppLanguage) -> String {
        switch self {
        case .fastLaunch: return "Launch"
        case .layouts:    return lang.t("Layouts", id: "Layout")
        case .awake:      return "Awake"
        case .sound:      return lang.t("Sound", id: "Suara")
        case .ports:      return lang.t("Ports", id: "Port")
        case .controls:   return lang.t("Controls", id: "Kontrol")
        }
    }

    public func sectionTitle(in lang: AppLanguage) -> String {
        switch self {
        case .fastLaunch: return "FAST LAUNCH"
        case .layouts:    return lang.t("WINDOW LAYOUTS", id: "TATA LETAK JENDELA")
        case .awake:      return "KEEP AWAKE"
        case .sound:      return lang.t("SOUND STUDIO", id: "SOUND STUDIO")
        case .ports:      return lang.t("PORTS & TUNNELS", id: "PORT & TUNNEL")
        case .controls:   return lang.t("QUICK CONTROLS", id: "KONTROL CEPAT")
        }
    }

    public func subtitle(in lang: AppLanguage) -> String {
        switch self {
        case .fastLaunch:
            return lang.t(
                "One-click app stacks with window position memory.",
                id: "Buka kumpulan aplikasi sekali klik dengan memori posisi jendela."
            )
        case .layouts:
            return lang.t(
                "Snap and tile windows with presets and hotkeys.",
                id: "Atur dan tata jendela dengan preset dan pintasan."
            )
        case .awake:
            return lang.t(
                "Keep your Mac awake on a timer or indefinitely.",
                id: "Jaga Mac tetap menyala dengan timer atau tanpa batas."
            )
        case .sound:
            return lang.t(
                "Per-app volume, boost, solo, live VU meters, and audio routing.",
                id: "Volume per aplikasi, boost, solo, VU meter live, dan routing audio."
            )
        case .ports:
            return lang.t(
                "Inspect local ports and launch Cloudflare Tunnels.",
                id: "Pantau port lokal dan jalankan Cloudflare Tunnels."
            )
        case .controls:
            return lang.t(
                "Quick switches for layouts, animations, and language.",
                id: "Saklar cepat untuk tata letak, animasi, dan bahasa."
            )
        }
    }
}

/// Persisted customization for Floew's menu bar icon and popover tab bar.
public struct MenuBarConfig: Codable, Equatable, Sendable {
    /// Curated SF Symbols offered in Settings → Menu bar (`nil` = default Floew sailboat mark).
    public static let curatedIconSymbols: [String] = [
        "bolt.fill", "star.fill", "heart.fill", "flame.fill", "sparkles",
        "leaf.fill", "drop.fill", "snowflake", "sun.max.fill", "moon.fill",
        "cloud.fill", "mountain.2.fill", "circle.fill", "square.fill", "diamond.fill",
        "hexagon.fill", "infinity", "command", "cpu.fill", "terminal.fill",
        "waveform", "wand.and.stars", "key.fill", "crown.fill", "gamecontroller.fill",
        "headphones", "music.note", "paperplane.fill", "network", "speaker.wave.2.fill",
    ]

    public var tabOrder: [MenuBarFeatureTab]
    public var enabledTabs: [MenuBarFeatureTab]
    /// `nil` uses Floew's canonical `MenuBarIcon` sailboat template.
    public var menuBarIconSymbol: String?

    public static let `default` = MenuBarConfig(
        tabOrder: MenuBarFeatureTab.allCases,
        enabledTabs: MenuBarFeatureTab.allCases,
        menuBarIconSymbol: nil
    )

    public init(
        tabOrder: [MenuBarFeatureTab] = MenuBarFeatureTab.allCases,
        enabledTabs: [MenuBarFeatureTab] = MenuBarFeatureTab.allCases,
        menuBarIconSymbol: String? = nil
    ) {
        self.tabOrder = Self.canonicalOrder(tabOrder)
        let validEnabled = Self.canonicalEnabled(enabledTabs, order: self.tabOrder)
        self.enabledTabs = validEnabled
        let trimmed = menuBarIconSymbol?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.menuBarIconSymbol = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    /// Tabs currently visible in the popover, in the user's chosen order.
    /// Guaranteed non-empty (falls back to the first tab in `tabOrder`).
    public var visibleTabs: [MenuBarFeatureTab] {
        let enabledSet = Set(enabledTabs)
        let ordered = tabOrder.filter { enabledSet.contains($0) }
        return ordered.isEmpty ? [tabOrder.first ?? .fastLaunch] : ordered
    }

    public func isEnabled(_ tab: MenuBarFeatureTab) -> Bool {
        enabledTabs.contains(tab)
    }

    /// Returns an updated config toggling `tab`. Refuses to disable the last remaining enabled tab.
    public func settingEnabled(_ enabled: Bool, for tab: MenuBarFeatureTab) -> MenuBarConfig {
        var next = self
        if enabled {
            if !next.enabledTabs.contains(tab) {
                next.enabledTabs.append(tab)
                next.enabledTabs = Self.canonicalEnabled(next.enabledTabs, order: next.tabOrder)
            }
        } else {
            let remaining = next.enabledTabs.filter { $0 != tab }
            guard !remaining.isEmpty else { return self }
            next.enabledTabs = remaining
        }
        return next
    }

    /// Moves `tab` to `destinationIndex` inside `tabOrder` and keeps `enabledTabs` ordered consistently.
    public func moving(tab: MenuBarFeatureTab, to destinationIndex: Int) -> MenuBarConfig {
        guard let sourceIndex = tabOrder.firstIndex(of: tab) else { return self }
        let clampedDest = min(max(destinationIndex, 0), tabOrder.count - 1)
        guard sourceIndex != clampedDest else { return self }
        var next = self
        var order = next.tabOrder
        let item = order.remove(at: sourceIndex)
        order.insert(item, at: clampedDest)
        next.tabOrder = order
        next.enabledTabs = Self.canonicalEnabled(next.enabledTabs, order: order)
        return next
    }

    /// Moves `tab` up (`-1`) or down (`+1`) by one slot.
    public func nudging(tab: MenuBarFeatureTab, by delta: Int) -> MenuBarConfig {
        guard let idx = tabOrder.firstIndex(of: tab) else { return self }
        return moving(tab: tab, to: idx + delta)
    }

    private enum CodingKeys: String, CodingKey {
        case tabOrder
        case enabledTabs
        case menuBarIconSymbol
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawOrder = try c.decodeIfPresent([MenuBarFeatureTab].self, forKey: .tabOrder) ?? MenuBarFeatureTab.allCases
        let rawEnabled = try c.decodeIfPresent([MenuBarFeatureTab].self, forKey: .enabledTabs) ?? MenuBarFeatureTab.allCases
        let rawIcon = try c.decodeIfPresent(String.self, forKey: .menuBarIconSymbol)
        // Newly added feature tabs (not present in an older saved tabOrder) default to enabled
        // so upgrading users discover new features automatically unless they turn them off.
        let missingFromSavedOrder = MenuBarFeatureTab.allCases.filter { !rawOrder.contains($0) }
        self.init(
            tabOrder: rawOrder,
            enabledTabs: rawEnabled + missingFromSavedOrder,
            menuBarIconSymbol: rawIcon
        )
    }

    private static func canonicalOrder(_ input: [MenuBarFeatureTab]) -> [MenuBarFeatureTab] {
        var seen: Set<MenuBarFeatureTab> = []
        var result: [MenuBarFeatureTab] = []
        for tab in input where seen.insert(tab).inserted {
            result.append(tab)
        }
        for tab in MenuBarFeatureTab.allCases where seen.insert(tab).inserted {
            result.append(tab)
        }
        return result
    }

    private static func canonicalEnabled(
        _ input: [MenuBarFeatureTab],
        order: [MenuBarFeatureTab]
    ) -> [MenuBarFeatureTab] {
        let set = Set(input)
        let filtered = order.filter { set.contains($0) }
        return filtered.isEmpty ? [order.first ?? .fastLaunch] : filtered
    }
}
