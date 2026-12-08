import Foundation

public enum BackupArchiveError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
}

/// Portable JSON backup of Floew's layouts, FastLaunch presets, and preferences.
public struct BackupArchive: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let exportedAt: Date
    public let appVersion: String
    public let layouts: [CustomLayout]
    public let workspaces: [Workspace]
    public let animation: AnimationConfig
    public let dragSwap: DragSwapConfig
    public let dockReserveAllDisplays: Bool
    public let diagnosticsEnabled: Bool
    public let language: AppLanguage?
    public var keepAwake: KeepAwakeConfig?
    public var general: GeneralConfig?
    public var ports: PortsConfig?
    public var menuBar: MenuBarConfig?
    public var sound: SoundConfig?
    public var radar: RadarConfig?

    public init(
        schemaVersion: Int = BackupArchive.currentSchemaVersion,
        exportedAt: Date = Date(),
        appVersion: String,
        layouts: [CustomLayout],
        workspaces: [Workspace],
        animation: AnimationConfig,
        dragSwap: DragSwapConfig,
        dockReserveAllDisplays: Bool,
        diagnosticsEnabled: Bool,
        language: AppLanguage? = nil,
        keepAwake: KeepAwakeConfig? = nil,
        general: GeneralConfig? = nil,
        ports: PortsConfig? = nil,
        menuBar: MenuBarConfig? = nil,
        sound: SoundConfig? = nil,
        radar: RadarConfig? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.layouts = layouts
        self.workspaces = workspaces
        self.animation = animation
        self.dragSwap = dragSwap
        self.dockReserveAllDisplays = dockReserveAllDisplays
        self.diagnosticsEnabled = diagnosticsEnabled
        self.language = language
        self.keepAwake = keepAwake
        self.general = general
        self.ports = ports
        self.menuBar = menuBar
        self.sound = sound
        self.radar = radar
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(from data: Data) throws -> BackupArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(BackupArchive.self, from: data)
        guard archive.schemaVersion <= currentSchemaVersion else {
            throw BackupArchiveError.unsupportedSchemaVersion(archive.schemaVersion)
        }
        return archive
    }
}
