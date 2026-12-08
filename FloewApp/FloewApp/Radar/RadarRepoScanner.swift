import AppKit
import FloewCore
import Foundation

/// Discovers local Git projects and reclaimable developer caches, and opens
/// them through the user's preferred terminal/editor.
///
/// All Git probes are bounded (≤ 6 concurrent, 4 s timeout each), every cache
/// deletion goes through the Trash, and only known cache directory names may be
/// trashed.
final class RadarRepoScanner {

    enum ScannerError: LocalizedError {
        case unsafeCachePath(String)
        case missingDirectory(String)

        var errorDescription: String? {
            switch self {
            case .unsafeCachePath(let name):
                return "Refused to trash \"\(name)\": not a known cache directory."
            case .missingDirectory(let path):
                return "Directory no longer exists: \(path)"
            }
        }
    }

    nonisolated private static let gitBinary = "/usr/bin/git"
    nonisolated private static let probeTimeout: TimeInterval = 4
    nonisolated private static let maxConcurrentProbes = 6
    nonisolated private static let maxConcurrentSizing = 4
    nonisolated private static let maximumEnumeratedEntries = 1_000_000
    nonisolated private static let derivedDataMinimumSize: UInt64 = 50 * 1_048_576
    nonisolated private static let skippedDirectoryNames: Set<String> = [
        "node_modules", "target", ".build", "DerivedData", ".worktrees"
    ]
    nonisolated private static let cacheDirectoryNames: Set<String> = [
        "target", ".build", "node_modules", "DerivedData"
    ]

    // MARK: - Repositories

    /// Discovers `.git` directories up to depth 3 under each root and probes
    /// branch, dirty count, worktree count and origin remote for every repo.
    nonisolated func scanRepos(roots: [String]) async -> [RadarRepoEntry] {
        let paths = await Task.detached(priority: .utility) {
            Self.discoverRepoPaths(roots: roots, maxDepth: 3)
        }.value
        guard !paths.isEmpty else { return [] }

        let entries = await withTaskGroup(of: RadarRepoEntry?.self) { group -> [RadarRepoEntry] in
            var results: [RadarRepoEntry] = []
            var next = 0

            while next < min(Self.maxConcurrentProbes, paths.count) {
                let path = paths[next]
                group.addTask { await Self.probeRepo(path: path) }
                next += 1
            }

            while let entry = await group.next() {
                if let entry {
                    results.append(entry)
                }
                if next < paths.count {
                    let path = paths[next]
                    group.addTask { await Self.probeRepo(path: path) }
                    next += 1
                }
            }
            return results
        }

        return RadarGitParser.sortedRepos(entries)
    }

    nonisolated private static func discoverRepoPaths(roots: [String], maxDepth: Int) -> [String] {
        var queue: [(path: String, depth: Int)] = roots.map {
            (Self.canonicalPath($0), 0)
        }
        var seen = Set<String>()
        var repos: [String] = []

        while !queue.isEmpty {
            let (directory, depth) = queue.removeFirst()
            guard !seen.contains(directory) else { continue }
            seen.insert(directory)

            let fileManager = FileManager.default
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: directory, isDirectory: &isDirectory),
                  isDirectory.boolValue
            else { continue }

            if fileManager.fileExists(atPath: (directory as NSString).appendingPathComponent(".git")) {
                repos.append(directory)
                continue
            }
            guard depth < maxDepth else { continue }

            guard let children = try? fileManager.contentsOfDirectory(
                at: URL(fileURLWithPath: directory, isDirectory: true),
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for child in children {
                let name = child.lastPathComponent
                if Self.skippedDirectoryNames.contains(name) || name.hasPrefix(".") {
                    continue
                }
                guard let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true,
                      values.isSymbolicLink != true
                else { continue }
                queue.append((Self.canonicalPath(child.path), depth + 1))
            }
        }

        return repos.sorted()
    }

    nonisolated private static func probeRepo(path: String) async -> RadarRepoEntry? {
        guard let statusOutput = runGit(["status", "--porcelain=v1", "--branch"], in: path) else {
            return nil
        }
        let status = RadarGitParser.parseStatus(statusOutput)
        let worktrees = runGit(["worktree", "list", "--porcelain"], in: path) ?? ""
        let remote = runGit(["remote", "get-url", "origin"], in: path)
            .flatMap(RadarGitParser.normalizeRemoteURL)

        return RadarRepoEntry(
            path: path,
            name: URL(fileURLWithPath: path).lastPathComponent,
            branch: status.branch,
            dirtyCount: status.dirtyCount,
            worktreeCount: RadarGitParser.worktreeCount(from: worktrees),
            remoteURL: remote
        )
    }

    // MARK: - Caches

    /// Finds Xcode DerivedData and `target` / `.build` / `node_modules` caches
    /// inside discovered projects, sized on disk and sorted largest first.
    nonisolated func scanCaches(roots: [String]) async -> [RadarCacheEntry] {
        let repoPaths = await Task.detached(priority: .utility) {
            Self.discoverRepoPaths(roots: roots, maxDepth: 3)
        }.value

        var candidates: [(path: String, name: String, detail: String, kind: RadarCacheKind)] = []

        if let derivedData = Self.derivedDataCandidates() {
            candidates.append(contentsOf: derivedData)
        }

        let fileManager = FileManager.default
        for repo in repoPaths {
            if fileManager.fileExists(atPath: (repo as NSString).appendingPathComponent("Cargo.toml")),
               fileManager.fileExists(atPath: (repo as NSString).appendingPathComponent("target")) {
                candidates.append((
                    path: (repo as NSString).appendingPathComponent("target"),
                    name: URL(fileURLWithPath: repo).lastPathComponent,
                    detail: "Rust build output",
                    kind: .rustTarget
                ))
            }
            if fileManager.fileExists(atPath: (repo as NSString).appendingPathComponent("Package.swift")),
               fileManager.fileExists(atPath: (repo as NSString).appendingPathComponent(".build")) {
                candidates.append((
                    path: (repo as NSString).appendingPathComponent(".build"),
                    name: URL(fileURLWithPath: repo).lastPathComponent,
                    detail: "SwiftPM build output",
                    kind: .swiftBuild
                ))
            }
            if fileManager.fileExists(atPath: (repo as NSString).appendingPathComponent("package.json")),
               fileManager.fileExists(atPath: (repo as NSString).appendingPathComponent("node_modules")) {
                candidates.append((
                    path: (repo as NSString).appendingPathComponent("node_modules"),
                    name: URL(fileURLWithPath: repo).lastPathComponent,
                    detail: "Node dependencies",
                    kind: .nodeModules
                ))
            }
        }

        let entries = await Self.sizeCaches(candidates)
        return RadarGitParser.sortedCaches(entries)
    }

    nonisolated private static func derivedDataCandidates() -> [(path: String, name: String, detail: String, kind: RadarCacheKind)]? {
        let derivedDataPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true)
            .path
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: derivedDataPath),
              let children = try? fileManager.contentsOfDirectory(
                at: URL(fileURLWithPath: derivedDataPath, isDirectory: true),
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
              )
        else { return nil }

        let subdirectories = children.filter { child in
            (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }

        var sizes: [(path: String, size: UInt64)] = []
        let semaphore = DispatchSemaphore(value: maxConcurrentSizing)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: subdirectories.count) { index in
            semaphore.wait()
            defer { semaphore.signal() }
            let url = subdirectories[index]
            let size = synchronousDirectorySize(url.path)
            lock.lock()
            sizes.append((url.path, size))
            lock.unlock()
        }

        let large = sizes
            .filter { $0.size >= derivedDataMinimumSize }
            .sorted { $0.size > $1.size }
            .map { item in
                (
                    path: item.path,
                    name: URL(fileURLWithPath: item.path).lastPathComponent,
                    detail: "Xcode Derived Data",
                    kind: RadarCacheKind.derivedData
                )
            }
        if !large.isEmpty {
            return large
        }

        let total = synchronousDirectorySize(derivedDataPath)
        guard total >= derivedDataMinimumSize else { return nil }
        return [(
            path: derivedDataPath,
            name: "DerivedData",
            detail: "Xcode Derived Data",
            kind: .derivedData
        )]
    }

    nonisolated private static func sizeCaches(
        _ candidates: [(path: String, name: String, detail: String, kind: RadarCacheKind)]
    ) async -> [RadarCacheEntry] {
        guard !candidates.isEmpty else { return [] }

        return await withTaskGroup(of: RadarCacheEntry?.self) { group in
            var results: [RadarCacheEntry] = []
            var next = 0

            while next < min(maxConcurrentSizing, candidates.count) {
                let candidate = candidates[next]
                group.addTask {
                    let bytes = await directorySize(candidate.path)
                    return RadarCacheEntry(
                        path: candidate.path,
                        name: candidate.name,
                        detail: candidate.detail,
                        kind: candidate.kind,
                        sizeBytes: bytes
                    )
                }
                next += 1
            }
            while let entry = await group.next() {
                if let entry {
                    results.append(entry)
                }
                if next < candidates.count {
                    let candidate = candidates[next]
                    group.addTask {
                        let bytes = await directorySize(candidate.path)
                        return RadarCacheEntry(
                            path: candidate.path,
                            name: candidate.name,
                            detail: candidate.detail,
                            kind: candidate.kind,
                            sizeBytes: bytes
                        )
                    }
                    next += 1
                }
            }
            return results
        }
    }

    /// Sums allocated file sizes below `path`, skipping symlinks and capping the
    /// walk so a pathological cache cannot stall the scan forever.
    nonisolated private static func directorySize(_ path: String) async -> UInt64 {
        synchronousDirectorySize(path)
    }

    nonisolated private static func synchronousDirectorySize(_ path: String) -> UInt64 {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey,
            .fileSizeKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: path, isDirectory: true),
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: UInt64 = 0
        var visited = 0
        for case let fileURL as URL in enumerator {
            visited += 1
            if visited >= maximumEnumeratedEntries || Task.isCancelled {
                break
            }
            guard let values = try? fileURL.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true || values.isDirectory == true {
                continue
            }
            let size = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
            if size > 0 {
                total += UInt64(size)
            }
        }
        return total
    }

    /// Moves a known cache directory to the Trash. Refuses anything that is not
    /// a recognised cache directory, or an app cache nested inside DerivedData.
    nonisolated func moveCacheToTrash(path: String) throws {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let isDerivedDataChild = url.deletingLastPathComponent().lastPathComponent == "DerivedData"
        guard Self.cacheDirectoryNames.contains(url.lastPathComponent) || isDerivedDataChild else {
            throw ScannerError.unsafeCachePath(url.lastPathComponent)
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ScannerError.missingDirectory(url.path)
        }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    // MARK: - Open helpers

    @MainActor func openInTerminal(_ path: String, app: RadarTerminalApp) {
        let candidates: [String]
        switch app {
        case .automatic, .herdr, .terminal:
            candidates = ["/System/Applications/Utilities/Terminal.app", "/Applications/Utilities/Terminal.app"]
        case .iterm:
            candidates = ["/Applications/iTerm.app", "/Applications/iTerm2.app"]
        case .ghostty:
            candidates = ["/Applications/Ghostty.app"]
        case .warp:
            candidates = ["/Applications/Warp.app"]
        }
        let fallback = ["/System/Applications/Utilities/Terminal.app", "/Applications/Utilities/Terminal.app"]
        guard let application = Self.firstExistingApplication(candidates)
                ?? Self.firstExistingApplication(fallback)
        else { return }
        Self.open(path, withApplicationAt: application)
    }

    @MainActor func openInEditor(_ path: String, app: RadarEditorApp) {
        switch app {
        case .finder:
            openInFinder(path)
            return
        case .automatic:
            let automatic = [
                "/Applications/Visual Studio Code.app",
                "/Applications/Cursor.app",
                "/Applications/Zed.app"
            ]
            guard let application = Self.firstExistingApplication(automatic) else {
                openInFinder(path)
                return
            }
            Self.open(path, withApplicationAt: application)
        case .vscode:
            Self.openWithFallback(path, candidates: ["/Applications/Visual Studio Code.app"])
        case .cursor:
            Self.openWithFallback(path, candidates: ["/Applications/Cursor.app"])
        case .zed:
            Self.openWithFallback(path, candidates: ["/Applications/Zed.app"])
        case .xcode:
            Self.openWithFallback(path, candidates: ["/Applications/Xcode.app"])
        }
    }

    @MainActor func openInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @MainActor func openURL(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    // MARK: - Process

    nonisolated private static func runGit(_ arguments: [String], in directory: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitBinary)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)

        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        process.environment = environment

        do {
            try process.run()
        } catch {
            return nil
        }
        stdout.fileHandleForWriting.closeFile()

        let collector = ProcessOutputCollector()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            collector.data = stdout.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let deadline = Date().addingTimeInterval(probeTimeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            let graceDeadline = Date().addingTimeInterval(0.25)
            while process.isRunning && Date() < graceDeadline {
                Thread.sleep(forTimeInterval: 0.02)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        _ = group.wait(timeout: .now() + 1)

        guard process.terminationStatus == 0 || !collector.data.isEmpty else { return nil }
        return String(data: collector.data, encoding: .utf8)
    }

    // MARK: - Private helpers

    nonisolated private static func canonicalPath(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL.path
    }

    nonisolated private static func firstExistingApplication(_ candidates: [String]) -> URL? {
        for candidate in candidates where FileManager.default.fileExists(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }

    nonisolated private static func openWithFallback(_ path: String, candidates: [String]) {
        guard let application = firstExistingApplication(candidates) else {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path, isDirectory: true)])
            return
        }
        open(path, withApplicationAt: application)
    }

    nonisolated private static func open(_ path: String, withApplicationAt application: URL) {
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path, isDirectory: true)],
            withApplicationAt: application,
            configuration: NSWorkspace.OpenConfiguration(),
            completionHandler: nil
        )
    }
}

nonisolated private final class ProcessOutputCollector: @unchecked Sendable {
    var data = Data()
}
