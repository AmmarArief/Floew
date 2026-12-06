import AppKit
import Combine
import Foundation
import os

/// V0.5.6: Sparkle-free in-app updater.
///
/// Flow:
///   1. Download the DMG asset to `~/Library/Caches/FastLaunch/`.
///   2. `codesign -dv` the DMG and confirm its TeamIdentifier matches this app's signing team.
///   3. Write a helper bash script to `/tmp/`, launch it detached via
///      `nohup`, then `NSApp.terminate(nil)`.
///   4. Helper waits for FastLaunch's PID to exit, mounts the DMG, replaces
///      `/Applications/Floew.app` (or wherever FastLaunch was installed) with
///      `ditto --noqtn` so the `com.apple.macl` xattr that anchors the TCC
///      Accessibility grant is preserved, unmounts, and `open`s the new app.
///
/// Why not Sparkle: zero-dependency posture, plus we already have the GitHub
/// release polling and the DMG pipeline.
///
/// Why TCC survives: macOS TCC binds the Accessibility grant to the binary's
/// **Designated Requirement** (`anchor apple generic and identifier
/// "com.ammar.Floew" and certificate ... and certificate leaf[subject.OU]
/// = "<TEAM_ID>"`). That requirement is stable across any release signed
/// with the same Developer ID, so TCC accepts the new binary. `ditto`
/// preserves the `com.apple.macl` xattr (TCC's per-file pointer); the new
/// install's `com.apple.quarantine` xattr is stripped to avoid a Gatekeeper
/// re-prompt.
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

    /// Kicks off the full download → verify → install → quit flow. On
    /// success this function does not return — Floew quits before the helper
    /// finishes. On failure, `lastError` is populated.
    func install(dmgURL: URL, version: String) async {
        guard !isInstalling else { return }
        isInstalling = true
        phase = .downloading(progress: 0)
        defer {
            isInstalling = false
            phase = .idle
        }

        do {
            statusMessage = String(format: String(localized: "update.installer.downloading"), version)
            log.info("downloading \(dmgURL.absoluteString, privacy: .public)")
            let dmgPath = try await downloadDMG(from: dmgURL, version: version)

            phase = .verifying
            statusMessage = String(localized: "update.installer.verifying")
            try verifyDMGSignature(dmgPath: dmgPath)

            phase = .installing
            statusMessage = String(localized: "update.installer.installing")
            try launchHelperScript(dmgPath: dmgPath)

            // Helper waits for our PID — quit Floew now so the helper can
            // proceed with the file replacement.
            log.info("install handoff complete; quitting Floew to let helper run")
            NSApp.terminate(nil)
        } catch {
            log.error("install failed: \(String(describing: error), privacy: .public)")
            lastError = String(describing: error)
            statusMessage = nil

            // Surface to the user via macOS alert — they triggered an
            // install and got nothing visible, so without this they'd assume
            // the update button is broken.
            let alert = NSAlert()
            alert.messageText = String(localized: "update.installer.failed.title")
            alert.informativeText = lastError ?? ""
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

    // MARK: - Signature verification

    private func verifyDMGSignature(dmgPath: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dv", "--verbose=4", dmgPath.path]
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        let output = String(
            data: stderr.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""

        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "UpdateInstaller", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "codesign verification failed: \(output)"]
            )
        }
        guard let expectedTeamID = currentBundleTeamID() else {
            throw NSError(
                domain: "UpdateInstaller", code: 3,
                userInfo: [NSLocalizedDescriptionKey:
                    "This build is ad-hoc signed without an Apple Developer Team ID. Please download updates from GitHub Releases directly."]
            )
        }
        guard output.contains("TeamIdentifier=\(expectedTeamID)") else {
            throw NSError(
                domain: "UpdateInstaller", code: 3,
                userInfo: [NSLocalizedDescriptionKey:
                    "DMG is not signed by Team ID \(expectedTeamID). Refusing to install."]
            )
        }
    }

    // MARK: - Helper script

    private func launchHelperScript(dmgPath: URL) throws {
        let appPID = ProcessInfo.processInfo.processIdentifier
        let appPath = Bundle.main.bundleURL.path
        let scriptPath = "/tmp/floew-update-\(UUID().uuidString).sh"
        let logPath = "/tmp/floew-update-\(appPID).log"

        let script = """
        #!/bin/bash
        # FastLaunch auto-update helper. Generated and launched by UpdateInstaller.
        set -uo pipefail
        DMG=\(escapeShell(dmgPath.path))
        APP_PID=\(appPID)
        APP_DEST=\(escapeShell(appPath))
        LOG=\(escapeShell(logPath))

        exec >>"$LOG" 2>&1
        echo ""
        echo "[$(date)] FastLaunch update helper starting"
        echo "  DMG: $DMG"
        echo "  Target: $APP_DEST"
        echo "  Waiting on FastLaunch PID $APP_PID..."

        # Wait up to 30s for FastLaunch to quit cleanly.
        for i in $(seq 1 60); do
            if ! ps -p $APP_PID > /dev/null 2>&1; then
                echo "  FastLaunch exited after $((i / 2))s"
                break
            fi
            sleep 0.5
        done

        if ps -p $APP_PID > /dev/null 2>&1; then
            echo "ERROR: FastLaunch did not exit within 30s — aborting install"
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
        echo "  Mounted at: $MOUNT"
        echo "  Source app: $SRC_APP"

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

        echo "Install complete. Launching new FastLaunch…"
        /System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister -f "$APP_DEST" 2>/dev/null || true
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
