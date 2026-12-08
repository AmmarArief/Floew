import AppKit
import Foundation

// MARK: - MultitouchSupport ABI

/// Mirrors the private `MTTouch` record. Only `normalized.position`,
/// `fingerID`, and `timestamp` are read; the remaining fields keep the
/// struct layout aligned with the framework's.
nonisolated struct MTTouch {
    var normalized: MTVector
    var size: Int32
    var fingerID: Int32
    var handID: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var unknown1: Int32
    var density: Float
    var state: Int32
    var unknown2: Int32
    var timestamp: Double
}

nonisolated struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

nonisolated struct MTPoint {
    var x: Float
    var y: Float
}

private typealias MTContactCallbackFunction = @convention(c) (
    Int32,
    UnsafeMutableRawPointer?,
    Int32,
    Double,
    Int32
) -> Int32

private typealias MTDeviceCreateListFunction = @convention(c) () -> Unmanaged<CFMutableArray>?
private typealias MTRegisterContactFrameCallbackFunction = @convention(c) (
    UnsafeMutableRawPointer,
    MTContactCallbackFunction
) -> Int32
private typealias MTDeviceStartFunction = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
private typealias MTDeviceStopFunction = @convention(c) (UnsafeMutableRawPointer) -> Int32

// MARK: - Frame tracking

/// Owns the gesture state read by the MultitouchSupport C callback, which runs
/// on a framework thread. All state is serialized by `lock`.
nonisolated final class ThreeFingerTapRegistry: @unchecked Sendable {
    static let shared = ThreeFingerTapRegistry()

    fileprivate static let contactFrameCallback: MTContactCallbackFunction = { _, touches, count, timestamp, _ in
        ThreeFingerTapRegistry.shared.processFrame(
            count: Int(count),
            timestamp: timestamp,
            touches: touches
        )
        return 0
    }

    private static let maximumTapDuration: TimeInterval = 0.35
    private static let maximumTravel: Double = 0.08
    private static let maximumTouchCount = 32

    private let lock = NSLock()
    private weak var monitor: LyricsBarGestureMonitor?
    private var isTracking = false
    private var startTimestamp: TimeInterval = 0
    private var peakCount = 0
    private var travel: Double = 0
    private var lastPositions: [Int32: CGPoint] = [:]

    func setMonitor(_ monitor: LyricsBarGestureMonitor?) {
        lock.lock()
        self.monitor = monitor
        lock.unlock()
    }

    func reset() {
        lock.lock()
        isTracking = false
        peakCount = 0
        travel = 0
        lastPositions.removeAll()
        lock.unlock()
    }

    func processFrame(count: Int, timestamp: TimeInterval, touches: UnsafeMutableRawPointer?) {
        lock.lock()
        var didRecognize = false
        if count <= 0 {
            if isTracking {
                didRecognize = finishGesture(at: timestamp)
            }
        } else if let touches {
            track(count: min(count, Self.maximumTouchCount), timestamp: timestamp, touches: touches)
        }
        let target = didRecognize ? monitor : nil
        lock.unlock()

        guard let target else { return }
        Task { @MainActor in
            target.handleThreeFingerTap()
        }
    }

    private func track(count: Int, timestamp: TimeInterval, touches: UnsafeMutableRawPointer) {
        let points = touches.assumingMemoryBound(to: MTTouch.self)

        if !isTracking {
            isTracking = true
            startTimestamp = timestamp
            peakCount = count
            travel = 0
            lastPositions.removeAll()
        } else if count > peakCount {
            peakCount = count
        }

        var nextPositions: [Int32: CGPoint] = [:]
        nextPositions.reserveCapacity(count)
        for index in 0..<count {
            let touch = points[index]
            let position = CGPoint(
                x: Double(touch.normalized.position.x),
                y: Double(touch.normalized.position.y)
            )
            if let previous = lastPositions[touch.fingerID] {
                travel += hypot(position.x - previous.x, position.y - previous.y)
            }
            nextPositions[touch.fingerID] = position
        }
        lastPositions = nextPositions
    }

    private func finishGesture(at endTimestamp: TimeInterval) -> Bool {
        let duration = endTimestamp - startTimestamp
        let recognized = peakCount == 3
            && duration >= 0
            && duration <= Self.maximumTapDuration
            && travel < Self.maximumTravel

        isTracking = false
        peakCount = 0
        travel = 0
        lastPositions.removeAll()
        return recognized
    }
}

// MARK: - Monitor

/// Detects a short three-finger tap performed while the pointer sits on the
/// menu bar. Falls back to a middle-click on the menu bar when the private
/// MultitouchSupport framework is unavailable.
@MainActor
final class LyricsBarGestureMonitor {
    var onThreeFingerMenuBarTap: ((NSScreen?) -> Void)?

    private static let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    private static let debounceInterval: TimeInterval = 0.4

    private var frameworkHandle: UnsafeMutableRawPointer?
    private var devices: [UnsafeMutableRawPointer] = []
    private var deviceStopFunction: MTDeviceStopFunction?
    private var globalMouseMonitor: Any?
    private var lastTriggerDate = Date.distantPast
    private var isRunning = false

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        ThreeFingerTapRegistry.shared.setMonitor(self)
        installMultitouchDevices()
        installGlobalMouseMonitor()
    }

    func stop() {
        if let deviceStopFunction {
            for device in devices {
                _ = deviceStopFunction(device)
            }
        }
        devices.removeAll()
        deviceStopFunction = nil

        if let frameworkHandle {
            dlclose(frameworkHandle)
            self.frameworkHandle = nil
        }

        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }

        ThreeFingerTapRegistry.shared.setMonitor(nil)
        ThreeFingerTapRegistry.shared.reset()
        isRunning = false
    }

    // MARK: MultitouchSupport

    private func installMultitouchDevices() {
        guard let handle = dlopen(Self.frameworkPath, RTLD_NOW) else { return }
        guard let createListSymbol = dlsym(handle, "MTDeviceCreateList"),
              let registerCallbackSymbol = dlsym(handle, "MTRegisterContactFrameCallback"),
              let startDeviceSymbol = dlsym(handle, "MTDeviceStart"),
              let stopDeviceSymbol = dlsym(handle, "MTDeviceStop") else {
            dlclose(handle)
            return
        }

        let createList = unsafeBitCast(createListSymbol, to: MTDeviceCreateListFunction.self)
        let registerCallback = unsafeBitCast(
            registerCallbackSymbol,
            to: MTRegisterContactFrameCallbackFunction.self
        )
        let startDevice = unsafeBitCast(startDeviceSymbol, to: MTDeviceStartFunction.self)
        let stopDevice = unsafeBitCast(stopDeviceSymbol, to: MTDeviceStopFunction.self)

        guard let deviceList = createList()?.takeRetainedValue() else {
            dlclose(handle)
            return
        }

        let callback = ThreeFingerTapRegistry.contactFrameCallback
        let deviceCount = CFArrayGetCount(deviceList)
        for index in 0..<deviceCount {
            guard let rawDevice = CFArrayGetValueAtIndex(deviceList, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: rawDevice)
            _ = registerCallback(device, callback)
            _ = startDevice(device, 0)
            devices.append(device)
        }

        guard !devices.isEmpty else {
            dlclose(handle)
            return
        }

        frameworkHandle = handle
        deviceStopFunction = stopDevice
    }

    // MARK: Middle-click fallback

    private func installGlobalMouseMonitor() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
            guard event.buttonNumber == 2 else { return }
            Task { @MainActor in
                self?.handleMiddleClick()
            }
        }
    }

    private func handleMiddleClick() {
        guard let screen = menuBarScreenUnderCursor() else { return }
        trigger(with: screen)
    }

    func handleThreeFingerTap() {
        guard let screen = menuBarScreenUnderCursor() else { return }
        trigger(with: screen)
    }

    // MARK: Menu bar hit testing

    private func menuBarScreenUnderCursor() -> NSScreen? {
        let location = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            guard screen.frame.contains(location) else { continue }
            let menuBarHeight = max(28, screen.frame.maxY - screen.visibleFrame.maxY)
            if location.y >= screen.frame.maxY - menuBarHeight {
                return screen
            }
        }
        return nil
    }

    private func trigger(with screen: NSScreen) {
        let now = Date()
        guard now.timeIntervalSince(lastTriggerDate) >= Self.debounceInterval else { return }
        lastTriggerDate = now
        onThreeFingerMenuBarTap?(screen)
    }
}
