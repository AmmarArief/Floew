import Combine
import Foundation
import FloewCore

/// Observable state contract shared between the Ports & Cloudflare Tunnels engine
/// (`PortManager`) and Floew's Popover + Settings UI views.
@MainActor
protocol PortManaging: ObservableObject {
    // MARK: - Local Ports state
    var localPorts: [ListeningPort] { get }
    var isScanningPorts: Bool { get }
    var killingPIDs: Set<Int32> { get }
    var isKillingAll: Bool { get }

    // MARK: - Cloudflare Tunnels state
    var cloudflaredStatus: CloudflaredStatus { get }
    var quickTunnels: [CloudflareQuickTunnel] { get }
    var namedTunnels: [CloudflareNamedTunnel] { get }
    var isRefreshingCloudflare: Bool { get }
    var startingNamedTunnels: Set<String> { get }

    // MARK: - Shared feedback
    var lastError: String? { get }

    // MARK: - Actions
    func refreshLocalPorts() async
    /// Explicit user-initiated refresh: skips the engine's automatic-refresh
    /// coalescing so a Refresh control always issues a real scan/survey.
    func forceRefreshLocalPorts() async
    func killPort(_ port: ListeningPort) async
    func killProcess(pid: Int32) async
    func killAllUnprotected() async

    func refreshCloudflare() async
    func forceRefreshCloudflare() async
    func startQuickTunnel(port: Int, scheme: TunnelOriginScheme) async
    func stopQuickTunnel(id: UUID)
    func startNamedTunnel(name: String) async
    func stopNamedTunnel(name: String)

    func clearError()
}

extension PortManaging {
    /// Total active Cloudflare tunnels managed or connected right now.
    var activeTunnelCount: Int {
        let liveQuick = quickTunnels.filter { $0.status.isLive || $0.status.isStarting }.count
        let localNamed = namedTunnels.filter(\.isManagedLocally).count
        return liveQuick + localNamed
    }

    /// Returns the active or starting Quick Tunnel bound to `port`, if any.
    func quickTunnel(forPort port: Int) -> CloudflareQuickTunnel? {
        quickTunnels.first { $0.port == port && ($0.status.isLive || $0.status.isStarting) }
    }
}
