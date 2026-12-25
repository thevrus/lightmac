import AppKit
import Carbon.HIToolbox

/// ⌥⌘L from any app brings LightMac forward with the command bar open (Raycast's launcher key). Off until turned on in
/// Settings: a key taken from every app is the user's choice. It only opens: Clean and every removal stay on their
/// own buttons. Carbon's hot key needs no Accessibility permission.
@MainActor enum GlobalKey {
    static let title = "⌥⌘L"
    private static var key: EventHotKeyRef?
    private static var handler: EventHandlerRef?
    /// What the key does: set once at launch.
    static var pressed: (@MainActor () -> Void)?

    /// False when the key could not be taken (another app holds it exclusively): the switch goes back off.
    @discardableResult static func set(_ on: Bool) -> Bool {
        if on { return register() }
        unregister()
        return true
    }

    private static func register() -> Bool {
        guard key == nil else { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, _, _ in
                    // The application event target is called on the main thread.
                    MainActor.assumeIsolated { GlobalKey.pressed?() }
                    return noErr
                }, 1, &spec, nil, &handler)
        }
        // 'LMAC'
        let id = EventHotKeyID(signature: OSType(0x4C4D_4143), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(cmdKey | optionKey), id, GetApplicationEventTarget(), 0, &key)
        if status != noErr { key = nil }
        return status == noErr
    }

    private static func unregister() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }
}
