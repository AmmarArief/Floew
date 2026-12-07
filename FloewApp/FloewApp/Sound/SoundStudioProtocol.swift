import Combine
import Foundation
import FloewCore

/// Observable state contract shared between Floew's CoreAudio Sound Studio engine
/// (`SoundStudioController`) and Popover + Settings UI views.
@MainActor
protocol SoundStudioManaging: ObservableObject {
    // MARK: - Master & System Hardware Audio (macOS 14.0+)
    var outputDevices: [AudioDeviceInfo] { get }
    var inputDevices: [AudioDeviceInfo] { get }
    var selectedOutputDeviceUID: String? { get }
    var selectedSystemSoundDeviceUID: String? { get }
    var selectedInputDeviceUID: String? { get }

    var masterVolume: Double { get }
    var isMasterMuted: Bool { get }
    var inputVolume: Double { get }
    var isInputMuted: Bool { get }

    // MARK: - Per-App CoreAudio Process Tap Mixer (macOS 14.2+)
    var supportsPerAppMixing: Bool { get }
    var hasAudioCapturePermission: Bool { get }
    var appEntries: [AppAudioEntry] { get }
    var soloedBundleID: String? { get }
    var isObservingLevels: Bool { get set }

    // MARK: - Shared feedback
    var lastError: String? { get }

    // MARK: - Actions
    func refreshAll()
    func selectOutputDevice(uid: String)
    func selectSystemSoundDevice(uid: String)
    func selectInputDevice(uid: String)
    func setMasterVolume(_ volume: Double)
    func toggleMasterMute()
    func setInputVolume(_ volume: Double)
    func toggleInputMute()

    func requestAudioCapturePermission()
    func openAudioCaptureSettings()
    func setAppVolume(bundleID: String, volume: Double)
    func toggleAppMute(bundleID: String)
    func toggleAppSolo(bundleID: String)
    func setAppOutputDevice(bundleID: String, deviceUID: String?)
    func resetApp(bundleID: String)
    func resetAllApps()
    func clearError()
}

extension SoundStudioManaging {
    /// `true` when any app is actively playing audio or soloed/boosted.
    var hasActiveAudioActivity: Bool {
        soloedBundleID != nil || appEntries.contains(where: \.isPlayingAudio)
    }
}
