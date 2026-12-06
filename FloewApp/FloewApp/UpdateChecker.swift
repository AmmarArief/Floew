import AppKit
import Combine
import Foundation
import FloewCore
import os

/// Checks GitHub Releases for a newer Floew version using Vorssaint's responsive
/// cadence plus GitHub ETag (`If-None-Match`) caching:
/// - 5 s after launch (non-blocking)
/// - Hourly repeating timer (5 min tolerance, no 24 h block)
/// - On wake from sleep, app reactivation, and menu bar popover open (if last check ≥ 15 min old)
/// - Manual "Check now" always bypasses ETag and staleness
@MainActor
final class UpdateChecker: ObservableObject {
    @Published private(set) var availableVersion: String?
    @Published private(set) var releasePageURL: URL?
    @Published private(set) var dmgURL: URL?
    @Published private(set) var dmgDigest: String?
    @Published private(set) var dmgExpectedBytes: Int64?
    @Published private(set) var releaseNotes: String?
    @Published private(set) var lastCheckedAt: Date?
    @Published private(set) var isChecking: Bool = false
    private(set) var isPreviewMode: Bool = false
    @Published var skipWhatsNewBeforeUpdate: Bool {
        didSet {
            UserDefaults.standard.set(skipWhatsNewBeforeUpdate, forKey: Self.skipWhatsNewKey)
        }
    }

    /// Invoked once per newly discovered version on automatic background checks
    /// so `AppDelegate` can post a single macOS user notification.
    var onNewVersionDiscovered: ((String) -> Void)?

    private static let skipWhatsNewKey = "com.ammar.Floew.UpdateChecker.skipWhatsNewBeforeUpdate"
    private static let lastCheckKey = "com.ammar.Floew.UpdateChecker.lastCheckedAt"
    private static let etagKey = "com.ammar.Floew.UpdateChecker.releasesETag"
    private static let etagBundleVersionKey = "com.ammar.Floew.UpdateChecker.releasesETagBundleVersion"
    private static let notifiedVersionKey = "com.ammar.Floew.UpdateChecker.lastNotifiedVersion"

    /// Full release listing (not `releases/latest`) so hotfix tags cut from an
    /// older commit still rank by semantic version rather than commit date.
    private let apiURL = URL(string:
        "https://api.github.com/repos/AmmarArief/Floew/releases?per_page=30"
    )!

    private let log = Logger(subsystem: "com.ammar.Floew.app", category: "update-checker")

    nonisolated(unsafe) private var periodicTimer: Timer?
    nonisolated(unsafe) private var launchWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var activeObserver: NSObjectProtocol?

    init() {
        self.lastCheckedAt = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date
        self.skipWhatsNewBeforeUpdate = UserDefaults.standard.bool(forKey: Self.skipWhatsNewKey)
        applyPreviewUpdateIfRequested()
    }

    /// Starts Vorssaint-style automatic update checking:
    /// 1. Initial check 5 s after launch
    /// 2. Hourly repeating timer (with 5 min tolerance for power efficiency)
    /// 3. Stale check (≥ 15 min) on wake from sleep and app activation
    func startPeriodicChecks() {
        launchWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                await self?.performCheck(manual: false)
            }
        }
        launchWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: item)

        periodicTimer?.invalidate()
        let timer = Timer.scheduledTimer(
            withTimeInterval: UpdatePolicy.hourlyCheckInterval,
            repeats: true
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.performCheck(manual: false)
            }
        }
        timer.tolerance = 5 * 60
        periodicTimer = timer

        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.checkIfStale() }
        }

        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.checkIfStale() }
        }
    }

    /// Re-checks only when the last check is older than `maxAge` (default 15 min).
    /// Called when the menu bar popover opens, the app reactivates, or the Mac wakes.
    func checkIfStale(maxAge: TimeInterval = UpdatePolicy.staleCheckInterval) {
        guard !isChecking else { return }
        guard UpdatePolicy.isStale(lastChecked: lastCheckedAt, maxAge: maxAge) else { return }
        Task { [weak self] in await self?.performCheck(manual: false) }
    }

    /// Manual user-initiated check ("Check now"): bypasses staleness and ETag cache.
    func forceCheck() {
        guard !isChecking else { return }
        Task { [weak self] in await self?.performCheck(manual: true) }
    }

    deinit {
        launchWorkItem?.cancel()
        periodicTimer?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    private func performCheck(manual: Bool) async {
        if applyPreviewUpdateIfRequested() {
            return
        }
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        let now = Date()
        let defaults = UserDefaults.standard
        let bundleVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

        do {
            var request = URLRequest(url: apiURL)
            request.timeoutInterval = 12
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Floew/\(bundleVersion.isEmpty ? "1.0" : bundleVersion)", forHTTPHeaderField: "User-Agent")

            // Use GitHub ETag on automatic checks so unchanged polls return 304 Not Modified
            // (0 GitHub rate-limit cost and minimal network traffic).
            if !manual,
               defaults.string(forKey: Self.etagBundleVersionKey) == bundleVersion,
               let savedETag = defaults.string(forKey: Self.etagKey),
               !savedETag.isEmpty {
                request.setValue(savedETag, forHTTPHeaderField: "If-None-Match")
            }

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }

            defaults.set(now, forKey: Self.lastCheckKey)
            lastCheckedAt = now

            if http.statusCode == 304 {
                // Release list unchanged since the last 200 OK for this bundle version.
                return
            }

            guard http.statusCode == 200 else { return }

            if let etag = http.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
                defaults.set(etag, forKey: Self.etagKey)
                defaults.set(bundleVersion, forKey: Self.etagBundleVersionKey)
            }

            let releases = try JSONDecoder().decode([Release].self, from: data)
            let installable = releases.filter { !$0.draft && !$0.prerelease }
            guard let idx = indexOfHighestVersion(tags: installable.map(\.tagName)) else {
                clearAvailableUpdate()
                return
            }
            let release = installable[idx]

            guard !bundleVersion.isEmpty,
                  isVersionTag(release.tagName, newerThan: bundleVersion),
                  let url = URL(string: release.htmlURL)
            else {
                clearAvailableUpdate()
                return
            }

            let normalizedVersion = Self.normalizeTag(release.tagName)
            let dmgAsset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") })

            self.availableVersion = normalizedVersion
            self.releasePageURL = url
            self.releaseNotes = release.body
            self.dmgURL = dmgAsset.flatMap { URL(string: $0.browserDownloadURL) }
            self.dmgDigest = UpdatePolicy.parseSHA256Digest(dmgAsset?.digest)
            self.dmgExpectedBytes = dmgAsset?.size

            let lastNotified = defaults.string(forKey: Self.notifiedVersionKey)
            if UpdatePolicy.shouldPostNotification(
                forVersion: normalizedVersion,
                lastNotifiedVersion: lastNotified,
                manual: manual
            ) {
                defaults.set(normalizedVersion, forKey: Self.notifiedVersionKey)
                onNewVersionDiscovered?(normalizedVersion)
            }
        } catch {
            log.debug("update check failed: \(String(describing: error), privacy: .public)")
        }
    }

    @discardableResult
    private func applyPreviewUpdateIfRequested() -> Bool {
        guard let preview = ProcessInfo.processInfo.environment["FLOEW_PREVIEW_UPDATE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !preview.isEmpty else {
            return false
        }
        self.isPreviewMode = true
        self.availableVersion = Self.normalizeTag(preview)
        self.releasePageURL = URL(string: "https://github.com/AmmarArief/Floew/releases")
        self.dmgURL = nil
        self.dmgDigest = nil
        self.dmgExpectedBytes = nil
        self.releaseNotes = """
        ## Summary
        Floew v\(Self.normalizeTag(preview)) introduces responsive automatic update checks, verified one-click DMG self-updates, and lightweight performance optimizations.
        """
        return true
    }

    private static func normalizeTag(_ tag: String) -> String {
        tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
    }

    private func clearAvailableUpdate() {
        availableVersion = nil
        releasePageURL = nil
        dmgURL = nil
        dmgDigest = nil
        dmgExpectedBytes = nil
        releaseNotes = nil
    }

    private struct Release: Decodable {
        let tagName: String
        let htmlURL: String
        let body: String?
        let assets: [Asset]
        let draft: Bool
        let prerelease: Bool
        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
            case assets
            case draft
            case prerelease
        }
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String
        let size: Int64?
        let digest: String?
        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
            case digest
        }
    }
}
