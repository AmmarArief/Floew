import Carbon.HIToolbox
import Foundation
import os

public final class HotkeyManager {
    /// High 24 bits shared by every `HotkeyManager` signature; the low byte
    /// carries a per-manager counter. Carbon's `EventHotKeyID.signature` is
    /// only four bytes wide, so the manager identity has to fit beside the id.
    /// Floew creates two managers, and 255 is far more than the process can
    /// ever need.
    static let signaturePrefix: UInt32 = 0x464C_5700  // "FLW\0"

    private static let signatureLock = NSLock()
    private static var nextSignatureCounter: UInt8 = 1

    /// Never `0`: Carbon treats a zero signature as an unset id, and a manager
    /// must be distinguishable from every other manager in the process.
    static func allocateSignature() -> UInt32 {
        signatureLock.lock()
        defer { signatureLock.unlock() }
        let counter = nextSignatureCounter
        nextSignatureCounter = nextSignatureCounter == .max ? 1 : nextSignatureCounter &+ 1
        return signaturePrefix | UInt32(counter)
    }

    /// This manager's own namespace for `EventHotKeyID`s. Floew runs two
    /// managers (layout/workspace chords and general quick shortcuts); without
    /// distinct signatures both numbered hotkeys from `1`, and whichever
    /// Carbon handler ran first answered `noErr` for the other's hotkeys —
    /// those shortcuts silently never fired.
    let signature: UInt32

    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?
    private let log = Logger(subsystem: "com.ammar.Floew.core", category: "hotkey")

    public init() {
        self.signature = Self.allocateSignature()
    }

    public func register(
        uuid: UUID,
        keyCode: UInt32,
        modifiers: UInt32,
        handler: @escaping () -> Void
    ) {
        ensureEventHandlerInstalled()

        let hotKeyID = EventHotKeyID(signature: signature, id: nextID)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)

        guard status == noErr, let ref else {
            log.error("RegisterEventHotKey failed for \(uuid.uuidString, privacy: .public) status=\(status)")
            return
        }

        refs.append(ref)
        handlers[nextID] = handler
        nextID += 1
    }

    public func unregisterAll() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        handlers.removeAll()
    }

    /// `true` when `hotKeyID` was created by this manager. Carbon forwards
    /// every hotkey press in the process to every installed handler, so the
    /// handler must filter by signature before consuming the event.
    func owns(_ hotKeyID: EventHotKeyID) -> Bool {
        hotKeyID.signature == signature
    }

    private func ensureEventHandlerInstalled() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData = userData, let event = event else { return OSStatus(eventNotHandledErr) }
                var hkID = EventHotKeyID()
                let getStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                if getStatus != noErr { return getStatus }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                // Another manager's hotkey, or one this manager already
                // unregistered: decline the event so the owning handler runs.
                guard manager.owns(hkID), let handler = manager.handlers[hkID.id] else {
                    return OSStatus(eventNotHandledErr)
                }
                handler()
                return noErr
            },
            1,
            &spec,
            selfPtr,
            &eventHandler
        )
    }
}
