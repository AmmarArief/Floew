import AppKit
import Combine
import CoreAudio
import FloewCore
import class FloewCore.Cancellable
import Foundation

/// Observable controller behind Floew's Sound Studio.
///
/// Owns hardware volume/mute state, the macOS 14.2+ per-app process-tap mixer,
/// the live VU timer, and preference persistence. The controller is the only
/// object that talks to `CoreAudioHAL` and `CoreAudioProcessTapEngine`; views
/// see just `SoundStudioManaging`.
@MainActor
final class SoundStudioController: ObservableObject, SoundStudioManaging {
    // MARK: - Hardware state

    @Published private(set) var outputDevices: [AudioDeviceInfo] = []
    @Published private(set) var inputDevices: [AudioDeviceInfo] = []
    @Published private(set) var selectedOutputDeviceUID: String?
    @Published private(set) var selectedSystemSoundDeviceUID: String?
    @Published private(set) var selectedInputDeviceUID: String?

    @Published private(set) var masterVolume: Double = 1
    @Published private(set) var isMasterMuted = false
    @Published private(set) var inputVolume: Double = 1
    @Published private(set) var isInputMuted = false

    // MARK: - Per-app mixer state

    @Published private(set) var supportsPerAppMixing = false
    @Published private(set) var hasAudioCapturePermission = true
    @Published private(set) var appEntries: [AppAudioEntry] = []
    @Published private(set) var soloedBundleID: String?
    @Published private(set) var lastError: String?

    /// Drives the live VU timer. The timer exists only while a Sound surface
    /// (popover tab or Settings → Sound) is on screen.
    @Published var isObservingLevels = false {
        didSet {
            guard oldValue != isObservingLevels else { return }
            if isObservingLevels, !hasAudioCapturePermission,
               #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine,
               engine.probePermission() {
                hasAudioCapturePermission = true
                lastError = nil
            }
            updateLevelTimer()
        }
    }

    // MARK: - Private state

    private let settingsStore: SettingsStore
    private let hal = CoreAudioHAL()
    /// Type-erased so the class can deploy on macOS 14.0; the concrete engine
    /// is created only under `if #available(macOS 14.2, *)`.
    private var tapEngine: AnyObject?
    private var soundConfig: SoundConfig
    private var processIDsByBundleID: [String: [AudioObjectID]] = [:]
    private var availableOutputUIDs: Set<String> = []
    private var levelTimer: Timer?
    private var levelTick = 0
    private var launchObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?
    private var settingsToken: Cancellable?
    private var isApplyingSelfPersist = false
    private var persistWorkItem: DispatchWorkItem?

    // MARK: - Init

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        self.soundConfig = settingsStore.sound
        if #available(macOS 14.2, *) {
            self.tapEngine = CoreAudioProcessTapEngine()
            self.supportsPerAppMixing = true
        }
        startObservers()
        refreshAll()
    }

    // MARK: - Refresh

    func refreshAll() {
        refreshAll(overrideDefaultOutputUID: nil)
    }

    private func refreshAll(overrideDefaultOutputUID: String?) {
        outputDevices = hal.outputDevices()
        inputDevices = hal.inputDevices()
        availableOutputUIDs = Set(outputDevices.map(\.uid))

        selectedOutputDeviceUID = overrideDefaultOutputUID ?? hal.defaultOutputDeviceUID()
        selectedSystemSoundDeviceUID = hal.defaultSystemOutputDeviceUID()
        selectedInputDeviceUID = hal.defaultInputDeviceUID()

        if let volume = hal.outputVolume() { masterVolume = volume }
        if let muted = hal.isOutputMuted() { isMasterMuted = muted }
        if let volume = hal.inputVolume() { inputVolume = volume }
        if let muted = hal.isInputMuted() { isInputMuted = muted }

        reloadApps()
    }

    // MARK: - Default devices

    func selectOutputDevice(uid: String) {
        hal.setDefaultOutputDevice(uid: uid)
        refreshAll(overrideDefaultOutputUID: uid)
    }

    func selectSystemSoundDevice(uid: String) {
        hal.setDefaultSystemOutputDevice(uid: uid)
        refreshAll()
    }

    func selectInputDevice(uid: String) {
        hal.setDefaultInputDevice(uid: uid)
        refreshAll()
    }

    // MARK: - Master & input hardware

    func setMasterVolume(_ volume: Double) {
        let clamped = min(max(volume, 0), 1)
        let targetVolume = clamped <= SoundDSP.silenceThreshold ? 0 : clamped
        if hal.setOutputVolume(targetVolume) {
            masterVolume = targetVolume
        } else if let actual = hal.outputVolume() {
            masterVolume = actual
        }
        if let muteTarget = SoundTapPolicy.masterMuteTarget(
            forVolume: targetVolume,
            currentlyMuted: isMasterMuted
        ) {
            if hal.setOutputMuted(muteTarget) {
                isMasterMuted = muteTarget
            } else if let actual = hal.isOutputMuted() {
                isMasterMuted = actual
            }
        }
    }

    func toggleMasterMute() {
        let next = !isMasterMuted
        if hal.setOutputMuted(next) {
            isMasterMuted = next
        } else if let actual = hal.isOutputMuted() {
            isMasterMuted = actual
        }
    }

    func setInputVolume(_ volume: Double) {
        let clamped = min(max(volume, 0), 1)
        let targetVolume = clamped <= SoundDSP.silenceThreshold ? 0 : clamped
        if hal.setInputVolume(targetVolume) {
            inputVolume = targetVolume
        } else if let actual = hal.inputVolume() {
            inputVolume = actual
        }
        if let muteTarget = SoundTapPolicy.masterMuteTarget(
            forVolume: targetVolume,
            currentlyMuted: isInputMuted
        ) {
            if hal.setInputMuted(muteTarget) {
                isInputMuted = muteTarget
            } else if let actual = hal.isInputMuted() {
                isInputMuted = actual
            }
        }
    }

    func toggleInputMute() {
        let next = !isInputMuted
        if hal.setInputMuted(next) {
            isInputMuted = next
        } else if let actual = hal.isInputMuted() {
            isInputMuted = actual
        }
    }

    // MARK: - Permission

    func requestAudioCapturePermission() {
        if #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine {
            let granted = engine.probePermission()
            hasAudioCapturePermission = granted
            if granted {
                lastError = nil
                reloadApps()
            } else {
                lastError = engine.lastError ?? "System audio recording permission was denied."
                openAudioCaptureSettings()
            }
        } else {
            openAudioCaptureSettings()
        }
    }

    func openAudioCaptureSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Per-app mixer actions

    func setAppVolume(bundleID: String, volume: Double) {
        guard let index = appEntries.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        let clamped = min(max(volume, 0), soundConfig.maxVolumeMultiplier)
        let targetVolume = clamped <= SoundDSP.silenceThreshold ? 0 : clamped
        appEntries[index].volume = targetVolume
        let shouldUnmute = appEntries[index].isMuted && targetVolume > SoundDSP.silenceThreshold
        if shouldUnmute {
            appEntries[index].isMuted = false
        }
        updatePreference(bundleID: bundleID) {
            $0.volume = targetVolume
            if shouldUnmute { $0.isMuted = false }
        }
        refreshTaps()
        schedulePersist()
    }

    func toggleAppMute(bundleID: String) {
        guard let index = appEntries.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        let muted = !appEntries[index].isMuted
        appEntries[index].isMuted = muted
        updatePreference(bundleID: bundleID) { $0.isMuted = muted }
        refreshTaps()
        schedulePersist()
    }

    func toggleAppSolo(bundleID: String) {
        soloedBundleID = soloedBundleID == bundleID ? nil : bundleID
        for index in appEntries.indices {
            appEntries[index].isSolo = appEntries[index].bundleID == soloedBundleID
        }
        refreshTaps()
    }

    func setAppOutputDevice(bundleID: String, deviceUID: String?) {
        guard let index = appEntries.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        let isUnavailable = deviceUID.map { !availableOutputUIDs.contains($0) } ?? false
        appEntries[index].outputDeviceUID = deviceUID
        appEntries[index].isOutputUnavailable = isUnavailable
        updatePreference(bundleID: bundleID) { $0.outputDeviceUID = deviceUID }
        refreshTaps()
        schedulePersist()
    }

    func resetApp(bundleID: String) {
        guard let index = appEntries.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        appEntries[index].volume = 1
        appEntries[index].isMuted = false
        appEntries[index].outputDeviceUID = nil
        appEntries[index].isOutputUnavailable = false
        soundConfig.perAppPreferences.removeValue(forKey: bundleID)
        refreshTaps()
        schedulePersist()
    }

    func resetAllApps() {
        soundConfig.perAppPreferences.removeAll()
        soloedBundleID = nil
        for index in appEntries.indices {
            appEntries[index].volume = 1
            appEntries[index].isMuted = false
            appEntries[index].isSolo = false
            appEntries[index].outputDeviceUID = nil
            appEntries[index].isOutputUnavailable = false
            appEntries[index].audioLevel = 0
        }
        refreshTaps()
        schedulePersist()
    }

    func clearError() {
        lastError = nil
        if #available(macOS 14.2, *) {
            (tapEngine as? CoreAudioProcessTapEngine)?.clearLastError()
        }
    }

    // MARK: - Termination

    /// Stops listeners, invalidates timers, flushes pending preferences, and
    /// destroys every tap synchronously. Called from `applicationWillTerminate`.
    func cleanupOnTerminate() {
        levelTimer?.invalidate()
        levelTimer = nil
        if let workItem = persistWorkItem {
            workItem.cancel()
            persistWorkItem = nil
            persistSound()
        }
        hal.stop()
        settingsToken?.cancel()
        settingsToken = nil
        if let observer = launchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            launchObserver = nil
        }
        if let observer = terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            terminationObserver = nil
        }
        if #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine {
            engine.tearDownAll()
        }
        tapEngine = nil
    }

    // MARK: - Observers

    private func startObservers() {
        hal.startListening { [weak self] in
            MainActor.assumeIsolated {
                self?.handleHardwareDevicesChanged()
            }
        }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reloadApps()
            }
        }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.handleTerminatedApplication(notification)
            }
        }
        settingsToken = settingsStore.onChange { [weak self] in
            MainActor.assumeIsolated {
                self?.handleExternalSettingsChanged()
            }
        }
    }

    private func handleExternalSettingsChanged() {
        guard !isApplyingSelfPersist else { return }
        var updated = settingsStore.sound
        let cap = updated.maxVolumeMultiplier
        for (bundleID, pref) in updated.perAppPreferences where pref.volume > cap {
            var clamped = pref
            clamped.volume = cap
            updated.perAppPreferences[bundleID] = clamped
        }
        guard updated != soundConfig else { return }
        soundConfig = updated
        reloadApps()
    }

    private func handleHardwareDevicesChanged() {
        refreshAll()
        if #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine {
            engine.handleHardwareDevicesChanged(
                defaultOutputUID: selectedOutputDeviceUID,
                availableOutputUIDs: availableOutputUIDs
            )
        }
    }

    private func handleTerminatedApplication(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = application.bundleIdentifier else { return }
        processIDsByBundleID.removeValue(forKey: bundleID)
        if #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine {
            engine.removeTap(bundleID: bundleID)
        }
        appEntries.removeAll { $0.bundleID == bundleID }
        if soloedBundleID == bundleID {
            soloedBundleID = nil
            refreshTaps()
        }
    }

    // MARK: - App rows

    private func reloadApps() {
        guard #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine else {
            appEntries = []
            processIDsByBundleID = [:]
            return
        }

        let processes = hal.runningAudioProcesses()
        var grouped: [String: (name: String, pid: Int32, ids: [AudioObjectID], playing: Bool, isPrimary: Bool)] = [:]
        for process in processes {
            if var existing = grouped[process.bundleID] {
                existing.ids.append(process.processObjectID)
                existing.playing = existing.playing || process.isPlayingAudio
                existing.isPrimary = existing.isPrimary || process.isPrimaryUserApp
                grouped[process.bundleID] = existing
            } else {
                grouped[process.bundleID] = (
                    process.appName,
                    process.pid,
                    [process.processObjectID],
                    process.isPlayingAudio,
                    process.isPrimaryUserApp
                )
            }
        }

        let previousLevels = Dictionary(
            appEntries.map { ($0.bundleID, $0.audioLevel) },
            uniquingKeysWith: { first, _ in first }
        )
        var entries: [AppAudioEntry] = []
        entries.reserveCapacity(grouped.count)
        for (bundleID, group) in grouped {
            let preference = soundConfig.perAppPreferences[bundleID] ?? .default
            let isUnavailable = preference.outputDeviceUID.map {
                !availableOutputUIDs.contains($0)
            } ?? false
            let entry = AppAudioEntry(
                bundleID: bundleID,
                pid: group.pid,
                appName: group.name,
                isPrimaryUserApp: group.isPrimary,
                volume: min(preference.volume, soundConfig.maxVolumeMultiplier),
                isMuted: preference.isMuted,
                isSolo: soloedBundleID == bundleID,
                outputDeviceUID: preference.outputDeviceUID,
                isOutputUnavailable: isUnavailable,
                isPlayingAudio: group.playing,
                audioLevel: previousLevels[bundleID] ?? 0
            )
            entries.append(entry)
        }

        processIDsByBundleID = grouped.mapValues { $0.ids }
        appEntries = SoundDSP.sortedApps(entries)
        syncTaps(engine)
    }

    @available(macOS 14.2, *)
    private func syncTaps(_ engine: CoreAudioProcessTapEngine) {
        var activeBundleIDs = Set<String>()
        for entry in appEntries {
            // Rows folded behind the "Show system" pill get no tap either, so
            // hidden helpers cost no audio graph.
            guard SoundMixerFilter.shouldShow(
                entry,
                showBackgroundProcesses: soundConfig.showBackgroundProcesses,
                showIdleApps: soundConfig.showIdleApps
            ) else { continue }
            let hasCustomState = entry.isMuted
                || entry.isBoosted
                || entry.volume < 0.995
                || entry.outputDeviceUID != nil
                || soloedBundleID != nil
            let needsTap = hasCustomState || (entry.isPlayingAudio && isObservingLevels)
            guard needsTap, let processIDs = processIDsByBundleID[entry.bundleID], !processIDs.isEmpty else {
                continue
            }
            activeBundleIDs.insert(entry.bundleID)
            let mode: SoundTapMode = hasCustomState ? .mix : .meterOnly
            let preferredOutputUID = entry.outputDeviceUID.flatMap {
                availableOutputUIDs.contains($0) ? $0 : nil
            }
            let gain = SoundDSP.effectiveGain(
                volume: entry.volume,
                isMuted: entry.isMuted,
                isSoloedByOther: soloedBundleID.map { $0 != entry.bundleID } ?? false,
                maxMultiplier: soundConfig.maxVolumeMultiplier
            )
            engine.ensureTap(
                bundleID: entry.bundleID,
                processObjectIDs: processIDs,
                mode: mode,
                preferredOutputUID: preferredOutputUID,
                defaultOutputUID: selectedOutputDeviceUID,
                availableOutputUIDs: availableOutputUIDs,
                gain: gain
            )
        }
        for bundleID in engine.activeBundleIDs where !activeBundleIDs.contains(bundleID) {
            engine.removeTap(bundleID: bundleID)
        }
        let wasMissingPermission = !hasAudioCapturePermission
        hasAudioCapturePermission = engine.hasPermission
        if let engineError = engine.lastError {
            if engine.hasPermission {
                lastError = engineError
            }
        } else if engine.hasPermission && wasMissingPermission {
            lastError = nil
        }
    }

    private func refreshTaps() {
        guard #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine else { return }
        syncTaps(engine)
    }

    // MARK: - Live levels

    private func updateLevelTimer() {
        if isObservingLevels {
            reloadApps()
            guard levelTimer == nil else { return }
            let timer = Timer(timeInterval: 1.0 / 16.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tickLevels()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            levelTimer = timer
        } else {
            levelTimer?.invalidate()
            levelTimer = nil
            reloadApps()
        }
    }

    private func tickLevels() {
        guard #available(macOS 14.2, *), let engine = tapEngine as? CoreAudioProcessTapEngine else { return }
        for index in appEntries.indices {
            let peak = engine.readPeakLevel(bundleID: appEntries[index].bundleID)
            appEntries[index].audioLevel = SoundDSP.peakToMeterLevel(peak)
        }
        levelTick += 1
        if levelTick % 32 == 0 {
            reloadApps()
        }
    }

    // MARK: - Preferences

    private func updatePreference(
        bundleID: String,
        transform: (inout AppAudioPreference) -> Void
    ) {
        var preference = soundConfig.perAppPreferences[bundleID] ?? .default
        transform(&preference)
        preference.volume = min(max(preference.volume, 0), soundConfig.maxVolumeMultiplier)
        soundConfig.perAppPreferences[bundleID] = preference
    }

    private func schedulePersist() {
        persistWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.persistSound()
            }
        }
        persistWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    private func persistSound() {
        persistWorkItem = nil
        isApplyingSelfPersist = true
        defer { isApplyingSelfPersist = false }
        do {
            try settingsStore.setSound(soundConfig)
        } catch {
            lastError = "Could not save Sound Studio settings: \(error.localizedDescription)"
        }
    }
}
