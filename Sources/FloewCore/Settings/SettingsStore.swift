import Foundation

/// Persists user-tunable runtime settings (`AnimationConfig`, `DragSwapConfig`)
/// as JSON at `fileURL`. First launch seeds defaults. Loading a v1 file (V0.2
/// shape, no `dragSwap` field) auto-migrates to v2 with `DragSwapConfig.default`
/// and atomically rewrites the file. Observers registered via `onChange` fire
/// after every successful mutation.
public final class SettingsStore {
    public private(set) var animation: AnimationConfig
    public private(set) var dragSwap: DragSwapConfig
    /// V0.6 diagnostic-logging master switch. Default `true` so users
    /// who upgrade silently keep diagnostic coverage; the AboutTab
    /// toggle lets them opt out (which drains the writer + deletes the
    /// `diagnostics/` directory).
    public private(set) var diagnosticsEnabled: Bool
    /// V0.7.6. When `true` the Dock's thickness is reserved on every display
    /// (V0.7.4's behaviour), leaving a dead strip on displays the Dock is not
    /// on. V0.8.2 made `false` the default and migrated everyone to it: each
    /// display reserves the Dock only while the Dock is on it, and
    /// `LayoutEngine` matches windows against both frames so a re-apply after
    /// the Dock hops keeps every window in its slot. See `TilingFrame`.
    public private(set) var dockReserveAllDisplays: Bool
    /// Display language preference (`en` by default; switchable live to `id`).
    public private(set) var language: AppLanguage
    /// Keep Awake preferences (sleep assertions, automation triggers, and menu bar indicator).
    public private(set) var keepAwake: KeepAwakeConfig
    /// General preferences (appearance, translucency, and global quick shortcuts).
    public private(set) var general: GeneralConfig
    /// Ports & Cloudflare Tunnels preferences.
    public private(set) var ports: PortsConfig
    /// Menu bar tab ordering, visibility, and icon customization.
    public private(set) var menuBar: MenuBarConfig
    /// Sound Studio mixer preferences.
    public private(set) var sound: SoundConfig
    /// Project & Agent Radar preferences.
    public private(set) var radar: RadarConfig
    /// Menu bar Lyrics Bar preferences.
    public private(set) var lyricsBar: LyricsBarConfig
    private let fileURL: URL
    private var observers: [UUID: () -> Void] = [:]

    public static let currentVersion = 5

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let data = try Data(contentsOf: fileURL)
            let decoded = try Self.decodeWithMigration(data: data)
            self.animation = decoded.animation
            self.dragSwap = decoded.dragSwap
            self.diagnosticsEnabled = decoded.diagnosticsEnabled
            self.dockReserveAllDisplays = decoded.dockReserveAllDisplays
            self.language = decoded.language
            self.keepAwake = decoded.keepAwake
            self.general = decoded.general
            self.ports = decoded.ports
            self.menuBar = decoded.menuBar
            self.sound = decoded.sound
            self.radar = decoded.radar
            self.lyricsBar = decoded.lyricsBar
            if decoded.needsRewrite { try persist() }
        } else {
            self.animation = .default
            self.dragSwap = .default
            self.diagnosticsEnabled = true
            self.dockReserveAllDisplays = false
            self.language = .default
            self.keepAwake = .default
            self.general = .default
            self.ports = .default
            self.menuBar = .default
            self.sound = .default
            self.radar = .default
            self.lyricsBar = .default
            try persist()
        }
    }

    public func setAnimation(_ config: AnimationConfig) throws {
        try write(storedFile(animation: config))
        animation = config
        notifyObservers()
    }

    public func setDragSwap(_ config: DragSwapConfig) throws {
        try write(storedFile(dragSwap: config))
        dragSwap = config
        notifyObservers()
    }

    public func setDiagnosticsEnabled(_ value: Bool) throws {
        try write(storedFile(diagnosticsEnabled: value))
        diagnosticsEnabled = value
        notifyObservers()
    }

    public func setDockReserveAllDisplays(_ value: Bool) throws {
        try write(storedFile(dockReserveAllDisplays: value))
        dockReserveAllDisplays = value
        notifyObservers()
    }

    public func setLanguage(_ value: AppLanguage) throws {
        try write(storedFile(language: value))
        language = value
        notifyObservers()
    }

    public func setKeepAwake(_ config: KeepAwakeConfig) throws {
        try write(storedFile(keepAwake: config))
        keepAwake = config
        notifyObservers()
    }

    public func setGeneral(_ config: GeneralConfig) throws {
        try write(storedFile(general: config))
        general = config
        notifyObservers()
    }

    public func setPorts(_ config: PortsConfig) throws {
        try write(storedFile(ports: config))
        ports = config
        notifyObservers()
    }

    public func setMenuBar(_ config: MenuBarConfig) throws {
        try write(storedFile(menuBar: config))
        menuBar = config
        notifyObservers()
    }

    public func setSound(_ config: SoundConfig) throws {
        try write(storedFile(sound: config))
        sound = config
        notifyObservers()
    }

    public func setRadar(_ config: RadarConfig) throws {
        try write(storedFile(radar: config))
        radar = config
        notifyObservers()
    }

    public func setLyricsBar(_ config: LyricsBarConfig) throws {
        try write(storedFile(lyricsBar: config))
        lyricsBar = config
        notifyObservers()
    }

    public func onChange(_ handler: @escaping () -> Void) -> Cancellable {
        let token = UUID()
        observers[token] = handler
        return Cancellable { [weak self] in self?.observers[token] = nil }
    }

    private func notifyObservers() {
        for h in observers.values { h() }
    }

    /// The file that would be written if `persist()` ran right now, with the
    /// given field overridden. Setters build it *before* mutating any stored
    /// property so a failed write leaves the store untouched.
    private func storedFile(
        animation: AnimationConfig? = nil,
        dragSwap: DragSwapConfig? = nil,
        diagnosticsEnabled: Bool? = nil,
        dockReserveAllDisplays: Bool? = nil,
        language: AppLanguage? = nil,
        keepAwake: KeepAwakeConfig? = nil,
        general: GeneralConfig? = nil,
        ports: PortsConfig? = nil,
        menuBar: MenuBarConfig? = nil,
        sound: SoundConfig? = nil,
        radar: RadarConfig? = nil,
        lyricsBar: LyricsBarConfig? = nil
    ) -> StoredFile {
        StoredFile(
            version: Self.currentVersion,
            animation: animation ?? self.animation,
            dragSwap: dragSwap ?? self.dragSwap,
            diagnosticsEnabled: diagnosticsEnabled ?? self.diagnosticsEnabled,
            dockReserveAllDisplays: dockReserveAllDisplays ?? self.dockReserveAllDisplays,
            language: language ?? self.language,
            keepAwake: keepAwake ?? self.keepAwake,
            general: general ?? self.general,
            ports: ports ?? self.ports,
            menuBar: menuBar ?? self.menuBar,
            sound: sound ?? self.sound,
            radar: radar ?? self.radar,
            lyricsBar: lyricsBar ?? self.lyricsBar
        )
    }

    private func persist() throws {
        try write(storedFile())
    }

    private func write(_ file: StoredFile) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }

    /// Decodes whatever schema version is on disk; returns `needsRewrite=true`
    /// if the file must be upgraded and persisted back.
    private static func decodeWithMigration(data: Data) throws -> Decoded {
        let versionProbe = try JSONDecoder().decode(VersionProbe.self, from: data)
        switch versionProbe.version {
        case 5:
            let v5 = try JSONDecoder().decode(StoredFile.self, from: data)
            return Decoded(animation: v5.animation, dragSwap: v5.dragSwap,
                           diagnosticsEnabled: v5.diagnosticsEnabled,
                           dockReserveAllDisplays: v5.dockReserveAllDisplays,
                           language: v5.language ?? .default,
                           keepAwake: v5.keepAwake ?? .default,
                           general: v5.general ?? .default,
                           ports: v5.ports ?? .default,
                           menuBar: v5.menuBar ?? .default,
                           sound: v5.sound ?? .default,
                           radar: v5.radar ?? .default,
                           lyricsBar: v5.lyricsBar ?? .default,
                           needsRewrite: false)
        case 4:
            let v4 = try JSONDecoder().decode(StoredFile.self, from: data)
            // V0.8.2: move everyone to reserving the Dock only where it is.
            // v4's `true` was almost always the untouched default, and the
            // stability it bought now comes from `LayoutEngine`'s alternate
            // frames instead. Turning it back on sticks from v5 onward.
            return Decoded(animation: v4.animation, dragSwap: v4.dragSwap,
                           diagnosticsEnabled: v4.diagnosticsEnabled,
                           dockReserveAllDisplays: false,
                           language: v4.language ?? .default,
                           keepAwake: v4.keepAwake ?? .default,
                           general: v4.general ?? .default,
                           ports: v4.ports ?? .default,
                           menuBar: v4.menuBar ?? .default,
                           sound: v4.sound ?? .default,
                           radar: v4.radar ?? .default,
                           lyricsBar: v4.lyricsBar ?? .default,
                           needsRewrite: true)
        case 3:
            let v3 = try JSONDecoder().decode(StoredFileV3.self, from: data)
            return Decoded(animation: v3.animation, dragSwap: v3.dragSwap,
                           diagnosticsEnabled: v3.diagnosticsEnabled,
                           dockReserveAllDisplays: false,
                           language: .default,
                           keepAwake: .default,
                           general: .default,
                           ports: .default,
                           menuBar: .default,
                           sound: .default,
                           radar: .default,
                           lyricsBar: .default,
                           needsRewrite: true)
        case 2:
            let v2 = try JSONDecoder().decode(StoredFileV2.self, from: data)
            // Default V0.6 diagnostics ON for upgraded users — they can
            // still opt out via the AboutTab toggle.
            return Decoded(animation: v2.animation, dragSwap: v2.dragSwap,
                           diagnosticsEnabled: true, dockReserveAllDisplays: false,
                           language: .default,
                           keepAwake: .default,
                           general: .default,
                           ports: .default,
                           menuBar: .default,
                           sound: .default,
                           radar: .default,
                           lyricsBar: .default,
                           needsRewrite: true)
        case 1:
            let v1 = try JSONDecoder().decode(StoredFileV1.self, from: data)
            return Decoded(animation: v1.animation, dragSwap: .default,
                           diagnosticsEnabled: true, dockReserveAllDisplays: false,
                           language: .default,
                           keepAwake: .default,
                           general: .default,
                           ports: .default,
                           menuBar: .default,
                           sound: .default,
                           radar: .default,
                           lyricsBar: .default,
                           needsRewrite: true)
        default:
            guard versionProbe.version > currentVersion else {
                throw DecodingError.dataCorrupted(.init(
                    codingPath: [],
                    debugDescription: "Unsupported settings schema version \(versionProbe.version)"
                ))
            }
            // Written by a newer Scene. `AppDelegate.init` turns a store-init
            // throw into `fatalError`, so refusing this file would mean anyone
            // who ran a newer build and then went back could not launch at all.
            // Take the fields this build understands, default the rest.
            let future = try JSONDecoder().decode(LenientFile.self, from: data)
            // `needsRewrite: false` deliberately: do not downgrade the file on
            // load, so returning to the newer build finds its settings intact.
            // Saving any setting from here does rewrite it at this build's
            // version, which is the user's own action rather than a silent one.
            return Decoded(
                animation: future.animation ?? .default,
                dragSwap: future.dragSwap ?? .default,
                diagnosticsEnabled: future.diagnosticsEnabled ?? true,
                dockReserveAllDisplays: future.dockReserveAllDisplays ?? false,
                language: future.language ?? .default,
                keepAwake: future.keepAwake ?? .default,
                general: future.general ?? .default,
                ports: future.ports ?? .default,
                menuBar: future.menuBar ?? .default,
                sound: future.sound ?? .default,
                radar: future.radar ?? .default,
                lyricsBar: future.lyricsBar ?? .default,
                needsRewrite: false
            )
        }
    }

    private struct VersionProbe: Codable { let version: Int }

    /// Whatever `decodeWithMigration` managed to read, plus whether the file
    /// on disk has to be upgraded and written back.
    private struct Decoded {
        let animation: AnimationConfig
        let dragSwap: DragSwapConfig
        let diagnosticsEnabled: Bool
        let dockReserveAllDisplays: Bool
        let language: AppLanguage
        let keepAwake: KeepAwakeConfig
        let general: GeneralConfig
        let ports: PortsConfig
        let menuBar: MenuBarConfig
        let sound: SoundConfig
        let radar: RadarConfig
        let lyricsBar: LyricsBarConfig
        let needsRewrite: Bool
    }

    private struct StoredFile: Codable {
        let version: Int
        let animation: AnimationConfig
        let dragSwap: DragSwapConfig
        let diagnosticsEnabled: Bool
        let dockReserveAllDisplays: Bool
        let language: AppLanguage?
        let keepAwake: KeepAwakeConfig?
        let general: GeneralConfig?
        let ports: PortsConfig?
        let menuBar: MenuBarConfig?
        let sound: SoundConfig?
        let radar: RadarConfig?
        let lyricsBar: LyricsBarConfig?
    }

    /// Every field optional, so a file from a future schema still yields
    /// whatever this build knows how to read. Unknown keys are ignored.
    private struct LenientFile: Codable {
        let animation: AnimationConfig?
        let dragSwap: DragSwapConfig?
        let diagnosticsEnabled: Bool?
        let dockReserveAllDisplays: Bool?
        let language: AppLanguage?
        let keepAwake: KeepAwakeConfig?
        let general: GeneralConfig?
        let ports: PortsConfig?
        let menuBar: MenuBarConfig?
        let sound: SoundConfig?
        let radar: RadarConfig?
        let lyricsBar: LyricsBarConfig?
    }

    private struct StoredFileV3: Codable {
        let version: Int
        let animation: AnimationConfig
        let dragSwap: DragSwapConfig
        let diagnosticsEnabled: Bool
    }

    private struct StoredFileV2: Codable {
        let version: Int
        let animation: AnimationConfig
        let dragSwap: DragSwapConfig
    }

    private struct StoredFileV1: Codable {
        let version: Int
        let animation: AnimationConfig
    }
}
