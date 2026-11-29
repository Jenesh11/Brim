import Carbon.HIToolbox
import Foundation

/// System-wide keyboard shortcuts through Carbon's hot-key API, which needs no
/// Accessibility permission.
@MainActor
final class HotKeyCenter {
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?

    fileprivate static weak var current: HotKeyCenter?

    init() {
        HotKeyCenter.current = self
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else { return status }
            let id = hotKeyID.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { HotKeyCenter.current?.fire(id) }
            }
            return noErr
        }, 1, &eventType, nil, &handler)
    }

    func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        actions[id] = action
        guard references[id] == nil else { return }
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4252_494D), id: id) // 'BRIM'
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &reference)
        if status == noErr, let reference {
            references[id] = reference
        } else {
            Log.app.error("Couldn't register hot key \(id): \(status)")
        }
    }

    func unregister(id: UInt32) {
        if let reference = references.removeValue(forKey: id) {
            UnregisterEventHotKey(reference)
        }
        actions[id] = nil
    }

    private func fire(_ id: UInt32) {
        actions[id]?()
    }
}
