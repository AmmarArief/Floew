import Foundation

/// Outcome of walking configured Radar watch roots for `.git` repositories.
public struct RadarRepoDiscoveryResult: Equatable, Sendable {
    public let repoPaths: [String]
    public let deniedPaths: [String]

    public init(repoPaths: [String], deniedPaths: [String]) {
        self.repoPaths = repoPaths
        self.deniedPaths = deniedPaths
    }
}

/// Walks watch roots up to `maxDepth` to find `.git` directories while
/// surfacing macOS TCC / filesystem permission denials separately from
/// genuinely empty or missing directories.
public enum RadarRepoDiscovery {
    public static let skippedDirectoryNames: Set<String> = [
        "node_modules", "target", ".build", "DerivedData", ".worktrees"
    ]

    public static func discover(
        roots: [String],
        maxDepth: Int = 3,
        fileManager: FileManager = .default
    ) -> RadarRepoDiscoveryResult {
        var queue: [(path: String, depth: Int)] = roots.map {
            (canonicalPath($0), 0)
        }
        var seen = Set<String>()
        var repos: [String] = []
        var denied: [String] = []

        while !queue.isEmpty {
            let (directory, depth) = queue.removeFirst()
            guard !seen.contains(directory) else { continue }
            seen.insert(directory)

            if fileManager.fileExists(atPath: (directory as NSString).appendingPathComponent(".git")) {
                repos.append(directory)
                continue
            }
            guard depth < maxDepth else { continue }

            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(
                    at: URL(fileURLWithPath: directory, isDirectory: true),
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles]
                )
            } catch {
                if isPermissionDeniedError(error) {
                    denied.append(directory)
                }
                continue
            }

            for child in children {
                let name = child.lastPathComponent
                if skippedDirectoryNames.contains(name) || name.hasPrefix(".") {
                    continue
                }
                guard let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true,
                      values.isSymbolicLink != true
                else { continue }
                queue.append((canonicalPath(child.path), depth + 1))
            }
        }

        return RadarRepoDiscoveryResult(
            repoPaths: repos.sorted(),
            deniedPaths: denied.sorted()
        )
    }

    /// Returns `true` when `error` (or its underlying error chain) indicates
    /// macOS TCC or POSIX read permission denial (`EPERM` / `EACCES` /
    /// `NSFileReadNoPermissionError`).
    public static func isPermissionDeniedError(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        while let nsError = current {
            if nsError.domain == NSCocoaErrorDomain &&
                nsError.code == CocoaError.fileReadNoPermission.rawValue {
                return true
            }
            if nsError.domain == NSPOSIXErrorDomain &&
                (nsError.code == Int(EPERM) || nsError.code == Int(EACCES)) {
                return true
            }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    public static func canonicalPath(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL.path
    }
}
