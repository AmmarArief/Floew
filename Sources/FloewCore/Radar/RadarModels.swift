import Foundation

/// Sub-tabs inside Floew's Project & Agent Radar popover card.
public enum RadarSubTab: String, CaseIterable, Hashable, Codable, Sendable {
    case agents
    case projects
    case caches
}

/// Classification of an active AI coding agent or heavy development build process.
public enum RadarAgentKind: String, CaseIterable, Hashable, Codable, Sendable {
    case omp
    case claude
    case agy
    case commandCode
    case codex
    case gemini
    case openCode
    case cargo
    case swiftBuild
    case xcodebuild
    case nodeBuild
    case custom

    public var isBuild: Bool {
        switch self {
        case .cargo, .swiftBuild, .xcodebuild, .nodeBuild:
            return true
        case .omp, .claude, .agy, .commandCode, .codex, .gemini, .openCode, .custom:
            return false
        }
    }

    public var displayName: String {
        switch self {
        case .omp:         return "omp"
        case .claude:      return "Claude Code"
        case .agy:         return "Antigravity"
        case .commandCode: return "Command Code"
        case .codex:       return "Codex"
        case .gemini:      return "Gemini CLI"
        case .openCode:    return "OpenCode"
        case .cargo:       return "Cargo / Rust"
        case .swiftBuild:  return "Swift Build"
        case .xcodebuild:  return "Xcode Build"
        case .nodeBuild:   return "JS / TS Build"
        case .custom:      return "Agent"
        }
    }

    public var symbolName: String {
        switch self {
        case .cargo, .swiftBuild, .xcodebuild, .nodeBuild:
            return "hammer.fill"
        default:
            return "cpu.fill"
        }
    }
}

/// Live activity status of an agent or build process.
public enum RadarAgentStatus: String, Hashable, Codable, Sendable {
    case working
    case building
    case active
    case idle

    public func label(in lang: AppLanguage) -> String {
        switch self {
        case .working:  return lang.t("Working", id: "Bekerja")
        case .building: return lang.t("Building", id: "Membuild")
        case .active:   return lang.t("Active", id: "Aktif")
        case .idle:     return lang.t("Idle", id: "Diam")
        }
    }

    public var isBusy: Bool {
        self == .working || self == .building || self == .active
    }
}

/// A live AI coding agent session or heavy build running on the local Mac.
public struct RadarAgentEntry: Identifiable, Equatable, Hashable, Sendable {
    public let pid: Int32
    public let name: String
    public let kind: RadarAgentKind
    public let status: RadarAgentStatus
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let workingDirectory: String?
    public let repoName: String?
    public let branch: String?
    public let herdrTerminalAddress: String?
    public let herdrTabName: String?
    public var isBellArmed: Bool

    public var id: Int32 { pid }

    public var displayTitle: String {
        if let project = repoName ?? workingDirectory.map({ URL(fileURLWithPath: $0).lastPathComponent }),
           !project.isEmpty {
            return "\(name) · \(project)"
        }
        return name
    }

    public init(
        pid: Int32,
        name: String,
        kind: RadarAgentKind,
        status: RadarAgentStatus,
        cpuPercent: Double = 0,
        memoryBytes: UInt64 = 0,
        workingDirectory: String? = nil,
        repoName: String? = nil,
        branch: String? = nil,
        herdrTerminalAddress: String? = nil,
        herdrTabName: String? = nil,
        isBellArmed: Bool = false
    ) {
        self.pid = pid
        self.name = name
        self.kind = kind
        self.status = status
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.workingDirectory = workingDirectory
        self.repoName = repoName
        self.branch = branch
        self.herdrTerminalAddress = herdrTerminalAddress
        self.herdrTabName = herdrTabName
        self.isBellArmed = isBellArmed
    }
}

/// Optional terminal tab metadata parsed from Herdr (`hc ls --json`).
public struct HerdrSessionSnapshot: Equatable, Hashable, Sendable {
    public let address: String
    public let agent: String?
    public let cwd: String
    public let status: String?
    public let whereLocation: String?
    public let tabName: String?

    public init(
        address: String,
        agent: String?,
        cwd: String,
        status: String?,
        whereLocation: String?,
        tabName: String?
    ) {
        self.address = address
        self.agent = agent
        self.cwd = cwd
        self.status = status
        self.whereLocation = whereLocation
        self.tabName = tabName
    }
}

/// A discovered local Git repository inside one of the user's coding watch roots.
public struct RadarRepoEntry: Identifiable, Equatable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let branch: String
    public let dirtyCount: Int
    public let worktreeCount: Int
    public let remoteURL: URL?

    public var id: String { path }
    public var isClean: Bool { dirtyCount == 0 }

    public init(
        path: String,
        name: String,
        branch: String,
        dirtyCount: Int = 0,
        worktreeCount: Int = 1,
        remoteURL: URL? = nil
    ) {
        self.path = path
        self.name = name
        self.branch = branch
        self.dirtyCount = max(0, dirtyCount)
        self.worktreeCount = max(1, worktreeCount)
        self.remoteURL = remoteURL
    }
}

/// Kind of reclaimable developer build cache.
public enum RadarCacheKind: String, CaseIterable, Hashable, Codable, Sendable {
    case derivedData
    case rustTarget
    case swiftBuild
    case nodeModules
    case other

    public var tagLabel: String {
        switch self {
        case .derivedData: return "Xcode"
        case .rustTarget:  return "Rust"
        case .swiftBuild:  return "Swift"
        case .nodeModules: return "Node"
        case .other:       return "Cache"
        }
    }
}

/// A scanned developer build cache directory that can be safely trashed.
public struct RadarCacheEntry: Identifiable, Equatable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let detail: String
    public let kind: RadarCacheKind
    public let sizeBytes: UInt64

    public var id: String { path }

    public init(
        path: String,
        name: String,
        detail: String,
        kind: RadarCacheKind,
        sizeBytes: UInt64
    ) {
        self.path = path
        self.name = name
        self.detail = detail
        self.kind = kind
        self.sizeBytes = sizeBytes
    }
}

/// Preferred terminal app used when opening a project or jumping to a session.
public enum RadarTerminalApp: String, CaseIterable, Hashable, Codable, Identifiable, Sendable {
    case automatic
    case herdr
    case terminal
    case iterm
    case ghostty
    case warp

    public var id: String { rawValue }

    public func title(in lang: AppLanguage) -> String {
        switch self {
        case .automatic: return lang.t("Automatic (Herdr → Terminal)", id: "Otomatis (Herdr → Terminal)")
        case .herdr:     return "Herdr"
        case .terminal:  return "Terminal"
        case .iterm:     return "iTerm2"
        case .ghostty:   return "Ghostty"
        case .warp:      return "Warp"
        }
    }
}

/// Preferred code editor used for 1-click project open actions.
public enum RadarEditorApp: String, CaseIterable, Hashable, Codable, Identifiable, Sendable {
    case automatic
    case vscode
    case cursor
    case zed
    case xcode
    case finder

    public var id: String { rawValue }

    public func title(in lang: AppLanguage) -> String {
        switch self {
        case .automatic: return lang.t("Automatic", id: "Otomatis")
        case .vscode:    return "VS Code"
        case .cursor:    return "Cursor"
        case .zed:       return "Zed"
        case .xcode:     return "Xcode"
        case .finder:    return "Finder"
        }
    }
}

/// Persisted user configuration for Project & Agent Radar.
public struct RadarConfig: Codable, Equatable, Sendable {
    /// Default root folder relative to `FileManager.default.homeDirectoryForCurrentUser`.
    public static var defaultWatchRoots: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/Documents/Coding"]
    }

    public var watchRootPaths: [String]
    public var enableHerdrIntegration: Bool
    public var preferredTerminal: RadarTerminalApp
    public var preferredEditor: RadarEditorApp
    public var customAgentPatterns: [String]
    public var watchAllBuildsByDefault: Bool

    public static let `default` = RadarConfig(
        watchRootPaths: defaultWatchRoots,
        enableHerdrIntegration: true,
        preferredTerminal: .automatic,
        preferredEditor: .automatic,
        customAgentPatterns: [],
        watchAllBuildsByDefault: false
    )

    public init(
        watchRootPaths: [String] = RadarConfig.defaultWatchRoots,
        enableHerdrIntegration: Bool = true,
        preferredTerminal: RadarTerminalApp = .automatic,
        preferredEditor: RadarEditorApp = .automatic,
        customAgentPatterns: [String] = [],
        watchAllBuildsByDefault: Bool = false
    ) {
        self.watchRootPaths = watchRootPaths
        self.enableHerdrIntegration = enableHerdrIntegration
        self.preferredTerminal = preferredTerminal
        self.preferredEditor = preferredEditor
        self.customAgentPatterns = customAgentPatterns
        self.watchAllBuildsByDefault = watchAllBuildsByDefault
    }

    private enum CodingKeys: String, CodingKey {
        case watchRootPaths
        case enableHerdrIntegration
        case preferredTerminal
        case preferredEditor
        case customAgentPatterns
        case watchAllBuildsByDefault
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            watchRootPaths: try c.decodeIfPresent([String].self, forKey: .watchRootPaths) ?? Self.defaultWatchRoots,
            enableHerdrIntegration: try c.decodeIfPresent(Bool.self, forKey: .enableHerdrIntegration) ?? true,
            preferredTerminal: try c.decodeIfPresent(RadarTerminalApp.self, forKey: .preferredTerminal) ?? .automatic,
            preferredEditor: try c.decodeIfPresent(RadarEditorApp.self, forKey: .preferredEditor) ?? .automatic,
            customAgentPatterns: try c.decodeIfPresent([String].self, forKey: .customAgentPatterns) ?? [],
            watchAllBuildsByDefault: try c.decodeIfPresent(Bool.self, forKey: .watchAllBuildsByDefault) ?? false
        )
    }
}
