import Foundation

/// Pure parsers and formatters for Floew's Project & Agent Radar.
///
/// Kept free of process spawning and file-system access so the rules that
/// interpret Git output, remote URLs and cache directories stay unit-tested.
public enum RadarGitParser {

    /// Parsed summary of `git status --porcelain=v1 --branch`.
    public struct Status: Equatable, Sendable {
        public let branch: String
        public let dirtyCount: Int

        public init(branch: String, dirtyCount: Int) {
            self.branch = branch
            self.dirtyCount = dirtyCount
        }
    }

    /// Parses `git status --porcelain=v1 --branch` output.
    public static func parseStatus(_ output: String) -> Status {
        let lines = output.components(separatedBy: .newlines)
        guard let header = lines.first(where: { $0.hasPrefix("## ") }) else {
            let dirty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            return Status(branch: "HEAD", dirtyCount: dirty)
        }

        let branch = branchName(fromStatusHeader: String(header.dropFirst(3)))
        let headerIndex = lines.firstIndex(where: { $0.hasPrefix("## ") }) ?? 0
        let dirtyCount = lines[(headerIndex + 1)...].filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && !trimmed.hasPrefix("##")
        }.count
        return Status(branch: branch, dirtyCount: dirtyCount)
    }

    /// Counts `worktree ` stanzas in `git worktree list --porcelain` output.
    public static func worktreeCount(from output: String) -> Int {
        let count = output.components(separatedBy: .newlines)
            .filter { $0.hasPrefix("worktree ") }
            .count
        return max(1, count)
    }

    /// Normalizes an `origin` remote (scp-like SSH, `ssh://`, `https://`, `git://`)
    /// into a browser-openable `https://host/owner/repo` URL.
    public static func normalizeRemoteURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var host: String
        var path: String
        if let schemeRange = trimmed.range(of: "://") {
            let scheme = trimmed[..<schemeRange.lowerBound].lowercased()
            guard ["http", "https", "ssh", "git"].contains(scheme),
                  let parsed = URL(string: trimmed),
                  var parsedHost = parsed.host,
                  !parsedHost.isEmpty
            else { return nil }
            parsedHost = parsedHost.lowercased()
            host = parsedHost
            path = parsed.path
        } else if let colon = trimmed.firstIndex(of: ":") {
            // scp-like: [user@]host:owner/repo.git
            let left = String(trimmed[..<colon])
            let right = String(trimmed[trimmed.index(after: colon)...])
            let hostPart = left.split(separator: "@").last.map(String.init) ?? left
            guard !hostPart.isEmpty, !right.isEmpty, !hostPart.contains("/") else { return nil }
            host = hostPart.lowercased()
            path = right
        } else {
            return nil
        }

        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix(".git") {
            path.removeLast(4)
        }
        guard !path.isEmpty else { return nil }

        return URL(string: "https://\(host)/\(path)")
    }

    /// Classifies a cache directory by name. Callers still verify the sibling
    /// manifest (`Cargo.toml`, `Package.swift`, `package.json`) before trusting it.
    public static func cacheKind(forPath path: String) -> RadarCacheKind? {
        let components = URL(fileURLWithPath: path).pathComponents
        if components.contains("DerivedData") {
            return .derivedData
        }
        switch URL(fileURLWithPath: path).lastPathComponent {
        case "target":      return .rustTarget
        case ".build":      return .swiftBuild
        case "node_modules": return .nodeModules
        default:            return nil
        }
    }

    /// Human-readable size such as `420 MB` or `6.8 GB`.
    public static func formatSize(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unitIndex = 0
        while value >= 1024, unitIndex < units.count - 1 {
            value /= 1024
            unitIndex += 1
        }
        if unitIndex >= 3 {
            return String(format: "%.1f %@", value, units[unitIndex])
        }
        return String(format: "%.0f %@", value, units[unitIndex])
    }

    /// Dirty repositories first, then case-insensitive name order.
    public static func sortedRepos(_ repos: [RadarRepoEntry]) -> [RadarRepoEntry] {
        repos.sorted { lhs, rhs in
            if lhs.isClean != rhs.isClean {
                return !lhs.isClean
            }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.path < rhs.path
        }
    }

    /// Largest caches first, hiding sub-1 MB caches unless they are DerivedData.
    public static func sortedCaches(_ caches: [RadarCacheEntry]) -> [RadarCacheEntry] {
        let minimumSize: UInt64 = 1_000_000
        return caches
            .filter { $0.sizeBytes >= minimumSize || $0.kind == .derivedData }
            .sorted { lhs, rhs in
                if lhs.sizeBytes != rhs.sizeBytes {
                    return lhs.sizeBytes > rhs.sizeBytes
                }
                let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.path < rhs.path
            }
    }

    // MARK: - Private

    private static func branchName(fromStatusHeader header: String) -> String {
        if header.hasPrefix("HEAD (no branch)") {
            return "HEAD"
        }
        if let separator = header.range(of: "...") {
            return String(header[..<separator.lowerBound])
        }
        if let space = header.firstIndex(of: " ") {
            return String(header[..<space])
        }
        return header.isEmpty ? "HEAD" : header
    }
}
