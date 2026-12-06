import AppKit
import Combine
import FloewCore
import Foundation
import os

/// Sparkle-free in-app updater supporting both Developer ID signed releases and
/// SHA-256 verified community ad-hoc GitHub Releases.
///
/// Flow:
///   1. Preflight trust check (HTTPS GitHub Releases host, writable target, non-translocated).
///   2. Download the DMG asset to `~/Library/Caches/Floew/`.
///   3. Verify file size, GitHub SHA-256 asset digest, `hdiutil verify`, and
///      (for Developer ID builds) matching `TeamIdentifier`.
///   4. Launch a detached helper script, then quit Floew so it can mount the DMG,
///      verify the bundle ID, replace the app via `ditto --noqtn`, clear quarantine,
///      re-register with LaunchServices, and relaunch.
@MainActor
final class UpdateInstaller: ObservableObject {
    enum Phase: Equatable {
        case idle
        case downloading(progress: Double?)
        case verifying
        case installing
    }

    @Published private(set) var isInstalling = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var statusMessage: String?
    @Published private(set) var lastError: String?

    private let log = Logger(subsystem: "com.ammar.Floew.app", category: "update-installer")

    /// Dynamically reads this running app's Apple Developer Team ID from its
    /// own code signature so signed releases only accept updates signed by the
    /// same team. Ad-hoc builds have no TeamIdentifier and therefore refuse
    /// unattended DMG replacement.
    private func currentBundleTeamID() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dv", "--verbose=4", Bundle.main.bundleURL.path]
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let output = String(
            data: stderr.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""
        for line in output.split(separator: "\n") {
            if line.hasPrefix("TeamIdentifier=") {
                let team = String(line.dropFirst("TeamIdentifier=".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return team == "not set" || team.isEmpty ? nil : team
            }
        }
        return nil
    }

    /// Kicks off the full preflight → download → verify → install → quit flow.
    /// Supports both Developer ID signed releases (matching `TeamIdentifier`) and
    /// community ad-hoc GitHub Releases (verified via GitHub's SHA-256 asset
    /// digest + `hdiutil verify` + bundle ID check).
    func install(
        dmgURL: URL,
        version: String,
        expectedSHA256: String? = nil,
        expectedBytes: Int64? = nil
    ) async {
        guard !isInstalling else { return }
        isInstalling = true
        phase = .downloading(progress: 0)
        defer {
            isInstalling = false
            phase = .idle
        }

        do {
            try preflightInstall(dmgURL: dmgURL)

            statusMessage = String(format: String(localized: "update.installer.downloading"), version)
            log.info("downloading \(dmgURL.absoluteString, privacy: .public)")
            let dmgPath = try await downloadDMG(from: dmgURL, version: version)

            phase = .verifying
            statusMessage = String(localized: "update.installer.verifying")
            let currentTeamID = currentBundleTeamID()
            try await Task.detached(priority: .userInitiated) {
                try Self.verifyDownloadedDMG(
                    dmgPath: dmgPath,
                    expectedSHA256: expectedSHA256,
                    expectedBytes: expectedBytes,
                    expectedTeamID: currentTeamID
                )
            }.value

            phase = .installing
            statusMessage = String(localized: "update.installer.installing")
            try launchHelperScript(dmgPath: dmgPath, isAdHoc: currentTeamID == nil)

            // Helper waits for our PID — quit Floew now so the helper can
            // proceed with the file replacement.
            log.info("install handoff complete; quitting Floew to let helper run")
            NSApp.terminate(nil)
        } catch {
            log.error("install failed: \(String(describing: error), privacy: .public)")
            // Clear progress state BEFORE presenting the modal alert so the
            // popover never stays stuck on "Verifying update… 100%".
            isInstalling = false
            phase = .idle
            lastError = error.localizedDescription
            statusMessage = nil

            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = String(localized: "update.installer.failed.title")
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: String(localized: "common.ok"))
            alert.runModal()
        }
    }

    /// Used strictly when launched with `FLOEW_PREVIEW_UPDATE` to preview the
    /// live downloading progress bar without modifying the installed app.
    func runPreviewDownloadSimulation(version: String) async {
        guard !isInstalling else { return }
        isInstalling = true
        defer {
            isInstalling = false
            phase = .idle
            statusMessage = nil
        }

        statusMessage = "Downloading Floew v\(version)…"
        for step in 0...100 {
            phase = .downloading(progress: Double(step) / 100.0)
            try? await Task.sleep(for: .milliseconds(35))
        }
        phase = .verifying
        statusMessage = "Verifying signature…"
        try? await Task.sleep(for: .milliseconds(600))
        phase = .installing
        statusMessage = "Installing…"
        try? await Task.sleep(for: .milliseconds(600))
    }

    // MARK: - Download

    private func downloadDMG(from url: URL, version: String) async throws -> URL {
        let cacheDir = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Floew", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let dest = cacheDir.appendingPathComponent("Floew-\(version).dmg")

        // Drop any stale cached download before re-fetching — version match
        // alone isn't proof of integrity if a previous attempt was killed
        // mid-write.
        try? FileManager.default.removeItem(at: dest)

        var request = URLRequest(url: url)
        request.timeoutInterval = 120

        let tempURL = try await performTrackedDownload(request: request) { [weak self] progress in
            Task { @MainActor [weak self] in
                guard let self, self.isInstalling else { return }
                self.phase = .downloading(progress: progress)
            }
        }
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }

    private func performTrackedDownload(
        request: URLRequest,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let delegate = DownloadProgressDelegate(
                onProgress: onProgress,
                onComplete: { result in
                    continuation.resume(with: result)
                }
            )
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: request)
            delegate.attachSession(session)
            task.resume()
        }
    }

    // MARK: - Preflight & Integrity Verification

    private func preflightInstall(dmgURL: URL) throws {
        guard UpdatePolicy.isTrustedDownloadURL(dmgURL) else {
            throw NSError(
                domain: "UpdateInstaller", code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "Update download URL is not from a trusted GitHub Releases host."]
            )
        }

        let appURL = Bundle.main.bundleURL
        let isReadOnly = (try? appURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) ?? false
        if UpdatePolicy.runsFromImmutableLocation(appPath: appURL.path, isVolumeReadOnly: isReadOnly) {
            throw NSError(
                domain: "UpdateInstaller", code: 4,
                userInfo: [NSLocalizedDescriptionKey:
                    "Floew is running from a read-only or translocated location. Move Floew.app to your Applications folder first, then try updating again."]
            )
        }

        let parentDir = appURL.deletingLastPathComponent().path
        if !FileManager.default.isWritableFile(atPath: parentDir) {
            throw NSError(
                domain: "UpdateInstaller", code: 5,
                userInfo: [NSLocalizedDescriptionKey:
                    "Floew does not have write permission to \(parentDir). Please download the update from GitHub Releases directly."]
            )
        }
    }

    nonisolated private static func verifyDownloadedDMG(
        dmgPath: URL,
        expectedSHA256: String?,
        expectedBytes: Int64?,
        expectedTeamID: String?
    ) throws {
        if let expectedBytes, expectedBytes > 0 {
            let attrs = try FileManager.default.attributesOfItem(atPath: dmgPath.path)
            let actualBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard actualBytes == expectedBytes else {
                throw NSError(
                    domain: "UpdateInstaller", code: 2,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Downloaded DMG size mismatch (expected \(expectedBytes) bytes, got \(actualBytes) bytes)."]
                )
            }
        }

        var sha256Verified = false
        if let expectedSHA256 {
            let matched = try UpdatePolicy.verifySHA256(ofFileAt: dmgPath, expectedHex: expectedSHA256)
            guard matched else {
                throw NSError(
                    domain: "UpdateInstaller", code: 2,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Downloaded DMG failed SHA-256 integrity verification. Refusing to install."]
                )
            }
            sha256Verified = true
        }

        // Verify DMG container checksum off the main thread without blocking pipes.
        let verifyProc = Process()
        verifyProc.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        verifyProc.arguments = ["verify", dmgPath.path]
        verifyProc.standardOutput = FileHandle.nullDevice
        verifyProc.standardError = FileHandle.nullDevice
        try verifyProc.run()
        verifyProc.waitUntilExit()
        guard verifyProc.terminationStatus == 0 else {
            throw NSError(
                domain: "UpdateInstaller", code: 2,
                userInfo: [NSLocalizedDescriptionKey:
                    "Downloaded DMG is corrupted (hdiutil verify failed)."]
            )
        }

        // If this running build is signed with an Apple Developer Team ID,
        // require the DMG to be signed by the exact same team.
        if let expectedTeamID {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            process.arguments = ["-dv", "--verbose=4", dmgPath.path]
            let stderr = Pipe()
            process.standardError = stderr
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            let errData = stderr.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = String(data: errData, encoding: .utf8) ?? ""

            guard process.terminationStatus == 0,
                  output.contains("TeamIdentifier=\(expectedTeamID)") else {
                throw NSError(
                    domain: "UpdateInstaller", code: 3,
                    userInfo: [NSLocalizedDescriptionKey:
                        "DMG is not signed by Team ID \(expectedTeamID). Refusing to install."]
                )
            }
        } else {
            // Ad-hoc community release: require a verified SHA-256 digest from GitHub Releases.
            guard sha256Verified else {
                throw NSError(
                    domain: "UpdateInstaller", code: 3,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Release asset has no SHA-256 digest to verify this ad-hoc build. Please download from GitHub Releases directly."]
                )
            }
        }
    }

    // MARK: - Helper script

    private func launchHelperScript(dmgPath: URL, isAdHoc: Bool) throws {
        let appPID = ProcessInfo.processInfo.processIdentifier
        let appPath = Bundle.main.bundleURL.path
        let expectedBundleID = Bundle.main.bundleIdentifier ?? "com.ammar.Floew"
        let scriptPath = "/tmp/floew-update-\(UUID().uuidString).sh"
        let logPath = "/tmp/floew-update-\(appPID).log"

        let script = """
        #!/bin/bash
        # Floew auto-update helper. Generated and launched by UpdateInstaller.
        set -uo pipefail
        DMG=\(escapeShell(dmgPath.path))
        APP_PID=\(appPID)
        APP_DEST=\(escapeShell(appPath))
        EXPECTED_BUNDLE_ID=\(escapeShell(expectedBundleID))
        IS_ADHOC=\(isAdHoc ? "1" : "0")
        LOG=\(escapeShell(logPath))

        exec >>"$LOG" 2>&1
        echo ""
        echo "[$(date)] Floew update helper starting"
        echo "  DMG: $DMG"
        echo "  Target: $APP_DEST"
        echo "  Waiting on Floew PID $APP_PID..."

        # Wait up to 30s for Floew to quit cleanly.
        for i in $(seq 1 60); do
            if ! ps -p $APP_PID > /dev/null 2>&1; then
                echo "  Floew exited after $((i / 2))s"
                break
            fi
            sleep 0.5
        done

        if ps -p $APP_PID > /dev/null 2>&1; then
            echo "ERROR: Floew did not exit within 30s — aborting install"
            exit 1
        fi

        # Mount the new DMG
        echo "Mounting DMG…"
        MOUNT_OUT=$(hdiutil attach "$DMG" -nobrowse -noverify -noautoopen)
        MOUNT=$(echo "$MOUNT_OUT" | grep '/Volumes/' | awk '{for(i=3;i<=NF;i++)printf "%s ",$i;print ""}' | sed 's/ *$//' | head -1)
        if [ -z "$MOUNT" ]; then
            echo "ERROR: failed to mount DMG"
            exit 1
        fi
        SRC_APP=$(find "$MOUNT" -maxdepth 1 -name "*.app" -print -quit)
        if [ -z "$SRC_APP" ] || [ ! -d "$SRC_APP" ]; then
            echo "ERROR: no .app found in mounted DMG at $MOUNT"
            hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
            exit 1
        fi
        SRC_BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$SRC_APP/Contents/Info.plist" 2>/dev/null || true)
        if [ "$SRC_BUNDLE_ID" != "$EXPECTED_BUNDLE_ID" ]; then
            echo "ERROR: bundle ID mismatch (expected $EXPECTED_BUNDLE_ID, got $SRC_BUNDLE_ID)"
            hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
            exit 1
        fi
        echo "  Mounted at: $MOUNT"
        echo "  Source app: $SRC_APP ($SRC_BUNDLE_ID)"

        BACKUP="/tmp/Floew.app.bak-$$"
        if [ -d "$APP_DEST" ]; then
            mv "$APP_DEST" "$BACKUP"
            echo "  Backed up old app to $BACKUP"
        fi

        echo "Replacing app with ditto --noqtn…"
        if ! ditto --noqtn "$SRC_APP" "$APP_DEST"; then
            echo "ERROR: ditto failed; rolling back"
            rm -rf "$APP_DEST"
            mv "$BACKUP" "$APP_DEST"
            hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
            exit 1
        fi

        xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true

        # Cleanup
        rm -rf "$BACKUP"
        hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
        rm -f "$DMG"

        echo "Install complete. Launching new Floew…"
        /System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister -f "$APP_DEST" 2>/dev/null || true
        if [ "$IS_ADHOC" = "1" ]; then
            # Ad-hoc binaries get a new cdhash on each release, leaving a stale ON
            # switch in Accessibility that rejects the updated binary. Resetting
            # the stale TCC entry before relaunch makes re-granting work on first try.
            tccutil reset Accessibility "$EXPECTED_BUNDLE_ID" 2>/dev/null || true
        fi
        open -n "$APP_DEST"

        # Self-destruct
        echo "[$(date)] Helper done"
        rm -f "$0"
        """

        try script.write(toFile: scriptPath, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o755)],
            ofItemAtPath: scriptPath
        )

        // Detach from Scene's process group via nohup so the helper survives
        // our termination. Process becomes a child of launchd after Scene
        // exits, which is the correct place to be parented during the
        // window where Scene.app on disk is briefly missing.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        task.arguments = [scriptPath]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        // Deliberately do NOT waitUntilExit — let it run detached.
    }

    private func escapeShell(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private nonisolated final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double?) -> Void
    private var onComplete: ((Result<URL, Error>) -> Void)?
    private var session: URLSession?
    private let lock = NSLock()
    private var downloadedFileURL: URL?

    init(
        onProgress: @escaping @Sendable (Double?) -> Void,
        onComplete: @escaping (Result<URL, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func attachSession(_ session: URLSession) {
        lock.lock()
        self.session = session
        lock.unlock()
    }

    private func finish(with result: Result<URL, Error>) {
        lock.lock()
        let completion = onComplete
        onComplete = nil
        let attached = session
        session = nil
        lock.unlock()
        attached?.finishTasksAndInvalidate()
        completion?(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesExpectedToWrite > 0 {
            let fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
            onProgress(fraction)
        } else {
            onProgress(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finish(with: .failure(NSError(
                domain: "UpdateInstaller",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Download failed (HTTP \(http.statusCode))"]
            )))
            return
        }
        // Copy out of URLSession's ephemeral temp location before returning from
        // this delegate callback, otherwise URLSession deletes it immediately.
        let safeTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-dl-\(UUID().uuidString).dmg")
        do {
            try FileManager.default.moveItem(at: location, to: safeTemp)
            lock.lock()
            downloadedFileURL = safeTemp
            lock.unlock()
            onProgress(1.0)
            finish(with: .success(safeTemp))
        } catch {
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error))
        } else {
            lock.lock()
            let hasFile = downloadedFileURL != nil
            lock.unlock()
            if !hasFile {
                finish(with: .failure(NSError(
                    domain: "UpdateInstaller",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Download ended unexpectedly without a file."]
                )))
            }
        }
    }
}
