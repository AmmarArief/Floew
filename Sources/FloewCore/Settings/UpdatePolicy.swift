import CryptoKit
import Foundation

/// Pure scheduling, trust, and integrity helpers for Floew's self-updater.
public enum UpdatePolicy {
    /// Default stale threshold for interactive triggers (popover open, app activation).
    public static let staleCheckInterval: TimeInterval = 15 * 60

    /// Background periodic timer interval (hourly, matching Vorssaint's pattern).
    public static let hourlyCheckInterval: TimeInterval = 60 * 60

    /// Allowed hosts for GitHub Release DMG downloads.
    private static let trustedHosts: Set<String> = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
        "github-releases.githubusercontent.com",
    ]

    /// Returns `true` when no check has occurred or `lastChecked` is at least `maxAge` old.
    public static func isStale(
        lastChecked: Date?,
        now: Date = Date(),
        maxAge: TimeInterval = staleCheckInterval
    ) -> Bool {
        guard let lastChecked else { return true }
        return now.timeIntervalSince(lastChecked) >= maxAge
    }

    /// Parses GitHub's `asset.digest` field (`"sha256:<64 hex>"`) or a raw 64-char hex digest.
    public static func parseSHA256Digest(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if value.lowercased().hasPrefix("sha256:") {
            value = String(value.dropFirst("sha256:".count))
        }
        let lowered = value.lowercased()
        guard lowered.count == 64,
              lowered.unicodeScalars.allSatisfy({
                  ("0"..."9").contains($0) || ("a"..."f").contains($0)
              }) else {
            return nil
        }
        return lowered
    }

    /// Streams a file in 1 MB chunks and computes its lowercase SHA-256 hex digest.
    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 1024 * 1024
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Returns `true` if the file at `url` matches the expected SHA-256 hex digest.
    public static func verifySHA256(ofFileAt url: URL, expectedHex: String) throws -> Bool {
        guard let normalized = parseSHA256Digest(expectedHex) else { return false }
        let actual = try sha256Hex(ofFileAt: url)
        return actual == normalized
    }

    /// Ensures the DMG download URL uses HTTPS on an official GitHub release host.
    public static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return trustedHosts.contains(host) || host.hasSuffix(".githubusercontent.com")
    }

    /// Detects paths where an in-place app swap cannot succeed (macOS App Translocation
    /// or a read-only mounted DMG volume).
    public static func runsFromImmutableLocation(appPath: String, isVolumeReadOnly: Bool) -> Bool {
        if isVolumeReadOnly { return true }
        if appPath.contains("/AppTranslocation/") { return true }
        return false
    }

    /// Only send `If-None-Match` on automatic in-session checks when an in-memory
    /// ETag is already paired with the current session's parsed release state.
    /// Never send a persisted ETag on a fresh app launch where `availableVersion`
    /// starts `nil`, otherwise a `304 Not Modified` would leave the update banner hidden.
    public static func etagHeader(inMemoryETag: String?, manual: Bool) -> String? {
        guard !manual, let etag = inMemoryETag?.trimmingCharacters(in: .whitespacesAndNewlines), !etag.isEmpty else {
            return nil
        }
        return etag
    }

    /// Only fire a macOS user notification on automatic checks, at most once per version.
    public static func shouldPostNotification(
        forVersion version: String?,
        lastNotifiedVersion: String?,
        manual: Bool
    ) -> Bool {
        guard !manual, let version, !version.isEmpty else { return false }
        return version != lastNotifiedVersion
    }
}
