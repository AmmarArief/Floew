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

    public init(
        bundleID: String,
        pid: Int32,
        appName: String,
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
    /// Saved per-app volume, mute, and preferred output device UID keyed by bundle ID.
    public var perAppPreferences: [String: AppAudioPreference]

    public static let `default` = SoundConfig(
        maxBoostPercent: 200,
        showIdleApps: true,
        perAppPreferences: [:]
    )

    public var maxVolumeMultiplier: Double {
        Double(maxBoostPercent) / 100.0
    }

    public init(
        maxBoostPercent: Int = 200,
        showIdleApps: Bool = true,
        perAppPreferences: [String: AppAudioPreference] = [:]
    ) {
        self.maxBoostPercent = min(max(maxBoostPercent, 100), 200)
        self.showIdleApps = showIdleApps
        self.perAppPreferences = perAppPreferences
    }

    private enum CodingKeys: String, CodingKey {
        case maxBoostPercent
        case showIdleApps
        case perAppPreferences
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            maxBoostPercent: try c.decodeIfPresent(Int.self, forKey: .maxBoostPercent) ?? 200,
            showIdleApps: try c.decodeIfPresent(Bool.self, forKey: .showIdleApps) ?? true,
            perAppPreferences: try c.decodeIfPresent([String: AppAudioPreference].self, forKey: .perAppPreferences) ?? [:]
        )
    }
}
