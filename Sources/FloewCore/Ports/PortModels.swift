import Foundation

/// Active sub-mode inside Floew's Ports & Tunnels menu bar card.
public enum PortViewMode: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case local
    case cloudflare

    public var id: String { rawValue }

    public func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .local:      return lang.t("Local", id: "Lokal")
        case .cloudflare: return lang.t("Cloudflare", id: "Cloudflare")
        }
    }
}

/// Origin scheme used when creating a Cloudflare Quick Tunnel for a local port.
public enum TunnelOriginScheme: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case http
    case https

    public var id: String { rawValue }

    public var label: String { rawValue.uppercased() }
}

/// A single listening TCP port discovered on the local Mac.
public struct ListeningPort: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let pid: Int32
    public let port: Int
    public let processName: String
    /// Raw bind address from `lsof` (e.g. `*`, `127.0.0.1`, `::1`).
    public let address: String
    /// Process owner UID if reported by `lsof`.
    public let uid: Int?
    /// `true` when the process matches the configured protected/system list or Floew itself.
    public let isSystemOrProtected: Bool

    public var id: String { "\(pid):\(port)" }

    public var localURLString: String { "http://localhost:\(port)" }

    public init(
        pid: Int32,
        port: Int,
        processName: String,
        address: String = "*",
        uid: Int? = nil,
        isSystemOrProtected: Bool = false
    ) {
        self.pid = pid
        self.port = port
        self.processName = processName
        self.address = address
        self.uid = uid
        self.isSystemOrProtected = isSystemOrProtected
    }
}

/// Process-grouped node used by the Ports Tree View (`⌘T`).
public struct PortProcessGroup: Identifiable, Equatable, Hashable, Sendable {
    public let pid: Int32
    public let processName: String
    public let isSystemOrProtected: Bool
    public let ports: [ListeningPort]

    public var id: Int32 { pid }

    public init(
        pid: Int32,
        processName: String,
        isSystemOrProtected: Bool,
        ports: [ListeningPort]
    ) {
        self.pid = pid
        self.processName = processName
        self.isSystemOrProtected = isSystemOrProtected
        self.ports = ports
    }
}

/// Lifecycle state for a Floew-managed Cloudflare Quick Tunnel (`trycloudflare.com`).
public enum QuickTunnelStatus: Equatable, Hashable, Sendable {
    case starting
    case live
    case failed(String)

    public var isLive: Bool {
        if case .live = self { return true }
        return false
    }

    public var isStarting: Bool {
        if case .starting = self { return true }
        return false
    }
}

/// A temporary public HTTPS tunnel spawned via `cloudflared tunnel --url`.
public struct CloudflareQuickTunnel: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let port: Int
    public let scheme: TunnelOriginScheme
    public var publicURL: String?
    public var status: QuickTunnelStatus
    public let startedAt: Date

    public var localTarget: String { "\(scheme.rawValue)://localhost:\(port)" }

    public init(
        id: UUID = UUID(),
        port: Int,
        scheme: TunnelOriginScheme = .http,
        publicURL: String? = nil,
        status: QuickTunnelStatus = .starting,
        startedAt: Date = Date()
    ) {
        self.id = id
        self.port = port
        self.scheme = scheme
        self.publicURL = publicURL
        self.status = status
        self.startedAt = startedAt
    }
}

/// Edge connection summary reported by `cloudflared tunnel list --output json`.
public struct CloudflareTunnelConnection: Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let coloName: String
    public let originIP: String?
    public let isPendingReconnect: Bool

    public init(
        id: String,
        coloName: String,
        originIP: String? = nil,
        isPendingReconnect: Bool = false
    ) {
        self.id = id
        self.coloName = coloName
        self.originIP = originIP
        self.isPendingReconnect = isPendingReconnect
    }
}

/// An authenticated named tunnel from the user's Cloudflare account.
public struct CloudflareNamedTunnel: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let createdAt: String?
    public let connections: [CloudflareTunnelConnection]
    /// `true` when Floew itself is currently running `cloudflared tunnel run <name>`.
    public var isManagedLocally: Bool

    public var isConnected: Bool {
        !connections.isEmpty || isManagedLocally
    }

    public var uniqueColos: [String] {
        var seen: Set<String> = []
        return connections.map(\.coloName).filter { seen.insert($0).inserted }
    }

    public init(
        id: String,
        name: String,
        createdAt: String? = nil,
        connections: [CloudflareTunnelConnection] = [],
        isManagedLocally: Bool = false
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.connections = connections
        self.isManagedLocally = isManagedLocally
    }
}

/// Availability and authentication status of the local `cloudflared` binary.
public struct CloudflaredStatus: Equatable, Sendable {
    public let binaryPath: String?
    public let version: String?
    public let isAuthenticated: Bool

    public var isInstalled: Bool { binaryPath != nil }

    public static let unknown = CloudflaredStatus(binaryPath: nil, version: nil, isAuthenticated: false)

    public init(binaryPath: String?, version: String?, isAuthenticated: Bool) {
        self.binaryPath = binaryPath
        self.version = version
        self.isAuthenticated = isAuthenticated
    }
}

/// Persisted preferences for Settings → Ports & Tunnels.
public struct PortsConfig: Codable, Equatable, Sendable {
    public static let defaultProtectedProcesses: [String] = [
        "Floew",
        "ControlCenter",
        "rapportd",
        "AirPlayXPCHelper",
        "mDNSResponder",
        "sharingd",
        "identityservicesd",
        "loginwindow",
        "WindowServer",
    ]

    /// When `true`, macOS system/protected processes are hidden from the Local Ports list.
    public var hideSystemProcesses: Bool
    /// When `true`, clicking Kill All asks for an inline confirmation before terminating ports.
    public var confirmKillAll: Bool
    /// Process names excluded from Kill All (and optionally hidden when `hideSystemProcesses` is on).
    public var protectedProcessNames: [String]
    /// Default origin protocol (`http` or `https`) when exposing a local port via Quick Tunnel.
    public var defaultTunnelScheme: TunnelOriginScheme
    /// Optional explicit path to `cloudflared`. `nil` or empty auto-detects Homebrew/PATH.
    public var customCloudflaredPath: String?

    public static let `default` = PortsConfig(
        hideSystemProcesses: false,
        confirmKillAll: true,
        protectedProcessNames: defaultProtectedProcesses,
        defaultTunnelScheme: .http,
        customCloudflaredPath: nil
    )

    public init(
        hideSystemProcesses: Bool = false,
        confirmKillAll: Bool = true,
        protectedProcessNames: [String] = PortsConfig.defaultProtectedProcesses,
        defaultTunnelScheme: TunnelOriginScheme = .http,
        customCloudflaredPath: String? = nil
    ) {
        self.hideSystemProcesses = hideSystemProcesses
        self.confirmKillAll = confirmKillAll
        self.protectedProcessNames = protectedProcessNames
        self.defaultTunnelScheme = defaultTunnelScheme
        self.customCloudflaredPath = customCloudflaredPath
    }

    private enum CodingKeys: String, CodingKey {
        case hideSystemProcesses
        case confirmKillAll
        case protectedProcessNames
        case defaultTunnelScheme
        case customCloudflaredPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.hideSystemProcesses = try c.decodeIfPresent(Bool.self, forKey: .hideSystemProcesses) ?? false
        self.confirmKillAll = try c.decodeIfPresent(Bool.self, forKey: .confirmKillAll) ?? true
        self.protectedProcessNames = try c.decodeIfPresent([String].self, forKey: .protectedProcessNames)
            ?? Self.defaultProtectedProcesses
        self.defaultTunnelScheme = try c.decodeIfPresent(TunnelOriginScheme.self, forKey: .defaultTunnelScheme) ?? .http
        self.customCloudflaredPath = try c.decodeIfPresent(String.self, forKey: .customCloudflaredPath)
    }
}
