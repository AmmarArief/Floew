import Foundation

/// Pure, allocation-free DSP helpers for Floew's Sound Studio mixer.
///
/// These functions run on the CoreAudio real-time render thread (via
/// `softLimitedSample`) and on the main thread for UI state, so every
/// implementation stays branch-simple, float-only, and allocation-free.
public enum SoundDSP {
    /// Linear magnitude where the boost limiter starts compressing.
    /// Below this point the signal is passed through untouched.
    public static let softKnee: Float = 0.85

    /// Hard asymptote of the soft-knee limiter. The output never reaches it.
    public static let softCeiling: Float = 0.985

    /// Lower bound of the perceptual VU meter scale in decibels.
    public static let meterFloorDB: Float = -54

    /// Exponent for the perceptual attenuation taper below 100%.
    /// `v^2.2` yields ~`-13.2 dB` at 50%, ~`-26.5 dB` at 25%, and ~`-44 dB` at 10%,
    /// matching human logarithmic loudness perception (like macOS hardware volume
    /// and Vorssaint) instead of a flat linear curve that feels stuck loud.
    public static let perceptualExponent: Double = 2.2

    /// Slider positions at or below this threshold snap cleanly to hard silence (`0`).
    public static let silenceThreshold: Double = 0.005

    /// Applies `gain` to `sample` and limits boosted peaks with a smooth
    /// tanh knee. Signals at or below `softKnee` stay transparent; louder
    /// peaks are compressed toward (but never reaching) `softCeiling`, so
    /// 101%–200% boosts stay loud without harsh digital clipping.
    ///
    /// Non-finite samples or gains return `0` defensively.
    @inlinable
    public static func softLimitedSample(_ sample: Float, gain: Float) -> Float {
        guard sample.isFinite, gain.isFinite else { return 0 }
        let scaled = sample * gain
        guard scaled.isFinite else { return 0 }
        let magnitude = abs(scaled)
        guard magnitude > softKnee else { return scaled }
        let headroom = softCeiling - softKnee
        let excess = magnitude - softKnee
        // Float rounds tanh(x) to 1 for large boosts; keep a hair of margin so
        // the asymptote stays strictly below `softCeiling`.
        let limited = min(softKnee + headroom * tanh(excess / headroom), softCeiling - 0.000_1)
        return scaled < 0 ? -limited : limited
    }

    /// Resolves the linear gain a process tap should apply.
    ///
    /// Muting, another app's solo, and slider positions at or below
    /// `silenceThreshold` (0.5%) resolve to exact silence (`0`). Between `0%`
    /// and `100%`, applies a perceptual power taper (`v^2.2`) so volume changes
    /// feel even to human ears. Above `100%`, ramps continuously up to
    /// `maxMultiplier` (`1.0...2.0` boost through `softLimitedSample`).
    @inlinable
    public static func effectiveGain(
        volume: Double,
        isMuted: Bool,
        isSoloedByOther: Bool,
        maxMultiplier: Double = 2.0
    ) -> Float {
        guard !isMuted, !isSoloedByOther, volume.isFinite else { return 0 }
        let cap = maxMultiplier.isFinite ? max(maxMultiplier, 0) : 0
        guard cap > 0 else { return 0 }
        let clamped = min(max(volume, 0), cap)
        guard clamped > silenceThreshold else { return 0 }
        if clamped <= 1.0 {
            return Float(pow(clamped, perceptualExponent))
        }
        return Float(clamped)
    }

    /// Maps a linear peak (`0...1+`) onto a musical dB meter scale
    /// (`meterFloorDB...0 dB` → `0.0...1.0`) so VU bars respond to quiet
    /// detail and still top out at full scale.
    ///
    /// Values at or below the noise floor and non-finite inputs return `0`.
    @inlinable
    public static func peakToMeterLevel(_ linearPeak: Float) -> Float {
        guard linearPeak.isFinite, linearPeak > 0 else { return 0 }
        let clamped = min(linearPeak, 1)
        let decibels = 20 * log10(clamped)
        let normalized = (decibels - meterFloorDB) / -meterFloorDB
        return min(max(normalized, 0), 1)
    }

    /// Orders mixer rows for display: actively playing apps first, then apps
    /// the user customized (boosted, muted, soloed, or routed elsewhere),
    /// then everything else. Ties break alphabetically by app name, and equal
    /// names break by bundle identifier so ordering is deterministic.
    public static func sortedApps(_ apps: [AppAudioEntry]) -> [AppAudioEntry] {
        apps.sorted { lhs, rhs in
            let leftRank = displayRank(lhs)
            let rightRank = displayRank(rhs)
            if leftRank != rightRank { return leftRank < rightRank }
            let comparison = lhs.appName.localizedCaseInsensitiveCompare(rhs.appName)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.bundleID.localizedCaseInsensitiveCompare(rhs.bundleID) == .orderedAscending
        }
    }

    @inline(__always)
    private static func displayRank(_ app: AppAudioEntry) -> Int {
        if app.isPlayingAudio { return 0 }
        if app.isBoosted || app.isMuted || app.isSolo || app.volume < 0.995 || app.outputDeviceUID != nil {
            return 1
        }
        return 2
    }
}

/// Mode for an individual CoreAudio process tap.
public enum SoundTapMode: Equatable, Sendable {
    /// Listen-only tap (`CATapMuteBehavior.unmuted`) used solely to animate VU
    /// meters without muting or rerouting the app's hardware output.
    case meterOnly
    /// Active mixing tap (`CATapMuteBehavior.mutedWhenTapped`) used when the
    /// app has custom gain, mute, solo, or explicit per-app output routing.
    case mix
}

/// Pure routing, lifecycle, and mute-coupling rules shared by Sound Studio's
/// CoreAudio engine and controller.
public enum SoundTapPolicy {
    /// UID prefix used by Floew's private aggregate tap devices.
    public static let internalTapUIDPrefix = "com.floew.sound.tap."

    /// Returns `true` if `uid` belongs to one of Floew's own internal aggregate
    /// devices so it is never surfaced in user-facing hardware device menus.
    public static func isInternalTapDevice(uid: String) -> Bool {
        uid.hasPrefix(internalTapUIDPrefix)
    }

    /// Resolves the actual hardware output device UID a tap should play into:
    /// uses `preferredOutputUID` if currently connected, otherwise falls back to
    /// `defaultOutputUID` if connected.
    public static func resolveActiveOutputUID(
        preferredOutputUID: String?,
        defaultOutputUID: String?,
        availableOutputUIDs: Set<String>
    ) -> String? {
        if let preferred = preferredOutputUID, availableOutputUIDs.contains(preferred) {
            return preferred
        }
        if let fallback = defaultOutputUID, availableOutputUIDs.contains(fallback) {
            return fallback
        }
        return nil
    }

    /// Decides whether an existing tap must be torn down and recreated.
    ///
    /// Critically checks `existingActiveOutputUID != desiredActiveOutputUID` in
    /// `.mix` mode so switching the system default output (e.g. Bluetooth
    /// soundbar ↔ MacBook speakers) moves default-following taps immediately
    /// instead of leaving them pinned to the old device.
    public static func needsRebuild(
        existingProcessIDs: [UInt32],
        existingActiveOutputUID: String?,
        existingMode: SoundTapMode,
        desiredProcessIDs: [UInt32],
        desiredActiveOutputUID: String?,
        desiredMode: SoundTapMode
    ) -> Bool {
        if existingMode != desiredMode { return true }
        if Set(existingProcessIDs) != Set(desiredProcessIDs) { return true }
        if desiredMode == .mix && existingActiveOutputUID != desiredActiveOutputUID {
            return true
        }
        return false
    }

    /// Determines whether changing a hardware volume slider should also toggle
    /// hardware mute so Bluetooth/USB devices go completely silent at 0% and
    /// wake cleanly when dragged back up. Returns `nil` when mute state needs
    /// no change.
    public static func masterMuteTarget(
        forVolume volume: Double,
        currentlyMuted: Bool
    ) -> Bool? {
        guard volume.isFinite else { return nil }
        if volume <= SoundDSP.silenceThreshold {
            return currentlyMuted ? nil : true
        }
        return currentlyMuted ? false : nil
    }
}
