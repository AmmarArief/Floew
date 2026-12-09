import AppKit
import AudioToolbox
import CoreAudio
import FloewCore
import Foundation

/// Thin CoreAudio HAL wrapper used by `SoundStudioController`.
///
/// Reads and writes hardware device state (default devices, master/input
/// volume, mute), enumerates output/input devices with Bluetooth transport
/// detection, and installs system-object property listeners for device-list
/// and default-device changes. Every method is expected to run on the main
/// thread; the HAL itself owns no queues or timers.
final class CoreAudioHAL {
    struct RunningAudioProcess: Equatable {
        let bundleID: String
        let pid: Int32
        let appName: String
        /// `false` for daemons, helpers, and system agents.
        let isPrimaryUserApp: Bool
        let isPlayingAudio: Bool
        /// CoreAudio process object ID used to build a `CATapDescription`.
        let processObjectID: AudioObjectID
    }

    private let systemObject = AudioObjectID(kAudioObjectSystemObject)
    private var listeners: [(address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []
    private var onChange: (() -> Void)?

    // MARK: - Devices

    func outputDevices() -> [AudioDeviceInfo] {
        let defaultUID = defaultOutputDeviceUID()
        return allDeviceIDs().compactMap { id in
            guard !isHiddenDevice(id: id) else { return nil }
            guard let uid = deviceUID(id: id), !SoundTapPolicy.isInternalTapDevice(uid: uid) else { return nil }
            guard hasStreams(device: id, scope: kAudioDevicePropertyScopeOutput) else { return nil }
            return deviceInfo(id: id, isOutput: true, isInput: false, isDefault: uid == defaultUID)
        }
    }

    func inputDevices() -> [AudioDeviceInfo] {
        let defaultUID = defaultInputDeviceUID()
        return allDeviceIDs().compactMap { id in
            guard !isHiddenDevice(id: id) else { return nil }
            guard let uid = deviceUID(id: id), !SoundTapPolicy.isInternalTapDevice(uid: uid) else { return nil }
            guard hasStreams(device: id, scope: kAudioDevicePropertyScopeInput) else { return nil }
            return deviceInfo(id: id, isOutput: false, isInput: true, isDefault: uid == defaultUID)
        }
    }

    func defaultOutputDeviceUID() -> String? {
        defaultDeviceUID(selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    func defaultSystemOutputDeviceUID() -> String? {
        defaultDeviceUID(selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
    }

    func defaultInputDeviceUID() -> String? {
        defaultDeviceUID(selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    func setDefaultOutputDevice(uid: String) {
        setDefaultDevice(uid: uid, selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    func setDefaultSystemOutputDevice(uid: String) {
        setDefaultDevice(uid: uid, selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
    }

    func setDefaultInputDevice(uid: String) {
        setDefaultDevice(uid: uid, selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    // MARK: - Master output volume & mute

    func outputVolume() -> Double? {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        return readVolume(device: device, scope: kAudioDevicePropertyScopeOutput)
    }

    @discardableResult
    func setOutputVolume(_ volume: Double) -> Bool {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        return writeVolume(device: device, scope: kAudioDevicePropertyScopeOutput, volume: volume)
    }

    func isOutputMuted() -> Bool? {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        return readMute(device: device, scope: kAudioDevicePropertyScopeOutput)
    }

    @discardableResult
    func setOutputMuted(_ muted: Bool) -> Bool {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        return writeMute(device: device, scope: kAudioDevicePropertyScopeOutput, muted: muted)
    }

    // MARK: - Input volume & mute

    func inputVolume() -> Double? {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else { return nil }
        return readVolume(device: device, scope: kAudioDevicePropertyScopeInput)
    }

    @discardableResult
    func setInputVolume(_ volume: Double) -> Bool {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else { return false }
        return writeVolume(device: device, scope: kAudioDevicePropertyScopeInput, volume: volume)
    }

    func isInputMuted() -> Bool? {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else { return nil }
        return readMute(device: device, scope: kAudioDevicePropertyScopeInput)
    }

    @discardableResult
    func setInputMuted(_ muted: Bool) -> Bool {
        guard let device = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else { return false }
        return writeMute(device: device, scope: kAudioDevicePropertyScopeInput, muted: muted)
    }

    // MARK: - macOS 14.2+ audio-producing processes

    @available(macOS 14.2, *)
    func runningAudioProcesses() -> [RunningAudioProcess] {
        let objects = objectListSizeAndValues(selector: kAudioHardwarePropertyProcessObjectList)
        guard !objects.isEmpty else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        var runningRegularApps: [String: String] = [:]
        for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular {
            if let bid = running.bundleIdentifier, !bid.isEmpty, bid != ownBundleID {
                let name = running.localizedName ?? fallbackName(bundleID: bid)
                runningRegularApps[bid] = name
            }
        }

        var result: [RunningAudioProcess] = []
        result.reserveCapacity(objects.count)
        for objectID in objects {
            guard let pid = processedPID(objectID: objectID), pid != ownPID else { continue }
            guard let bundleID = stringProperty(objectID: objectID, selector: kAudioProcessPropertyBundleID),
                  !bundleID.isEmpty,
                  bundleID != ownBundleID else { continue }
            let app = NSRunningApplication(processIdentifier: pid)
            let rawBundleID = app?.bundleIdentifier ?? bundleID

            // Merge multi-process helpers (e.g. Brave Browser Helper, Discord Helper Renderer)
            // directly into their running regular parent app so every audio-producing PID
            // is tapped together and never leaks sound when attenuated/muted/routed.
            if let parent = AudioProcessClassifier.resolveParentApp(
                bundleID: rawBundleID,
                runningRegularApps: runningRegularApps
            ) {
                result.append(RunningAudioProcess(
                    bundleID: parent.bundleID,
                    pid: pid,
                    appName: parent.appName,
                    isPrimaryUserApp: true,
                    isPlayingAudio: runningOutput(objectID: objectID),
                    processObjectID: objectID
                ))
                continue
            }

            // System helper daemons (CoreAudio agents, XPC services) expose a
            // bundle ID but no user-facing running application. Skip them.
            let name: String?
            if let appName = app?.localizedName, !appName.isEmpty {
                name = appName
            } else if !bundleID.hasPrefix("com.apple.") {
                name = fallbackName(bundleID: bundleID)
            } else {
                name = nil
            }
            guard let appName = name else { continue }
            let isPrimaryUserApp = AudioProcessClassifier.isPrimaryUserApp(
                bundleID: rawBundleID,
                appName: appName,
                isRegularApplication: app?.activationPolicy == .regular
            )
            result.append(RunningAudioProcess(
                bundleID: rawBundleID,
                pid: pid,
                appName: appName,
                isPrimaryUserApp: isPrimaryUserApp,
                isPlayingAudio: runningOutput(objectID: objectID),
                processObjectID: objectID
            ))
        }
        return result
    }

    // MARK: - Change listeners

    /// Installs listeners for the device list and every default-device
    /// selector. Calling this twice is a no-op.
    func startListening(onChange: @escaping () -> Void) {
        guard listeners.isEmpty else { return }
        self.onChange = onChange
        var selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultSystemOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
        ]
        if #available(macOS 14.2, *) {
            selectors.append(kAudioHardwarePropertyProcessObjectList)
        }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.onChange?()
        }
        for selector in selectors {
            var address = propertyAddress(selector)
            let status = AudioObjectAddPropertyListenerBlock(systemObject, &address, DispatchQueue.main, block)
            if status == noErr {
                listeners.append((address, block))
            }
        }
    }

    /// Removes every listener installed by `startListening(onChange:)`.
    func stop() {
        for entry in listeners {
            var address = entry.address
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, DispatchQueue.main, entry.block)
        }
        listeners.removeAll()
        onChange = nil
    }

    // MARK: - Device helpers

    private func propertyAddress(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func allDeviceIDs() -> [AudioObjectID] {
        objectListSizeAndValues(selector: kAudioHardwarePropertyDevices)
    }

    private func objectListSizeAndValues(selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = propertyAddress(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var values = [AudioObjectID](repeating: 0, count: count)
        var actualSize = size
        let status = values.withUnsafeMutableBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return AudioObjectGetPropertyData(systemObject, &address, 0, nil, &actualSize, base)
        }
        return status == noErr ? values : []
    }

    private func deviceInfo(
        id: AudioObjectID,
        isOutput: Bool,
        isInput: Bool,
        isDefault: Bool
    ) -> AudioDeviceInfo? {
        guard let uid = deviceUID(id: id), let name = deviceName(id: id), !uid.isEmpty, !name.isEmpty else {
            return nil
        }
        let transport = transportType(id: id)
        let isBluetooth = transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
        return AudioDeviceInfo(
            id: id,
            uid: uid,
            name: name,
            isOutput: isOutput,
            isInput: isInput,
            isDefault: isDefault,
            isBluetooth: isBluetooth
        )
    }

    private func hasStreams(device: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var address = propertyAddress(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private func isHiddenDevice(id: AudioObjectID) -> Bool {
        var address = propertyAddress(kAudioDevicePropertyIsHidden)
        guard AudioObjectHasProperty(id, &address) else { return false }
        var hidden: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &hidden) == noErr else { return false }
        return hidden != 0
    }

    private func deviceUID(id: AudioObjectID) -> String? {
        stringProperty(objectID: id, selector: kAudioDevicePropertyDeviceUID)
    }

    private func deviceName(id: AudioObjectID) -> String? {
        stringProperty(objectID: id, selector: kAudioDevicePropertyDeviceNameCFString)
    }

    private func transportType(id: AudioObjectID) -> UInt32? {
        var address = propertyAddress(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func defaultDeviceID(selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var address = propertyAddress(selector)
        var deviceID: AudioObjectID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private func defaultDeviceUID(selector: AudioObjectPropertySelector) -> String? {
        guard let device = defaultDeviceID(selector: selector) else { return nil }
        return deviceUID(id: device)
    }

    private func deviceID(forUID uid: String) -> AudioObjectID? {
        for id in allDeviceIDs() where deviceUID(id: id) == uid {
            return id
        }
        return nil
    }

    private func setDefaultDevice(uid: String, selector: AudioObjectPropertySelector) {
        guard let deviceID = deviceID(forUID: uid) else { return }
        var address = propertyAddress(selector)
        var value = deviceID
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectSetPropertyData(systemObject, &address, 0, nil, size, &value)
    }

    // MARK: - Volume & mute helpers

    private func readVolume(device: AudioObjectID, scope: AudioObjectPropertyScope) -> Double? {
        if let value = scalarVolume(
            device: device,
            selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: scope,
            element: kAudioObjectPropertyElementMain
        ) {
            return Double(value)
        }
        if let value = scalarVolume(
            device: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: kAudioObjectPropertyElementMain
        ) {
            return Double(value)
        }
        let left = scalarVolume(
            device: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: 1
        )
        let right = scalarVolume(
            device: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: 2
        )
        switch (left, right) {
        case let (left?, right?): return Double((left + right) / 2)
        case let (left?, nil): return Double(left)
        case let (nil, right?): return Double(right)
        default: return nil
        }
    }

    @discardableResult
    private func writeVolume(device: AudioObjectID, scope: AudioObjectPropertyScope, volume: Double) -> Bool {
        let clamped = Float32(min(max(volume, 0), 1))
        if setScalarVolume(
            device: device,
            selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: scope,
            element: kAudioObjectPropertyElementMain,
            value: clamped
        ) {
            return true
        }
        if setScalarVolume(
            device: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: kAudioObjectPropertyElementMain,
            value: clamped
        ) {
            return true
        }
        let left = setScalarVolume(
            device: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: 1,
            value: clamped
        )
        let right = setScalarVolume(
            device: device,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: 2,
            value: clamped
        )
        return left || right
    }

    private func scalarVolume(
        device: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> Float32? {
        var address = propertyAddress(selector, scope: scope)
        address.mElement = element
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func setScalarVolume(
        device: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement,
        value: Float32
    ) -> Bool {
        var address = propertyAddress(selector, scope: scope)
        address.mElement = element
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &address, &isSettable) == noErr,
              isSettable.boolValue else { return false }
        var mutableValue = value
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &mutableValue) == noErr
    }

    private func readMute(device: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool? {
        if let value = muteValue(device: device, scope: scope, element: kAudioObjectPropertyElementMain) {
            return value
        }
        if let value = muteValue(device: device, scope: scope, element: 1) {
            return value
        }
        return muteValue(device: device, scope: scope, element: 2)
    }

    @discardableResult
    private func writeMute(device: AudioObjectID, scope: AudioObjectPropertyScope, muted: Bool) -> Bool {
        if setMuteValue(device: device, scope: scope, element: kAudioObjectPropertyElementMain, muted: muted) {
            return true
        }
        let left = setMuteValue(device: device, scope: scope, element: 1, muted: muted)
        let right = setMuteValue(device: device, scope: scope, element: 2, muted: muted)
        return left || right
    }

    private func muteValue(
        device: AudioObjectID,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> Bool? {
        var address = propertyAddress(kAudioDevicePropertyMute, scope: scope)
        address.mElement = element
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    private func setMuteValue(
        device: AudioObjectID,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement,
        muted: Bool
    ) -> Bool {
        var address = propertyAddress(kAudioDevicePropertyMute, scope: scope)
        address.mElement = element
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &address, &isSettable) == noErr,
              isSettable.boolValue else { return false }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr
    }

    // MARK: - Process helpers

    @available(macOS 14.2, *)
    private func processedPID(objectID: AudioObjectID) -> Int32? {
        var address = propertyAddress(kAudioProcessPropertyPID)
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &pid) == noErr,
              pid > 0 else { return nil }
        return pid
    }

    @available(macOS 14.2, *)
    private func runningOutput(objectID: AudioObjectID) -> Bool {
        var address = propertyAddress(kAudioProcessPropertyIsRunningOutput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr else {
            return false
        }
        return value != 0
    }

    private func fallbackName(bundleID: String) -> String {
        guard let raw = bundleID.split(separator: ".").last else { return bundleID }
        return String(raw)
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .localizedCapitalized
    }

    private func stringProperty(objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var address = propertyAddress(selector)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }
        var raw: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &raw) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let cfString = raw?.takeRetainedValue() else { return nil }
        return cfString as String
    }
}
