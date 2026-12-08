import Foundation
import CryptoKit

/// JSON disk cache for resolved `LyricsDocument`s.
///
/// Each document is stored in its own file named after the SHA-256 hex digest of
/// its `cacheKey`, so arbitrary track metadata never becomes a path. The default
/// directory is `~/Library/Application Support/Floew/LyricsCache/`.
public final class LyricsDiskCache: Sendable {

    public let directoryURL: URL

    /// - Parameter directoryURL: Cache directory override (tests, previews).
    ///   Defaults to `~/Library/Application Support/Floew/LyricsCache/`.
    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Application Support", isDirectory: true)
            self.directoryURL = base
                .appendingPathComponent("Floew", isDirectory: true)
                .appendingPathComponent("LyricsCache", isDirectory: true)
        }
    }

    public func load(cacheKey: String) -> LyricsDocument? {
        let url = fileURL(for: cacheKey)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LyricsDocument.self, from: data)
    }

    public func save(_ document: LyricsDocument) {
        guard let data = try? JSONEncoder().encode(document) else { return }
        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL(for: document.cacheKey), options: .atomic)
        } catch {
            // Cache writes are best effort: a failure must never break playback.
        }
    }

    public func stats() -> (count: Int, totalBytes: Int64) {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }

        var count = 0
        var totalBytes: Int64 = 0
        for url in contents {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            count += 1
            totalBytes += Int64(values.fileSize ?? 0)
        }
        return (count, totalBytes)
    }

    public func clearAll() {
        try? FileManager.default.removeItem(at: directoryURL)
    }

    // MARK: - Paths

    private func fileURL(for cacheKey: String) -> URL {
        directoryURL.appendingPathComponent(Self.fileName(for: cacheKey), isDirectory: false)
    }

    static func fileName(for cacheKey: String) -> String {
        let digest = SHA256.hash(data: Data(cacheKey.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".json"
    }
}
