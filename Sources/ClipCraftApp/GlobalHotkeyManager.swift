import Carbon
import ClipCraftCore
import Foundation

@MainActor
final class GlobalHotkeyManager {
    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (@MainActor () -> Void)?
    private var activeShortcut: HotkeyShortcut?
    private var isSuspended: Bool = false

    private static let hotKeySignature: OSType = 0x434C_5043 // 'CLPC'
    private static let hotKeyID: UInt32 = 1

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func register(shortcut: HotkeyShortcut, onTrigger: @escaping @MainActor () -> Void) {
        tearDownRegistration()
        self.activeShortcut = shortcut
        self.onTrigger = onTrigger
        self.isSuspended = false
        installRegistration(for: shortcut)
    }

    func rebind(shortcut: HotkeyShortcut) {
        self.activeShortcut = shortcut
        guard !isSuspended, onTrigger != nil else { return }
        tearDownRegistration()
        installRegistration(for: shortcut)
    }

    func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        tearDownRegistration()
    }

    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        if let shortcut = activeShortcut, onTrigger != nil {
            installRegistration(for: shortcut)
        }
    }

    func unregister() {
        tearDownRegistration()
        onTrigger = nil
        activeShortcut = nil
        isSuspended = false
    }

    private func installRegistration(for shortcut: HotkeyShortcut) {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData in
                guard let eventRef, let userData else {
                    return OSStatus(eventNotHandledErr)
                }

                var incomingID = EventHotKeyID()
                let result = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &incomingID
                )
                guard result == noErr,
                      incomingID.signature == GlobalHotkeyManager.hotKeySignature,
                      incomingID.id == GlobalHotkeyManager.hotKeyID else {
                    return OSStatus(eventNotHandledErr)
                }

                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated {
                    manager.handleHotKeyTriggered()
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )

        guard status == noErr else { return }

        let hotKeyID = EventHotKeyID(
            signature: Self.hotKeySignature,
            id: Self.hotKeyID
        )
        RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func tearDownRegistration() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func handleHotKeyTriggered() {
        onTrigger?()
    }
}
