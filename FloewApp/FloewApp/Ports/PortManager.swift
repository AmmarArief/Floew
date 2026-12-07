import AppKit
import Combine
import FloewCore
import class FloewCore.Cancellable
import Foundation

/// Runtime engine for Floew's Ports & Cloudflare Tunnels feature.
///
/// The manager is entirely on-demand: it never polls. Scans run only when the
/// UI asks for them, subprocesses are bounded by explicit timeouts, and every
/// `cloudflared` child Floew spawns is tracked so `cleanupOnTerminate()` can
/// leave zero orphan processes behind.
@MainActor
final class PortManager: ObservableObject, PortManaging {
    // MARK: - Local ports state

    @Published private(set) var localPorts: [ListeningPort] = []
    @Published private(set) var isScanningPorts = false
    @Published private(set) var killingPIDs: Set<Int32> = []
    @Published private(set) var isKillingAll = false

    // MARK: - Cloudflare state

    @Published private(set) var cloudflaredStatus: CloudflaredStatus = .unknown
    @Published private(set) var quickTunnels: [CloudflareQuickTunnel] = []
    @Published private(set) var namedTunnels: [CloudflareNamedTunnel] = []
    @Published private(set) var isRefreshingCloudflare = false
    @Published private(set) var startingNamedTunnels: Set<String> = []

    // MARK: - Shared feedback

    @Published private(set) var lastError: String?

    private let settingsStore: SettingsStore
    private var settingsToken: Cancellable?
    private var lastProtectedNames: [String]
    private var lastCustomBinaryPath: String?

    private var quickRuntimes: [UUID: QuickTunnelRuntime] = [:]
    private var pendingQuickTunnelPorts: Set<Int> = []
    private var namedProcesses: [String: Process] = [:]
    private var intentionallyStoppedNamedPIDs: Set<Int32> = []

    /// Suppresses duplicate `lsof` / `cloudflared` spawns when reopen or tab-switch
    /// paths request a refresh twice in quick succession. Kept short so an explicit
    /// Refresh tap is never swallowed.
    private var lastLocalScan: Date?
    private var lastCloudflareSurvey: Date?
    private static let localScanCoalescingWindow: TimeInterval = 2
    private static let cloudflareRefreshCoalescingWindow: TimeInterval = 2

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        self.lastProtectedNames = settingsStore.ports.protectedProcessNames
        self.lastCustomBinaryPath = settingsStore.ports.customCloudflaredPath
        self.settingsToken = settingsStore.onChange { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleSettingsChanged()
            }
        }
    }

    private func handleSettingsChanged() {
        let portsConfig = settingsStore.ports
        if portsConfig.protectedProcessNames != lastProtectedNames {
            lastProtectedNames = portsConfig.protectedProcessNames
            reapplyProtectionRules(protectedProcessNames: portsConfig.protectedProcessNames)
        }
        if portsConfig.customCloudflaredPath != lastCustomBinaryPath {
            lastCustomBinaryPath = portsConfig.customCloudflaredPath
            cloudflaredStatus = .unknown
        }
    }

    private func reapplyProtectionRules(protectedProcessNames: [String]) {
        guard !localPorts.isEmpty else { return }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        localPorts = localPorts.map { port in
            let protected = PortParser.isProtected(
                processName: port.processName,
                pid: port.pid,
                protectedProcessNames: protectedProcessNames,
                selfPID: selfPID
            )
            // Also keep matching against compacted name (e.g. "Control Center" -> "ControlCenter").
            let compact = port.processName.replacingOccurrences(of: " ", with: "")
            let compactProtected = compact != port.processName && PortParser.isProtected(
                processName: compact,
                pid: port.pid,
                protectedProcessNames: protectedProcessNames,
                selfPID: selfPID
            )
            return ListeningPort(
                pid: port.pid,
                port: port.port,
                processName: port.processName,
                address: port.address,
                uid: port.uid,
                isSystemOrProtected: protected || compactProtected
            )
        }
    }

    // MARK: - Local ports

    func refreshLocalPorts() async {
        await refreshLocalPorts(force: false)
    }

    func forceRefreshLocalPorts() async {
        await refreshLocalPorts(force: true)
    }

    /// `force` is used after a kill so the list always reflects the new process
    /// table, even when the user just refreshed a moment ago.
    private func refreshLocalPorts(force: Bool) async {
        guard !isScanningPorts else { return }
        // The Ports tab re-runs its refresh on every popover open and tab switch.
        // A scan started moments ago still reflects the same `lsof` snapshot, so
        // serving it avoids launching the process again on a hot reopen path.
        if
            !force,
            let lastLocalScan,
            Date().timeIntervalSince(lastLocalScan) < Self.localScanCoalescingWindow
        {
            return
        }
        isScanningPorts = true
        defer { isScanningPorts = false }

        let config = settingsStore.ports
        let language = settingsStore.language
        let outcome = await Task.detached(priority: .userInitiated) {
            PortsRuntime.scanLocalPorts()
        }.value

        if let launchError = outcome.launchError {
            localPorts = []
            lastError = language.t(
                "Unable to run lsof: \(launchError)",
                id: "Gagal menjalankan lsof: \(launchError)"
            )
            return
        }
        if outcome.timedOut {
            localPorts = []
            lastError = language.t(
                "Port scan timed out after 5 seconds.",
                id: "Pemindaian port timeout setelah 5 detik."
            )
            return
        }
        lastLocalScan = Date()

        let parsed = PortParser.parse(
            lsofOutput: outcome.stdout,
            protectedProcessNames: config.protectedProcessNames
        )
        localPorts = enrichProcessNames(parsed, protectedProcessNames: config.protectedProcessNames)
        lastError = nil
    }

    func killPort(_ port: ListeningPort) async {
        await killProcess(pid: port.pid)
    }

    func killProcess(pid: Int32) async {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard pid > 1, pid != selfPID else { return }
        guard !localPorts.contains(where: { $0.pid == pid && $0.isSystemOrProtected }) else { return }
        guard !killingPIDs.contains(pid) else { return }

        killingPIDs.insert(pid)
        defer { killingPIDs.remove(pid) }
        lastError = nil

        let language = settingsStore.language
        if kill(pid, SIGTERM) != 0 {
            let code = errno
            if code == EPERM {
                lastError = permissionError(language: language)
                return
            }
            if code != ESRCH {
                lastError = language.t(
                    "Unable to stop process \(pid) (errno \(code)).",
                    id: "Gagal menghentikan proses \(pid) (errno \(code))."
                )
                return
            }
        }

        let deadline = Date().addingTimeInterval(PortsRuntime.terminationGracePeriod)
        while Date() < deadline {
            if kill(pid, 0) != 0 { break }
            try? await Task.sleep(nanoseconds: PortsRuntime.killPollInterval)
        }
        if kill(pid, 0) == 0 {
            _ = kill(pid, SIGKILL)
        }

        await refreshLocalPorts(force: true)
    }

    func killAllUnprotected() async {
        guard !isKillingAll else { return }
        isKillingAll = true
        defer { isKillingAll = false }

        lastError = nil
        let language = settingsStore.language
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let pids = Set(
            localPorts
                .filter { !$0.isSystemOrProtected && $0.pid > 1 && $0.pid != selfPID }
                .map(\.pid)
        )
        guard !pids.isEmpty else { return }

        var denied = false
        for pid in pids {
            if kill(pid, SIGTERM) != 0 && errno == EPERM {
                denied = true
            }
        }
        if denied {
            lastError = permissionError(language: language)
        }

        let deadline = Date().addingTimeInterval(PortsRuntime.terminationGracePeriod)
        while Date() < deadline {
            if pids.allSatisfy({ kill($0, 0) != 0 }) { break }
            try? await Task.sleep(nanoseconds: PortsRuntime.killPollInterval)
        }
        for pid in pids where kill(pid, 0) == 0 {
            _ = kill(pid, SIGKILL)
        }

        await refreshLocalPorts(force: true)
    }

    // MARK: - Cloudflare tunnels

    func refreshCloudflare() async {
        await refreshCloudflare(force: false)
    }

    func forceRefreshCloudflare() async {
        await refreshCloudflare(force: true)
    }

    /// `force` bypasses coalescing for an explicit user "Refresh" tap.
    private func refreshCloudflare(force: Bool) async {
        guard !isRefreshingCloudflare else { return }
        // SwiftUI re-runs the Ports card's `.task` on every popover open and every
        // tab switch. Coalesce those near-simultaneous requests into one survey so
        // repeatedly opening the panel never spawns a `cloudflared` subprocess
        // storm; an explicit tap more than a few seconds later still re-surveys.
        if
            !force,
            let lastCloudflareSurvey,
            Date().timeIntervalSince(lastCloudflareSurvey) < Self.cloudflareRefreshCoalescingWindow
        {
            return
        }
        isRefreshingCloudflare = true
        defer { isRefreshingCloudflare = false }

        let config = settingsStore.ports
        let language = settingsStore.language
        let survey = await Task.detached(priority: .userInitiated) {
            PortsRuntime.surveyCloudflared(customPath: config.customCloudflaredPath, includeTunnels: true)
        }.value
        lastCloudflareSurvey = Date()

        cloudflaredStatus = CloudflaredStatus(
            binaryPath: survey.binaryPath,
            version: survey.version,
            isAuthenticated: survey.isAuthenticated
        )

        if survey.binaryPath != nil && survey.isAuthenticated {
            let managedNames = Set(namedProcesses.keys)
            namedTunnels = survey.tunnels.map { tunnel in
                var updated = tunnel
                updated.isManagedLocally = managedNames.contains(tunnel.name)
                return updated
            }
        } else {
            namedTunnels = []
        }

        if survey.listFailed {
            lastError = language.t(
                "Unable to list Cloudflare tunnels.",
                id: "Gagal mengambil daftar tunnel Cloudflare."
            )
        } else {
            lastError = nil
        }
    }

    func startQuickTunnel(port: Int, scheme: TunnelOriginScheme) async {
        guard (1...65535).contains(port) else {
            lastError = settingsStore.language.t(
                "Port must be between 1 and 65535.",
                id: "Port harus antara 1 dan 65535."
            )
            return
        }
        guard quickTunnel(forPort: port) == nil else { return }
        guard !pendingQuickTunnelPorts.contains(port) else { return }
        pendingQuickTunnelPorts.insert(port)
        defer { pendingQuickTunnelPorts.remove(port) }

        lastError = nil
        let language = settingsStore.language
        guard let binary = await ensureCloudflaredBinary() else {
            lastError = missingCloudflaredError(language: language)
            return
        }

        quickTunnels.removeAll { $0.port == port && !$0.status.isLive && !$0.status.isStarting }
        let id = UUID()
        quickTunnels.append(CloudflareQuickTunnel(id: id, port: port, scheme: scheme))
        launchQuickTunnel(id: id, binary: binary, port: port, scheme: scheme, language: language)
    }

    func stopQuickTunnel(id: UUID) {
        if let index = quickTunnels.firstIndex(where: { $0.id == id }) {
            quickTunnels.remove(at: index)
        }
        guard let runtime = quickRuntimes.removeValue(forKey: id) else { return }
        runtime.timeoutTask?.cancel()
        runtime.timeoutTask = nil
        stopReading(runtime)
        PortsRuntime.beginTermination(pid: runtime.process.processIdentifier)
    }

    func startNamedTunnel(name: String) async {
        let tunnelName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tunnelName.isEmpty else { return }
        guard namedProcesses[tunnelName] == nil, !startingNamedTunnels.contains(tunnelName) else { return }

        startingNamedTunnels.insert(tunnelName)
        lastError = nil
        let language = settingsStore.language
        guard let binary = await ensureCloudflaredBinary() else {
            startingNamedTunnels.remove(tunnelName)
            lastError = missingCloudflaredError(language: language)
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["tunnel", "run", tunnelName]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            let pid = finished.processIdentifier
            Task { @MainActor [weak self] in
                self?.handleNamedTunnelExit(name: tunnelName, pid: pid, status: status)
            }
        }

        do {
            try process.run()
        } catch {
            startingNamedTunnels.remove(tunnelName)
            lastError = error.localizedDescription
            return
        }

        namedProcesses[tunnelName] = process
        startingNamedTunnels.remove(tunnelName)
        setManagedLocally(true, for: tunnelName)
    }

    func stopNamedTunnel(name: String) {
        guard let process = namedProcesses.removeValue(forKey: name) else { return }
        let pid = process.processIdentifier
        intentionallyStoppedNamedPIDs.insert(pid)
        setManagedLocally(false, for: name, clearConnections: true)
        PortsRuntime.beginTermination(pid: pid)
    }

    func cleanupOnTerminate() {
        for (_, runtime) in quickRuntimes {
            runtime.timeoutTask?.cancel()
            runtime.timeoutTask = nil
            stopReading(runtime)
            _ = kill(runtime.process.processIdentifier, SIGTERM)
        }
        let namedPIDs = namedProcesses.values.map(\.processIdentifier)
        for pid in namedPIDs {
            _ = kill(pid, SIGTERM)
        }

        let allPIDs = quickRuntimes.values.map(\.process.processIdentifier) + namedPIDs
        let deadline = Date().addingTimeInterval(0.5)
        while Date() < deadline && allPIDs.contains(where: { kill($0, 0) == 0 }) {
            Thread.sleep(forTimeInterval: 0.02)
        }
        for pid in allPIDs where kill(pid, 0) == 0 {
            _ = kill(pid, SIGKILL)
        }

        quickRuntimes.removeAll()
        namedProcesses.removeAll()
        intentionallyStoppedNamedPIDs.removeAll()
        quickTunnels.removeAll()
        for index in namedTunnels.indices {
            namedTunnels[index].isManagedLocally = false
        }
    }

    func clearError() {
        lastError = nil
    }

    // MARK: - Local process enrichment

    /// `lsof` truncates process names to nine characters. Replace them with the
    /// running app's localized name (when it has one) and recompute protection
    /// against the full name.
    private func enrichProcessNames(
        _ ports: [ListeningPort],
        protectedProcessNames: [String]
    ) -> [ListeningPort] {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var names: [Int32: String] = [:]
        for port in ports where names[port.pid] == nil {
            guard
                let app = NSRunningApplication(processIdentifier: port.pid),
                let name = app.localizedName,
                !name.isEmpty
            else { continue }
            names[port.pid] = name
        }

        return ports.map { port in
            guard let fullName = names[port.pid], fullName != port.processName else { return port }
            return ListeningPort(
                pid: port.pid,
                port: port.port,
                processName: fullName,
                address: port.address,
                uid: port.uid,
                isSystemOrProtected: port.isSystemOrProtected || PortParser.isProtected(
                    processName: fullName,
                    pid: port.pid,
                    protectedProcessNames: protectedProcessNames,
                    selfPID: selfPID
                )
            )
        }
    }

    // MARK: - Quick Tunnel lifecycle

    private func launchQuickTunnel(
        id: UUID,
        binary: String,
        port: Int,
        scheme: TunnelOriginScheme,
        language: AppLanguage
    ) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = [
            "tunnel",
            "--url",
            "\(scheme.rawValue)://localhost:\(port)",
            "--no-autoupdate",
        ]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        let runtime = QuickTunnelRuntime(process: process, stdoutPipe: stdoutPipe, stderrPipe: stderrPipe)

        let readHandler: @Sendable (FileHandle) -> Void = { [weak self, buffer = runtime.buffer] handle in
            let data = handle.availableData
            if data.isEmpty {
                // Prevent 100% CPU busy-loop when the pipe reaches EOF on macOS.
                handle.readabilityHandler = nil
                return
            }
            guard let url = buffer.appendAndFindURL(data) else { return }
            Task { @MainActor [weak self] in
                self?.markQuickTunnelLive(id: id, url: url)
            }
        }
        stdoutPipe.fileHandleForReading.readabilityHandler = readHandler
        stderrPipe.fileHandleForReading.readabilityHandler = readHandler
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            Task { @MainActor [weak self] in
                self?.handleQuickTunnelExit(id: id, status: status, language: language)
            }
        }

        quickRuntimes[id] = runtime
        do {
            try process.run()
        } catch {
            quickRuntimes[id] = nil
            stopReading(runtime)
            markQuickTunnelFailed(id: id, message: error.localizedDescription)
            lastError = error.localizedDescription
            return
        }
        stdoutPipe.fileHandleForWriting.closeFile()
        stderrPipe.fileHandleForWriting.closeFile()

        runtime.timeoutTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(PortsRuntime.quickTunnelStartupTimeout * 1_000_000_000)
            )
            guard !Task.isCancelled else { return }
            self?.failQuickTunnelStartupIfNeeded(id: id, language: language)
        }
    }

    private func markQuickTunnelLive(id: UUID, url: String) {
        guard let index = quickTunnels.firstIndex(where: { $0.id == id }) else { return }
        guard quickTunnels[index].status.isStarting || quickTunnels[index].status.isLive else { return }
        quickTunnels[index].publicURL = url
        quickTunnels[index].status = .live
        quickRuntimes[id]?.timeoutTask?.cancel()
    }

    private func markQuickTunnelFailed(id: UUID, message: String) {
        guard let index = quickTunnels.firstIndex(where: { $0.id == id }) else { return }
        guard quickTunnels[index].status.isStarting || quickTunnels[index].status.isLive else { return }
        quickTunnels[index].status = .failed(message)
    }

    private func failQuickTunnelStartupIfNeeded(id: UUID, language: AppLanguage) {
        guard let index = quickTunnels.firstIndex(where: { $0.id == id }) else { return }
        guard quickTunnels[index].status.isStarting else { return }

        if let runtime = quickRuntimes.removeValue(forKey: id) {
            runtime.timeoutTask = nil
            stopReading(runtime)
            PortsRuntime.beginTermination(pid: runtime.process.processIdentifier)
        }
        quickTunnels[index].status = .failed(
            language.t(
                "Cloudflare tunnel did not start within 20 seconds.",
                id: "Tunnel Cloudflare tidak aktif dalam 20 detik."
            )
        )
    }

    private func handleQuickTunnelExit(id: UUID, status: Int32, language: AppLanguage) {
        if let runtime = quickRuntimes.removeValue(forKey: id) {
            runtime.timeoutTask?.cancel()
            runtime.timeoutTask = nil
            stopReading(runtime)
        }
        guard let index = quickTunnels.firstIndex(where: { $0.id == id }) else { return }
        guard quickTunnels[index].status.isStarting || quickTunnels[index].status.isLive else { return }
        quickTunnels[index].status = .failed(
            language.t(
                "cloudflared exited unexpectedly (code \(status)).",
                id: "cloudflared berhenti tak terduga (kode \(status))."
            )
        )
    }

    private func stopReading(_ runtime: QuickTunnelRuntime) {
        runtime.stdoutPipe.fileHandleForReading.readabilityHandler = nil
        runtime.stderrPipe.fileHandleForReading.readabilityHandler = nil
    }

    // MARK: - Named tunnel lifecycle

    private func handleNamedTunnelExit(name: String, pid: Int32, status: Int32) {
        let wasStoppedIntentionally = intentionallyStoppedNamedPIDs.remove(pid) != nil
        if namedProcesses[name]?.processIdentifier == pid {
            namedProcesses.removeValue(forKey: name)
            startingNamedTunnels.remove(name)
            setManagedLocally(false, for: name, clearConnections: true)
        }
        guard !wasStoppedIntentionally else { return }
        if status != 0 {
            lastError = settingsStore.language.t(
                "cloudflared tunnel \(name) exited unexpectedly (code \(status)).",
                id: "Tunnel cloudflared \(name) berhenti tak terduga (kode \(status))."
            )
        }
    }

    private func setManagedLocally(_ managed: Bool, for name: String, clearConnections: Bool = false) {
        guard let index = namedTunnels.firstIndex(where: { $0.name == name }) else { return }
        if clearConnections && !namedTunnels[index].connections.isEmpty {
            let existing = namedTunnels[index]
            namedTunnels[index] = CloudflareNamedTunnel(
                id: existing.id,
                name: existing.name,
                createdAt: existing.createdAt,
                connections: [],
                isManagedLocally: managed
            )
        } else if namedTunnels[index].isManagedLocally != managed {
            namedTunnels[index].isManagedLocally = managed
        }
    }

    // MARK: - Binary resolution

    private func ensureCloudflaredBinary() async -> String? {
        let customPath = settingsStore.ports.customCloudflaredPath
        if
            customPath == lastCustomBinaryPath,
            let path = cloudflaredStatus.binaryPath,
            PortsRuntime.isExecutableRegularFile(atPath: path)
        {
            return path
        }
        lastCustomBinaryPath = customPath
        let survey = await Task.detached(priority: .userInitiated) {
            PortsRuntime.surveyCloudflared(customPath: customPath, includeTunnels: false)
        }.value
        cloudflaredStatus = CloudflaredStatus(
            binaryPath: survey.binaryPath,
            version: survey.version,
            isAuthenticated: survey.isAuthenticated
        )
        return survey.binaryPath
    }

    private func missingCloudflaredError(language: AppLanguage) -> String {
        language.t(
            "cloudflared is not installed. Install it with `brew install cloudflared`.",
            id: "cloudflared belum terpasang. Pasang dengan `brew install cloudflared`."
        )
    }

    private func permissionError(language: AppLanguage) -> String {
        language.t(
            "Permission denied. This process belongs to another user.",
            id: "Izin ditolak. Proses ini milik pengguna lain."
        )
    }
}

// MARK: - Child process runtime

private final class QuickTunnelRuntime {
    let process: Process
    let stdoutPipe: Pipe
    let stderrPipe: Pipe
    let buffer = TunnelLogBuffer()
    var timeoutTask: Task<Void, Never>?

    init(process: Process, stdoutPipe: Pipe, stderrPipe: Pipe) {
        self.process = process
        self.stdoutPipe = stdoutPipe
        self.stderrPipe = stderrPipe
    }
}

/// Thread-safe rolling buffer for `cloudflared` output. A URL can straddle two
/// readability chunks, so matching runs over the accumulated tail.
nonisolated private final class TunnelLogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private var lastURL: String?

    func appendAndFindURL(_ data: Data) -> String? {
        lock.lock()
        defer { lock.unlock() }
        // Once the tunnel URL is captured, stop scanning ongoing traffic logs.
        guard lastURL == nil else { return nil }

        let chunk = String(decoding: data, as: UTF8.self)
        text += chunk
        if text.count > 16_384 {
            text = String(text.suffix(16_384))
        }
        guard let url = CloudflareTunnelParser.extractQuickTunnelURL(from: text) else {
            return nil
        }
        lastURL = url
        text = ""
        return url
    }
}

nonisolated private final class PortsOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func text() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

nonisolated private struct PortsProcessOutcome {
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool
    let launchError: String?
}

nonisolated private struct CloudflaredSurvey {
    let binaryPath: String?
    let version: String?
    let isAuthenticated: Bool
    let tunnels: [CloudflareNamedTunnel]
    let listFailed: Bool
}

nonisolated private enum PortsRuntime {
    static let lsofPath = "/usr/sbin/lsof"
    static let lsofArguments = ["-iTCP", "-sTCP:LISTEN", "-P", "-n", "-F", "pcnTu"]
    static let lsofTimeout: TimeInterval = 5
    static let versionTimeout: TimeInterval = 5
    static let tunnelListTimeout: TimeInterval = 10
    static let quickTunnelStartupTimeout: TimeInterval = 20
    static let terminationGracePeriod: TimeInterval = 1.2
    static let killPollInterval: UInt64 = 150_000_000

    static func scanLocalPorts() -> PortsProcessOutcome {
        run(
            executable: lsofPath,
            arguments: lsofArguments,
            timeout: lsofTimeout
        )
    }

    static func surveyCloudflared(customPath: String?, includeTunnels: Bool) -> CloudflaredSurvey {
        guard let binary = resolveCloudflared(customPath: customPath) else {
            return CloudflaredSurvey(
                binaryPath: nil,
                version: nil,
                isAuthenticated: false,
                tunnels: [],
                listFailed: false
            )
        }

        let versionOutcome = run(executable: binary, arguments: ["--version"], timeout: versionTimeout)
        let version = CloudflareTunnelParser.parseVersion(
            versionOutcome.stdout + "\n" + versionOutcome.stderr
        )
        let authenticated = FileManager.default.fileExists(
            atPath: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".cloudflared/cert.pem").path
        )

        var tunnels: [CloudflareNamedTunnel] = []
        var listFailed = false
        if includeTunnels && authenticated {
            let listOutcome = run(
                executable: binary,
                arguments: ["tunnel", "list", "--output", "json"],
                timeout: tunnelListTimeout
            )
            if listOutcome.launchError != nil || listOutcome.timedOut || listOutcome.exitCode != 0 {
                listFailed = true
            }
            tunnels = CloudflareTunnelParser.parseTunnelList(listOutcome.stdout)
        }

        return CloudflaredSurvey(
            binaryPath: binary,
            version: version,
            isAuthenticated: authenticated,
            tunnels: tunnels,
            listFailed: listFailed
        )
    }

    static func isExecutableRegularFile(atPath path: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    static func resolveCloudflared(customPath: String?) -> String? {
        if
            let custom = customPath?.trimmingCharacters(in: .whitespacesAndNewlines),
            !custom.isEmpty,
            isExecutableRegularFile(atPath: custom)
        {
            return custom
        }
        for candidate in CloudflareTunnelParser.defaultBinaryPaths
        where isExecutableRegularFile(atPath: candidate) {
            return candidate
        }
        let which = run(executable: "/usr/bin/which", arguments: ["cloudflared"], timeout: 2)
        let path = which.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !path.isEmpty, isExecutableRegularFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Sends `SIGTERM` right away and escalates to `SIGKILL` from a background
    /// task after a one-second grace period, so no main-thread blocking occurs.
    static func beginTermination(pid: Int32) {
        guard pid > 1 else { return }
        _ = kill(pid, SIGTERM)
        Task.detached(priority: .utility) {
            let deadline = Date().addingTimeInterval(1.0)
            while kill(pid, 0) == 0 && Date() < deadline {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            if kill(pid, 0) == 0 {
                _ = kill(pid, SIGKILL)
            }
        }
    }

    static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> PortsProcessOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return PortsProcessOutcome(
                exitCode: -1,
                stdout: "",
                stderr: "",
                timedOut: false,
                launchError: error.localizedDescription
            )
        }
        stdoutPipe.fileHandleForWriting.closeFile()
        stderrPipe.fileHandleForWriting.closeFile()

        let stdoutCollector = PortsOutputCollector()
        let stderrCollector = PortsOutputCollector()
        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInitiated)
        group.enter()
        queue.async {
            stdoutCollector.append(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        queue.async {
            stderrCollector.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        var timedOut = false
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            timedOut = true
            process.terminate()
            let graceDeadline = Date().addingTimeInterval(0.25)
            while process.isRunning && Date() < graceDeadline {
                Thread.sleep(forTimeInterval: 0.02)
            }
            if process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        _ = group.wait(timeout: .now() + 1)

        return PortsProcessOutcome(
            exitCode: process.terminationStatus,
            stdout: stdoutCollector.text(),
            stderr: stderrCollector.text(),
            timedOut: timedOut,
            launchError: nil
        )
    }
}
