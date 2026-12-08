import Foundation

/// One row of the `ps` process table, before Radar classification.
public struct RadarRawProcess: Equatable, Hashable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let executable: String
    public let arguments: String

    public init(
        pid: Int32,
        parentPID: Int32,
        cpuPercent: Double,
        memoryBytes: UInt64,
        executable: String,
        arguments: String
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.executable = executable
        self.arguments = arguments
    }

    public var commandLine: String {
        arguments.isEmpty ? executable : executable + " " + arguments
    }
}

/// Git repository root + branch resolved from a process working directory.
public struct RadarGitContext: Equatable, Sendable {
    public let root: String
    public let branch: String?

    public init(root: String, branch: String?) {
        self.root = root
        self.branch = branch
    }
}

/// Pure parsers for Radar's Agents & Builds pipeline: `ps`, `lsof -Fn`,
/// Herdr `hc ls --json`, `.git/HEAD`, plus status/sort helpers.
///
/// Every function is deterministic and Foundation-only so the whole process
/// table can be tested without spawning a subprocess.
public enum RadarProcessParser {
    // MARK: - Process table

    /// Parses `ps -axo pid=,ppid=,pcpu=,rss=,comm=` rows and merges the
    /// matching `ps -axo pid=,args=` rows supplied in `argsOutput`.
    ///
    /// `rss` arrives in kilobytes, so `memoryBytes` is already converted.
    public static func parseProcessTable(psOutput: String, argsOutput: String?) -> [RadarRawProcess] {
        let argumentsByPID = parseArguments(argsOutput ?? "")
        var byPID: [Int32: RadarRawProcess] = [:]

        for line in psOutput.split(separator: "\n", omittingEmptySubsequences: true) {
            let fields = line.split(maxSplits: 4, whereSeparator: \.isWhitespace)
            guard fields.count == 5 else { continue }
            guard let pid = Int32(fields[0]), pid > 0 else { continue }
            let ppid = Int32(fields[1]) ?? 0
            let cpu = Double(fields[2]) ?? 0
            let rssKilobytes = UInt64(fields[3]) ?? 0
            let executable = String(fields[4]).trimmingCharacters(in: .whitespaces)
            guard !executable.isEmpty else { continue }

            let mergedArguments = argumentsByPID[pid].flatMap { $0.isEmpty ? nil : $0 } ?? executable
            byPID[pid] = RadarRawProcess(
                pid: pid,
                parentPID: ppid,
                cpuPercent: cpu,
                memoryBytes: rssKilobytes * 1024,
                executable: executable,
                arguments: mergedArguments
            )
        }

        return byPID.values.sorted { $0.pid < $1.pid }
    }

    /// Parses `ps -axo pid=,args=` into `pid -> full argument string`.
    public static func parseArguments(_ output: String) -> [Int32: String] {
        var argumentsByPID: [Int32: String] = [:]
        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let fields = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let pid = Int32(fields[0]) else { continue }
            let rest = fields.count > 1
                ? String(fields[1]).trimmingCharacters(in: .whitespaces)
                : ""
            argumentsByPID[pid] = rest
        }
        return argumentsByPID
    }

    // MARK: - Classification

    public static func classify(
        _ process: RadarRawProcess,
        customPatterns: [String] = []
    ) -> RadarAgentKind? {
        classify(
            executable: process.executable,
            arguments: process.arguments,
            customPatterns: customPatterns
        )
    }

    /// Maps an executable and its arguments to an agent or build kind.
    public static func classify(
        executable: String,
        arguments: String,
        customPatterns: [String] = []
    ) -> RadarAgentKind? {
        let trimmedExecutable = executable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExecutable.isEmpty else { return nil }

        let basename = (trimmedExecutable as NSString).lastPathComponent.lowercased()
        let lowerExecutable = trimmedExecutable.lowercased()
        let lowerArguments = arguments.lowercased()

        // Floew's own watcher shells must never look like an agent session.
        if lowerExecutable.contains("omp-watch") || lowerArguments.contains("omp-watch") {
            return nil
        }
        if shellNames.contains(basename) { return nil }

        // Claude.app ships desktop helpers named `Claude`; only the CLI counts.
        if basename == "claude" && lowerExecutable.contains(".app/contents/") {
            return nil
        }

        if let agent = agentExecutables[basename] {
            return agent
        }
        if let build = buildExecutables[basename] {
            return build
        }

        if runtimeExecutables.contains(basename) {
            for token in arguments.split(whereSeparator: \.isWhitespace) {
                let name = ((String(token) as NSString).lastPathComponent as NSString)
                    .deletingPathExtension
                    .lowercased()
                if let build = buildExecutables[name] {
                    return build
                }
            }
        }

        let combined = lowerExecutable + " " + lowerArguments
        for pattern in customPatterns {
            let needle = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !needle.isEmpty, combined.contains(needle) else { continue }
            return .custom
        }
        return nil
    }

    // MARK: - Working directories

    /// Parses `/usr/sbin/lsof -a -d cwd -Fn -p <pids>` into `pid -> cwd`.
    public static func parseWorkingDirectories(lsofOutput: String) -> [Int32: String] {
        var directories: [Int32: String] = [:]
        var currentPID: Int32?
        var expectsCwdPath = false

        for line in lsofOutput.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("p") {
                currentPID = Int32(line.dropFirst())
                expectsCwdPath = false
            } else if line.hasPrefix("f") {
                expectsCwdPath = line.dropFirst() == "cwd"
            } else if line.hasPrefix("n"), expectsCwdPath, let pid = currentPID {
                let path = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if !path.isEmpty {
                    directories[pid] = path
                }
                expectsCwdPath = false
            }
        }
        return directories
    }

    // MARK: - Herdr snapshots

    /// Parses `hc ls --json` sessions, tolerating wrapper objects such as
    /// `{"ok": true, "sessions": [...]}` and collapsing duplicate addresses.
    public static func parseHerdrSessions(json: String) -> [HerdrSessionSnapshot] {
        guard
            let data = json.data(using: .utf8),
            let root = try? JSONSerialization.jsonObject(with: data)
        else {
            return []
        }

        var records: [[String: Any]] = []
        collectSessionRecords(from: root, depth: 0, into: &records)

        var seenAddresses = Set<String>()
        var sessions: [HerdrSessionSnapshot] = []
        for record in records {
            guard let address = string(record["address"]), !address.isEmpty else { continue }
            guard seenAddresses.insert(address).inserted else { continue }
            let location = string(record["where"])
            sessions.append(
                HerdrSessionSnapshot(
                    address: address,
                    agent: string(record["agent"]),
                    cwd: string(record["cwd"]) ?? "",
                    status: string(record["status"])?.lowercased(),
                    whereLocation: location,
                    tabName: parseTabName(location)
                )
            )
        }
        return sessions
    }

    // MARK: - Status & assembly

    /// Build kinds always build. Herdr's live state is authoritative when it
    /// reports one: idle-ish states stay idle even under CPU blips. Without an
    /// authoritative state the CPU heuristic only marks agents above 5% as
    /// active, so idle Node/Electron GC and heartbeat blips (1-4%) don't flap.
    public static func resolveStatus(
        kind: RadarAgentKind,
        cpuPercent: Double,
        herdrStatus: String?
    ) -> RadarAgentStatus {
        if kind.isBuild { return .building }

        if let raw = herdrStatus?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !raw.isEmpty {
            switch raw {
            case "working", "running", "busy": return .working
            case "idle", "waiting", "ready", "done": return .idle
            default: break
            }
        }

        if cpuPercent >= 5.0 { return .active }
        return .idle
    }

    /// Joins the parsed process table with cwd + Herdr metadata and returns
    /// only classified agents/builds, sorted for display.
    public static func buildAgents(
        processes: [RadarRawProcess],
        workingDirectories: [Int32: String],
        herdrSessions: [HerdrSessionSnapshot],
        selfPID: Int32,
        customPatterns: [String] = []
    ) -> [RadarAgentEntry] {
        var remainingSessions = herdrSessions
        var entries: [RadarAgentEntry] = []

        for process in processes {
            guard process.pid > 1, process.pid != selfPID else { continue }
            guard let kind = classify(process, customPatterns: customPatterns) else { continue }

            let workingDirectory = workingDirectories[process.pid]
            let session = matchSession(
                kind: kind,
                workingDirectory: workingDirectory,
                sessions: &remainingSessions
            )

            let name = kind == .custom
                ? (process.executable as NSString).lastPathComponent
                : kind.displayName
            entries.append(
                RadarAgentEntry(
                    pid: process.pid,
                    name: name,
                    kind: kind,
                    status: resolveStatus(
                        kind: kind,
                        cpuPercent: process.cpuPercent,
                        herdrStatus: session?.status
                    ),
                    cpuPercent: process.cpuPercent,
                    memoryBytes: process.memoryBytes,
                    workingDirectory: workingDirectory,
                    herdrTerminalAddress: session?.address,
                    herdrTabName: session?.tabName
                )
            )
        }

        return sortAgents(entries)
    }

    // MARK: - Git metadata

    /// Parses the first line of a `.git/HEAD` file into a branch name, or a
    /// short SHA when the repository is in detached-HEAD state.
    public static func parseGitHEAD(_ contents: String) -> String? {
        let trimmed = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("ref:") {
            var ref = trimmed.dropFirst(4).trimmingCharacters(in: .whitespaces)
            if ref.hasPrefix("refs/heads/") {
                ref.removeFirst("refs/heads/".count)
            }
            return ref.isEmpty ? nil : ref
        }

        let hex = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        guard trimmed.count >= 7, trimmed.unicodeScalars.allSatisfy({ hex.contains($0) }) else {
            return nil
        }
        return String(trimmed.prefix(7))
    }

    /// Walks up from `directory` looking for `.git` (a folder, or a worktree
    /// `gitdir:` pointer file) and reads its HEAD. Pure file reads, no `git`.
    public static func resolveGitContext(
        startingAt directory: String,
        fileManager: FileManager = .default
    ) -> RadarGitContext? {
        var current = URL(fileURLWithPath: normalizedPath(directory))
        while current.path != "/" && !current.path.isEmpty {
            let dotGit = current.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                let headURL: URL?
                if isDirectory.boolValue {
                    headURL = dotGit.appendingPathComponent("HEAD")
                } else {
                    headURL = worktreeHeadURL(
                        pointerFile: dotGit,
                        repositoryRoot: current,
                        fileManager: fileManager
                    )
                }
                let contents = headURL.flatMap {
                    try? String(contentsOf: $0, encoding: .utf8)
                }
                return RadarGitContext(
                    root: current.path,
                    branch: contents.flatMap(parseGitHEAD)
                )
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    public static func resolveBranch(
        startingAt directory: String,
        fileManager: FileManager = .default
    ) -> String? {
        resolveGitContext(startingAt: directory, fileManager: fileManager)?.branch
    }

    // MARK: - Formatting & sorting

    public static func formatBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if bytes < 1024 { return "\(bytes) B" }
        if value >= 1_073_741_824 { return String(format: "%.1f GB", value / 1_073_741_824) }
        if value >= 1_048_576 { return String(format: "%.1f MB", value / 1_048_576) }
        return String(format: "%.1f KB", value / 1024)
    }

    public static func formatCPUPercent(_ cpuPercent: Double) -> String {
        String(format: "%.1f%%", cpuPercent)
    }

    /// Busy processes first (working/building/active), then highest CPU, then
    /// display name so the order stays stable between scans.
    public static func sortAgents(_ agents: [RadarAgentEntry]) -> [RadarAgentEntry] {
        agents.sorted { lhs, rhs in
            let lhsBusy = lhs.status.isBusy ? 0 : 1
            let rhsBusy = rhs.status.isBusy ? 0 : 1
            if lhsBusy != rhsBusy { return lhsBusy < rhsBusy }
            if lhs.cpuPercent != rhs.cpuPercent { return lhs.cpuPercent > rhs.cpuPercent }
            let comparison = lhs.name.caseInsensitiveCompare(rhs.name)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.pid < rhs.pid
        }
    }

    // MARK: - Matching internals

    private static func matchSession(
        kind: RadarAgentKind,
        workingDirectory: String?,
        sessions: inout [HerdrSessionSnapshot]
    ) -> HerdrSessionSnapshot? {
        if let workingDirectory {
            let normalizedDirectory = normalizedPath(workingDirectory)
            // Prefer a pane that both lives in the directory and runs the same
            // agent; a plain shell tab in the same cwd is only the fallback.
            if let index = sessions.firstIndex(where: { session in
                !session.cwd.isEmpty
                    && normalizedPath(session.cwd) == normalizedDirectory
                    && herdrAgentKind(for: session.agent) == kind
            }) {
                return sessions.remove(at: index)
            }
            if let index = sessions.firstIndex(where: {
                !$0.cwd.isEmpty && normalizedPath($0.cwd) == normalizedDirectory
            }) {
                return sessions.remove(at: index)
            }
        }

        guard !kind.isBuild else { return nil }
        guard let index = sessions.firstIndex(where: {
            herdrAgentKind(for: $0.agent) == kind
        }) else {
            return nil
        }
        return sessions.remove(at: index)
    }

    /// Maps Herdr's pane agent labels (which may use product names such as
    /// `antigravity`) onto Radar's agent kinds.
    private static func herdrAgentKind(for agent: String?) -> RadarAgentKind? {
        let token = (agent ?? "")
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        switch token {
        case "omp":                            return .omp
        case "claude", "claudecode":           return .claude
        case "agy", "antigravity":             return .agy
        case "commandcode":                    return .commandCode
        case "codex":                          return .codex
        case "gemini", "geminicli":            return .gemini
        case "opencode":                       return .openCode
        default:                               return nil
        }
    }

    // MARK: - Parsing internals

    private static let shellNames: Set<String> = [
        "zsh", "sh", "bash", "fish", "dash", "csh", "tcsh", "ksh", "login",
    ]

    private static let runtimeExecutables: Set<String> = [
        "node", "bun", "deno", "npm", "pnpm", "yarn",
    ]

    private static let agentExecutables: [String: RadarAgentKind] = [
        "omp": .omp,
        "claude": .claude,
        "agy": .agy,
        "commandcode": .commandCode,
        "command-code": .commandCode,
        "codex": .codex,
        "gemini": .gemini,
        "opencode": .openCode,
    ]

    private static let buildExecutables: [String: RadarAgentKind] = [
        "cargo": .cargo,
        "rustc": .cargo,
        "swift-frontend": .swiftBuild,
        "swift-build": .swiftBuild,
        "swiftc": .swiftBuild,
        "xcodebuild": .xcodebuild,
        "vite": .nodeBuild,
        "next-server": .nodeBuild,
        "webpack": .nodeBuild,
        "turbo": .nodeBuild,
        "tsc": .nodeBuild,
        "esbuild": .nodeBuild,
    ]

    private static func parseTabName(_ location: String?) -> String? {
        guard let location else { return nil }
        let components = location
            .split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return components.last
    }

    private static func normalizedPath(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        var normalized = URL(fileURLWithPath: expanded).standardizedFileURL.path
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    private static func worktreeHeadURL(
        pointerFile: URL,
        repositoryRoot: URL,
        fileManager: FileManager
    ) -> URL? {
        guard
            let contents = try? String(contentsOf: pointerFile, encoding: .utf8),
            let pointer = parseGitDirPointer(contents)
        else {
            return nil
        }
        let gitDirectory = URL(fileURLWithPath: pointer, relativeTo: repositoryRoot)
            .standardizedFileURL
        var isDirectory: ObjCBool = false
        guard
            fileManager.fileExists(atPath: gitDirectory.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            return nil
        }
        return gitDirectory.appendingPathComponent("HEAD")
    }

    private static func parseGitDirPointer(_ contents: String) -> String? {
        let trimmed = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("gitdir:") else { return nil }
        let path = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        return path.isEmpty ? nil : path
    }

    private static func collectSessionRecords(
        from value: Any,
        depth: Int,
        into records: inout [[String: Any]]
    ) {
        guard depth < 4 else { return }
        if let array = value as? [Any] {
            let dictionaries = array.compactMap { $0 as? [String: Any] }
            if dictionaries.contains(where: { string($0["address"]) != nil }) {
                records.append(contentsOf: dictionaries.filter { string($0["address"]) != nil })
                return
            }
            for item in array {
                collectSessionRecords(from: item, depth: depth + 1, into: &records)
            }
        } else if let dictionary = value as? [String: Any] {
            if string(dictionary["address"]) != nil {
                records.append(dictionary)
                return
            }
            for key in dictionary.keys.sorted() {
                if let nested = dictionary[key] {
                    collectSessionRecords(from: nested, depth: depth + 1, into: &records)
                }
            }
        }
    }

    private static func string(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }
}
