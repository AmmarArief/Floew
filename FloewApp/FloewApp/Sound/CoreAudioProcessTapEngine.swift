import CoreAudio
import FloewCore
import Foundation
import os

/// Per-app CoreAudio Process Tap engine (macOS 14.2+).
///
/// Supports two distinct tap modes via `SoundTapMode`:
/// - `.meterOnly`: listen-only (`CATapMuteBehavior.unmuted`) tap with no
///   hardware output subdevice, so observing VU bars never mutes, reroutes,
///   or glitches audio playback.
/// - `.mix`: active mixing (`CATapMuteBehavior.mutedWhenTapped`) tap paired
///   with a private aggregate device clocked from the target hardware output.
///   Applies click-free gain ramping and `SoundDSP.softLimitedSample(_:gain:)`,
///   and fast-paths exact digital silence at 0%.
@available(macOS 14.2, *)
final class CoreAudioProcessTapEngine {
    /// Set to `false` when CoreAudio reports that creating a process tap failed
    /// (the usual cause is a denied System Audio Recording permission).
    private(set) var hasPermission = true
    private(set) var lastError: String?

    private struct TapState {
        let bundleID: String
        let processObjectIDs: [AudioObjectID]
        let mode: SoundTapMode
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
        let activeOutputUID: String?
        let preferredOutputUID: String?
        let params: TapAudioParams
    }

    /// Lock-protected render-thread state. Allocated once per tap, never inside
    /// the audio callback. Uses `os_unfair_lock_trylock` on the real-time audio
    /// thread so render callbacks never block on main-thread UI updates.
    private final class TapAudioParams: @unchecked Sendable {
        private let lock: UnsafeMutablePointer<os_unfair_lock_s>
        private var _targetGain: Float
        private var _renderTargetGain: Float
        private var _currentGain: Float
        private var _peak: Float = 0

        init(gain: Float) {
            self.lock = .allocate(capacity: 1)
            self.lock.initialize(to: os_unfair_lock_s())
            self._targetGain = gain
            self._renderTargetGain = gain
            self._currentGain = gain
        }

        deinit {
            lock.deinitialize(count: 1)
            lock.deallocate()
        }

        /// Main-thread accessor for inspecting the configured linear gain.
        var gain: Float {
            os_unfair_lock_lock(lock)
            let value = _targetGain
            os_unfair_lock_unlock(lock)
            return value
        }

        func setGain(_ gain: Float) {
            os_unfair_lock_lock(lock)
            _targetGain = gain
            os_unfair_lock_unlock(lock)
        }

        /// Real-time audio thread accessor: returns `(startGain, endGain)` for
        /// smooth click-free ramping across the current render buffer.
        func nextRenderRamp() -> (start: Float, end: Float) {
            if os_unfair_lock_trylock(lock) {
                _renderTargetGain = _targetGain
                os_unfair_lock_unlock(lock)
            }
            let start = _currentGain
            let target = _renderTargetGain
            let next: Float
            if abs(target - start) < 0.000_5 {
                next = target
            } else {
                // Smooth over ~1-2 audio buffers (~10-20 ms) to eliminate zipper clicks.
                next = start + (target - start) * 0.65
            }
            _currentGain = abs(next) < 0.000_1 && target == 0 ? 0 : next
            return (start, _currentGain)
        }

        /// Real-time audio thread publisher: drops the peak sample if contended
        /// rather than blocking the IOProc thread.
        func publishPeak(_ value: Float) {
            guard os_unfair_lock_trylock(lock) else { return }
            if value > _peak { _peak = value }
            os_unfair_lock_unlock(lock)
        }

        func consumePeak(decay: Float) -> Float {
            os_unfair_lock_lock(lock)
            let value = _peak
            _peak = value * decay
            os_unfair_lock_unlock(lock)
            return value
        }
    }

    private var taps: [String: TapState] = [:]
    private var systemDefaultOutputUID: String?

    // MARK: - Tap lifecycle

    /// Creates or updates the tap for `bundleID`. Reuses an existing tap only
    /// when `SoundTapPolicy.needsRebuild(...)` confirms the process set, tap
    /// mode, and resolved active output device UID are all unchanged.
    @discardableResult
    func ensureTap(
        bundleID: String,
        processObjectIDs: [AudioObjectID],
        mode: SoundTapMode,
        preferredOutputUID: String?,
        defaultOutputUID: String?,
        availableOutputUIDs: Set<String>,
        gain: Float
    ) -> Bool {
        guard !processObjectIDs.isEmpty else { return false }
        systemDefaultOutputUID = defaultOutputUID

        let desiredOutputUID: String? = mode == .mix
            ? SoundTapPolicy.resolveActiveOutputUID(
                preferredOutputUID: preferredOutputUID,
                defaultOutputUID: defaultOutputUID,
                availableOutputUIDs: availableOutputUIDs
            )
            : nil

        if let existing = taps[bundleID],
           !SoundTapPolicy.needsRebuild(
               existingProcessIDs: existing.processObjectIDs,
               existingActiveOutputUID: existing.activeOutputUID,
               existingMode: existing.mode,
               desiredProcessIDs: processObjectIDs,
               desiredActiveOutputUID: desiredOutputUID,
               desiredMode: mode
           ) {
            existing.params.setGain(gain)
            return true
        }

        removeTap(bundleID: bundleID)
        return createTap(
            bundleID: bundleID,
            processObjectIDs: processObjectIDs,
            mode: mode,
            preferredOutputUID: preferredOutputUID,
            desiredOutputUID: desiredOutputUID,
            defaultOutputUID: defaultOutputUID,
            gain: gain
        )
    }

    func updateGain(bundleID: String, gain: Float) {
        taps[bundleID]?.params.setGain(gain)
    }

    /// Returns the peak since the last read and decays the stored peak for the
    /// next tick, producing a fast, musical meter falloff at ~16 Hz.
    func readPeakLevel(bundleID: String) -> Float {
        taps[bundleID]?.params.consumePeak(decay: 0.72) ?? 0
    }

    func isTapped(bundleID: String) -> Bool {
        taps[bundleID] != nil
    }

    var activeBundleIDs: [String] {
        Array(taps.keys)
    }

    func clearLastError() {
        lastError = nil
    }

    func removeTap(bundleID: String) {
        guard let state = taps.removeValue(forKey: bundleID) else { return }
        destroy(state)
    }

    /// Rebuilds `.mix` taps whose preferred output disappeared or returned, and
    /// moves default-following `.mix` taps immediately when macOS switches the
    /// default output device.
    func handleHardwareDevicesChanged(defaultOutputUID: String?, availableOutputUIDs: Set<String>) {
        systemDefaultOutputUID = defaultOutputUID
        let snapshot = Array(taps.values)
        for state in snapshot {
            guard state.mode == .mix else { continue }
            let desiredUID = SoundTapPolicy.resolveActiveOutputUID(
                preferredOutputUID: state.preferredOutputUID,
                defaultOutputUID: defaultOutputUID,
                availableOutputUIDs: availableOutputUIDs
            )
            guard desiredUID != state.activeOutputUID else { continue }
            ensureTap(
                bundleID: state.bundleID,
                processObjectIDs: state.processObjectIDs,
                mode: state.mode,
                preferredOutputUID: state.preferredOutputUID,
                defaultOutputUID: defaultOutputUID,
                availableOutputUIDs: availableOutputUIDs,
                gain: state.params.gain
            )
        }
    }

    /// Synchronously stops every IOProc, destroys every aggregate device and
    /// every process tap. Safe to call from `applicationWillTerminate`.
    func tearDownAll() {
        let snapshot = taps.values
        taps.removeAll()
        for state in snapshot {
            destroy(state)
        }
    }

    /// Creates and immediately destroys a throwaway global tap so macOS shows
    /// its System Audio Recording consent prompt.
    @discardableResult
    func probePermission() -> Bool {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "Floew Sound Studio probe"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tapID: AudioObjectID = kAudioObjectUnknown
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr, tapID != kAudioObjectUnknown else {
            hasPermission = false
            lastError = "System audio recording permission is required (CoreAudio error \(status))."
            return false
        }
        AudioHardwareDestroyProcessTap(tapID)
        hasPermission = true
        lastError = nil
        return true
    }

    // MARK: - Creation & teardown

    private func createTap(
        bundleID: String,
        processObjectIDs: [AudioObjectID],
        mode: SoundTapMode,
        preferredOutputUID: String?,
        desiredOutputUID: String?,
        defaultOutputUID: String?,
        gain: Float
    ) -> Bool {
        let description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.name = "Floew \(bundleID)"
        description.isPrivate = true
        description.muteBehavior = mode == .mix ? .mutedWhenTapped : .unmuted

        var tapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(description, &tapID)
        guard tapStatus == noErr, tapID != kAudioObjectUnknown else {
            hasPermission = false
            lastError = "System audio recording permission is required (CoreAudio error \(tapStatus))."
            return false
        }

        let activeOutputUID: String?
        if mode == .mix {
            let resolved = desiredOutputUID.flatMap { deviceExists(uid: $0) ? $0 : nil }
                ?? defaultOutputUID.flatMap { deviceExists(uid: $0) ? $0 : nil }
            guard let resolved else {
                AudioHardwareDestroyProcessTap(tapID)
                lastError = "No output device is available for the audio tap."
                return false
            }
            activeOutputUID = resolved
        } else {
            activeOutputUID = nil
        }

        guard let aggregateDeviceID = makeAggregateDevice(
            tapUUID: description.uuid,
            outputUID: activeOutputUID,
            bundleID: bundleID
        ) else {
            AudioHardwareDestroyProcessTap(tapID)
            lastError = "CoreAudio could not create an aggregate device for \(bundleID)."
            return false
        }

        let params = TapAudioParams(gain: gain)
        var ioProcID: AudioDeviceIOProcID?
        let isMeterOnly = mode == .meterOnly
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &ioProcID,
            aggregateDeviceID,
            nil
        ) { _, inputData, _, outputData, _ in
            if isMeterOnly {
                Self.meterOnly(inInputData: inputData, params: params)
            } else {
                Self.render(inInputData: inputData, inOutputData: outputData, params: params)
            }
        }
        guard ioStatus == noErr, let createdIOProc = ioProcID else {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            AudioHardwareDestroyProcessTap(tapID)
            lastError = "CoreAudio could not install the audio render callback (error \(ioStatus))."
            return false
        }

        let startStatus = AudioDeviceStart(aggregateDeviceID, createdIOProc)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(aggregateDeviceID, createdIOProc)
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            AudioHardwareDestroyProcessTap(tapID)
            lastError = "CoreAudio could not start the audio tap (error \(startStatus))."
            return false
        }

        taps[bundleID] = TapState(
            bundleID: bundleID,
            processObjectIDs: processObjectIDs,
            mode: mode,
            tapID: tapID,
            aggregateDeviceID: aggregateDeviceID,
            ioProcID: createdIOProc,
            activeOutputUID: activeOutputUID,
            preferredOutputUID: preferredOutputUID,
            params: params
        )
        hasPermission = true
        lastError = nil
        return true
    }

    private func makeAggregateDevice(
        tapUUID: UUID,
        outputUID: String?,
        bundleID: String
    ) -> AudioObjectID? {
        var description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Floew Tap \(bundleID)",
            kAudioAggregateDeviceUIDKey: "\(SoundTapPolicy.internalTapUIDPrefix)\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: tapUUID.uuidString,
                ]
            ],
        ]
        if let outputUID {
            description[kAudioAggregateDeviceMainSubDeviceKey] = outputUID
            description[kAudioAggregateDeviceClockDeviceKey] = outputUID
            description[kAudioAggregateDeviceSubDeviceListKey] = [
                [kAudioSubDeviceUIDKey: outputUID]
            ]
        }
        var deviceID: AudioObjectID = kAudioObjectUnknown
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID)
        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    private func destroy(_ state: TapState) {
        AudioDeviceStop(state.aggregateDeviceID, state.ioProcID)
        AudioDeviceDestroyIOProcID(state.aggregateDeviceID, state.ioProcID)
        AudioHardwareDestroyAggregateDevice(state.aggregateDeviceID)
        AudioHardwareDestroyProcessTap(state.tapID)
    }

    // MARK: - Output availability

    private func deviceExists(uid: String) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr else {
            return false
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: count)
        var actualSize = size
        let status = ids.withUnsafeMutableBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return AudioObjectGetPropertyData(systemObject, &address, 0, nil, &actualSize, base)
        }
        guard status == noErr else { return false }
        for deviceID in ids {
            if Self.stringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID) == uid {
                return true
            }
        }
        return false
    }

    private static func stringProperty(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(objectID, &address) else { return nil }
        var raw: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &raw) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let cfString = raw?.takeRetainedValue() else { return nil }
        return cfString as String
    }

    // MARK: - Real-time render

    /// Observes peak level for `.meterOnly` taps without touching any hardware
    /// output buffers.
    private static func meterOnly(
        inInputData: UnsafePointer<AudioBufferList>,
        params: TapAudioParams
    ) {
        let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
        var peak: Float = 0
        for index in 0..<input.count {
            guard let inData = input[index].mData else { continue }
            let samples = inData.assumingMemoryBound(to: Float.self)
            let count = Int(input[index].mDataByteSize) / MemoryLayout<Float>.size
            for i in 0..<count {
                let mag = abs(samples[i])
                if mag.isFinite && mag > peak { peak = mag }
            }
        }
        params.publishPeak(peak)
    }

    /// Copies tap input to hardware output, applying a click-free gain ramp
    /// through the soft-knee limiter. Fast-paths exact zero silence when muted
    /// or at 0%. Handles interleaved and non-interleaved float buffers without
    /// allocating or calling Objective-C.
    private static func render(
        inInputData: UnsafePointer<AudioBufferList>,
        inOutputData: UnsafeMutablePointer<AudioBufferList>,
        params: TapAudioParams
    ) {
        let (startGain, endGain) = params.nextRenderRamp()
        let output = UnsafeMutableAudioBufferListPointer(inOutputData)

        // Guaranteed bit-exact silence when gain is 0 (0% slider, muted, or soloed-out).
        if startGain == 0 && endGain == 0 {
            for index in 0..<output.count {
                guard let data = output[index].mData else { continue }
                zeroBuffer(output: data, byteCount: Int(output[index].mDataByteSize))
            }
            params.publishPeak(0)
            return
        }

        let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
        var peak: Float = 0

        if input.count == output.count {
            for index in 0..<output.count {
                let outBuffer = output[index]
                guard let outData = outBuffer.mData else { continue }
                let outChannels = max(Int(outBuffer.mNumberChannels), 1)
                let outSamples = outData.assumingMemoryBound(to: Float.self)
                let outCapacity = Int(outBuffer.mDataByteSize) / MemoryLayout<Float>.size
                if let inData = input[index].mData {
                    let inChannels = max(Int(input[index].mNumberChannels), 1)
                    let inSamples = inData.assumingMemoryBound(to: Float.self)
                    let inCapacity = Int(input[index].mDataByteSize) / MemoryLayout<Float>.size
                    let frames = min(outCapacity / outChannels, inCapacity / inChannels)
                    peak = max(
                        peak,
                        copyFrames(
                            input: inSamples,
                            inputChannels: inChannels,
                            output: outSamples,
                            outputChannels: outChannels,
                            frames: frames,
                            startGain: startGain,
                            endGain: endGain
                        )
                    )
                    zeroTail(
                        output: outSamples,
                        start: frames * outChannels,
                        capacity: outCapacity
                    )
                } else {
                    zeroBuffer(output: outData, byteCount: Int(outBuffer.mDataByteSize))
                }
            }
        } else if input.count == 1, let interleavedIn = input[0].mData {
            let inChannels = max(Int(input[0].mNumberChannels), 1)
            let inSamples = interleavedIn.assumingMemoryBound(to: Float.self)
            let inCapacity = Int(input[0].mDataByteSize) / MemoryLayout<Float>.size
            for index in 0..<output.count {
                let outBuffer = output[index]
                guard let outData = outBuffer.mData else { continue }
                let outSamples = outData.assumingMemoryBound(to: Float.self)
                let outCapacity = Int(outBuffer.mDataByteSize) / MemoryLayout<Float>.size
                let frames = min(outCapacity, inCapacity / inChannels)
                let inputChannel = min(index, inChannels - 1)
                let denom = max(Float(frames - 1), 1)
                for frame in 0..<frames {
                    let t = Float(frame) / denom
                    let gain = startGain + (endGain - startGain) * t
                    let processed = SoundDSP.softLimitedSample(
                        inSamples[frame * inChannels + inputChannel],
                        gain: gain
                    )
                    outSamples[frame] = processed
                    peak = max(peak, abs(processed))
                }
                zeroTail(output: outSamples, start: frames, capacity: outCapacity)
            }
        } else if input.count > 1, output.count == 1, let outData = output[0].mData {
            let outSamples = outData.assumingMemoryBound(to: Float.self)
            let outChannels = max(Int(output[0].mNumberChannels), 1)
            let outCapacity = Int(output[0].mDataByteSize) / MemoryLayout<Float>.size
            let frames = outCapacity / outChannels
            let denom = max(Float(frames - 1), 1)
            for frame in 0..<frames {
                let t = Float(frame) / denom
                let gain = startGain + (endGain - startGain) * t
                for channel in 0..<outChannels {
                    let inputIndex = min(channel, input.count - 1)
                    guard let inData = input[inputIndex].mData else {
                        outSamples[frame * outChannels + channel] = 0
                        continue
                    }
                    let inSamples = inData.assumingMemoryBound(to: Float.self)
                    let inCapacity = Int(input[inputIndex].mDataByteSize) / MemoryLayout<Float>.size
                    guard frame < inCapacity else {
                        outSamples[frame * outChannels + channel] = 0
                        continue
                    }
                    let processed = SoundDSP.softLimitedSample(inSamples[frame], gain: gain)
                    outSamples[frame * outChannels + channel] = processed
                    peak = max(peak, abs(processed))
                }
            }
            zeroTail(output: outSamples, start: frames * outChannels, capacity: outCapacity)
        } else {
            for index in 0..<output.count {
                guard let data = output[index].mData else { continue }
                zeroBuffer(output: data, byteCount: Int(output[index].mDataByteSize))
            }
        }

        params.publishPeak(peak)
    }

    /// Copies `frames` interleaved frames from input to output with per-frame
    /// linear gain ramp, repeating the last input channel when the target has
    /// more channels. Returns peak.
    @inline(__always)
    private static func copyFrames(
        input: UnsafePointer<Float>,
        inputChannels: Int,
        output: UnsafeMutablePointer<Float>,
        outputChannels: Int,
        frames: Int,
        startGain: Float,
        endGain: Float
    ) -> Float {
        var peak: Float = 0
        let denom = max(Float(frames - 1), 1)
        for frame in 0..<frames {
            let t = Float(frame) / denom
            let gain = startGain + (endGain - startGain) * t
            let inputBase = frame * inputChannels
            let outputBase = frame * outputChannels
            for channel in 0..<outputChannels {
                let inputIndex = inputBase + min(channel, inputChannels - 1)
                let processed = SoundDSP.softLimitedSample(input[inputIndex], gain: gain)
                output[outputBase + channel] = processed
                let magnitude = abs(processed)
                if magnitude > peak { peak = magnitude }
            }
        }
        return peak
    }

    @inline(__always)
    private static func zeroTail(
        output: UnsafeMutablePointer<Float>,
        start: Int,
        capacity: Int
    ) {
        guard start < capacity else { return }
        memset(output + start, 0, (capacity - start) * MemoryLayout<Float>.size)
    }

    @inline(__always)
    private static func zeroBuffer(output: UnsafeMutableRawPointer, byteCount: Int) {
        guard byteCount > 0 else { return }
        memset(output, 0, byteCount)
    }
}
