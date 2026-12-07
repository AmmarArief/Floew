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
    /// Muting and another app's solo both resolve to silence. Otherwise the
    /// requested `volume` (1.0 = 100%, 2.0 = 200% boost) is clamped to
    /// `0...maxMultiplier` and returned as the float the render thread uses.
    @inlinable
    public static func effectiveGain(
        volume: Double,
        isMuted: Bool,
        isSoloedByOther: Bool,
        maxMultiplier: Double = 2.0
    ) -> Float {
        guard !isMuted, !isSoloedByOther, volume.isFinite else { return 0 }
        let cap = maxMultiplier.isFinite ? max(maxMultiplier, 0) : 0
        return Float(min(max(volume, 0), cap))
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
