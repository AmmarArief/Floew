import Foundation

/// Represents a physical or virtual macOS CoreAudio hardware device.
public struct AudioDeviceInfo: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: UInt32
    public let uid: String
    public let name: String
    public let isOutput: Bool
    public let isInput: Bool
    public let isDefault: Bool
    public let isBluetooth: Bool

    public init(
        id: UInt32,
        uid: String,
        name: String,
        isOutput: Bool,
        isInput: Bool,
        isDefault: Bool = false,
        isBluetooth: Bool = false
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.isOutput = isOutput
        self.isInput = isInput
        self.isDefault = isDefault
        self.isBluetooth = isBluetooth
    }
}

/// Live per-application audio row rendered in Floew's Sound Studio mixer.
public struct AppAudioEntry: Identifiable, Equatable, Hashable, Sendable {
    public let bundleID: String
    public let pid: Int32
    public let appName: String
    /// `false` for daemons, helpers, and system agents that expose a CoreAudio
    /// process but no user-facing app. Only ordinary user apps show by default.
    public let isPrimaryUserApp: Bool
    /// Linear volume multiplier (`0.0` = 0%, `1.0` = 100%, `2.0` = 200% boost).
    public var volume: Double
    public var isMuted: Bool
    /// `true` when this app is the soloed focus app in Sound Studio.
    public var isSolo: Bool
    /// Target output device UID, or `nil` to follow the macOS default output.
    public var outputDeviceUID: String?
    /// `true` when `outputDeviceUID` is currently disconnected and falling back to default.
    public var isOutputUnavailable: Bool
    /// `true` when CoreAudio reports active audio output from this process.
    public var isPlayingAudio: Bool
    /// Normalized real-time VU meter level (`0.0...1.0`) for live audio bars.
    public var audioLevel: Float

    public var id: String { bundleID }

    public var volumePercent: Int {
        Int((volume * 100.0).rounded())
    }

    public var isBoosted: Bool {
        volume > 1.005
    }

    /// `true` when the user changed this app's mixer state away from defaults.
    public var isCustomized: Bool {
        isMuted || isSolo || isBoosted || volume < 0.995 || outputDeviceUID != nil
    }

    public init(
        bundleID: String,
        pid: Int32,
        appName: String,
        isPrimaryUserApp: Bool = true,
        volume: Double = 1.0,
        isMuted: Bool = false,
        isSolo: Bool = false,
        outputDeviceUID: String? = nil,
        isOutputUnavailable: Bool = false,
        isPlayingAudio: Bool = false,
        audioLevel: Float = 0.0
    ) {
        self.bundleID = bundleID
        self.pid = pid
        self.appName = appName
        self.isPrimaryUserApp = isPrimaryUserApp
        self.volume = min(max(volume, 0.0), 2.0)
        self.isMuted = isMuted
        self.isSolo = isSolo
        self.outputDeviceUID = outputDeviceUID
        self.isOutputUnavailable = isOutputUnavailable
        self.isPlayingAudio = isPlayingAudio
        self.audioLevel = min(max(audioLevel, 0.0), 1.0)
    }
}

/// Persisted per-app audio preferences keyed by `bundleID`.
public struct AppAudioPreference: Codable, Equatable, Hashable, Sendable {
    public var volume: Double
    public var isMuted: Bool
    public var outputDeviceUID: String?

    public static let `default` = AppAudioPreference(volume: 1.0, isMuted: false, outputDeviceUID: nil)

    public init(
        volume: Double = 1.0,
        isMuted: Bool = false,
        outputDeviceUID: String? = nil
    ) {
        self.volume = min(max(volume, 0.0), 2.0)
        self.isMuted = isMuted
        self.outputDeviceUID = outputDeviceUID
    }

    private enum CodingKeys: String, CodingKey {
        case volume
        case isMuted
        case outputDeviceUID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            volume: try c.decodeIfPresent(Double.self, forKey: .volume) ?? 1.0,
            isMuted: try c.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false,
            outputDeviceUID: try c.decodeIfPresent(String.self, forKey: .outputDeviceUID)
        )
    }
}

/// Persisted user preferences for Floew's Sound Studio mixer.
public struct SoundConfig: Codable, Equatable, Sendable {
    /// Maximum allowed per-app boost percentage (`100`, `150`, or `200`).
    public var maxBoostPercent: Int
    /// Whether apps not currently outputting audio remain listed below active apps.
    public var showIdleApps: Bool
    /// Whether daemons, helpers, and system agents appear in the mixer list.
    /// Off by default so the App Mixer opens with only real user apps.
    public var showBackgroundProcesses: Bool
    /// Saved per-app volume, mute, and preferred output device UID keyed by bundle ID.
    public var perAppPreferences: [String: AppAudioPreference]

    public static let `default` = SoundConfig(
        maxBoostPercent: 200,
        showIdleApps: true,
        showBackgroundProcesses: false,
        perAppPreferences: [:]
    )

    public var maxVolumeMultiplier: Double {
        Double(maxBoostPercent) / 100.0
    }

    public init(
        maxBoostPercent: Int = 200,
        showIdleApps: Bool = true,
        showBackgroundProcesses: Bool = false,
        perAppPreferences: [String: AppAudioPreference] = [:]
    ) {
        self.maxBoostPercent = min(max(maxBoostPercent, 100), 200)
        self.showIdleApps = showIdleApps
        self.showBackgroundProcesses = showBackgroundProcesses
        self.perAppPreferences = perAppPreferences
    }

    private enum CodingKeys: String, CodingKey {
        case maxBoostPercent
        case showIdleApps
        case showBackgroundProcesses
        case perAppPreferences
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            maxBoostPercent: try c.decodeIfPresent(Int.self, forKey: .maxBoostPercent) ?? 200,
            showIdleApps: try c.decodeIfPresent(Bool.self, forKey: .showIdleApps) ?? true,
            showBackgroundProcesses: try c.decodeIfPresent(Bool.self, forKey: .showBackgroundProcesses) ?? false,
            perAppPreferences: try c.decodeIfPresent([String: AppAudioPreference].self, forKey: .perAppPreferences) ?? [:]
        )
    }
}

/// Decides whether an audio-producing process is a normal user app or a
/// background agent, so the mixer can keep helpers out of the list.
public enum AudioProcessClassifier {
    /// Case-insensitive tokens that identify helpers, GPU/system agents, and
    /// daemons that expose a CoreAudio process but no user-facing app.
    static let backgroundTokens: [String] = [
        "helper",
        "graphics and media",
        "graphicsandmedia",
        "loginwindow",
        "powerchime",
        "systemsoundserverd",
        "universalaccessd",
        "controlcenter",
        "control center",
        "corespeech",
    ]

    /// `true` only for regular (Dock-visible) apps whose bundle ID and name
    /// carry no helper/system-agent marker.
    public static func isPrimaryUserApp(
        bundleID: String,
        appName: String,
        isRegularApplication: Bool
    ) -> Bool {
        guard isRegularApplication else { return false }
        let haystacks = [bundleID.lowercased(), appName.lowercased()]
        for token in backgroundTokens {
            if haystacks.contains(where: { $0.contains(token) }) {
                return false
            }
        }
        return true
    }

    /// Resolves a multi-process helper (such as `com.brave.Browser.helper` or
    /// `com.hnc.Discord.helper.Renderer`) back to its running regular parent
    /// app so all audio-producing helper PIDs are grouped and tapped together
    /// under one user-facing mixer row.
    ///
    /// Matches by longest `<parentBundleID>.` prefix among currently running
    /// regular apps (`runningRegularApps: [bundleID: localizedName]`).
    public static func resolveParentApp(
        bundleID: String,
        runningRegularApps: [String: String]
    ) -> (bundleID: String, appName: String)? {
        let lowerTarget = bundleID.lowercased()
        var bestMatch: (bundleID: String, appName: String)?
        for (parentID, parentName) in runningRegularApps {
            let lowerParent = parentID.lowercased()
            guard !lowerParent.isEmpty, lowerTarget != lowerParent else { continue }
            guard lowerTarget.hasPrefix(lowerParent + ".") else { continue }
            if let current = bestMatch, current.bundleID.count >= parentID.count {
                continue
            }
            bestMatch = (parentID, parentName)
        }
        return bestMatch
    }
}

/// Row-visibility rules shared by the popover and Settings mixer.
public enum SoundMixerFilter {
    /// Background processes stay hidden until the user opts in, unless they
    /// carry user customization. Silent apps follow `showIdleApps`.
    public static func shouldShow(
        _ entry: AppAudioEntry,
        showBackgroundProcesses: Bool,
        showIdleApps: Bool
    ) -> Bool {
        if !showBackgroundProcesses, !entry.isPrimaryUserApp, !entry.isCustomized {
            return false
        }
        if !showIdleApps, !entry.isPlayingAudio, !entry.isCustomized {
            return false
        }
        return true
    }

    /// Filtered rows in mixer order.
    public static func visibleApps(
        _ entries: [AppAudioEntry],
        showBackgroundProcesses: Bool,
        showIdleApps: Bool
    ) -> [AppAudioEntry] {
        SoundDSP.sortedApps(entries.filter {
            shouldShow(
                $0,
                showBackgroundProcesses: showBackgroundProcesses,
                showIdleApps: showIdleApps
            )
        })
    }

    /// Number of system/helper processes currently folded behind the
    /// "Show system" pill.
    public static func hiddenBackgroundCount(_ entries: [AppAudioEntry]) -> Int {
        entries.filter { !$0.isPrimaryUserApp && !$0.isCustomized }.count
    }
}
