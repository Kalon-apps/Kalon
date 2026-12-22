import Carbon.HIToolbox

/// While it exists, the Escape key closes the open panel, whichever app has the keyboard. That app does not get the key, as with any menu.
final class EscapeKey {
    private static var pressed: () -> Void = {}
    private var key: EventHotKeyRef?, handler: EventHandlerRef?

    init(_ pressed: @escaping () -> Void) {
        Self.pressed = pressed
        guard !Rehearsal.quiet else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, _, _ in
                EscapeKey.pressed()
                return noErr
            }, 1, &kind, nil, &handler)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x6462_6172, id: 1), GetEventDispatcherTarget(), 0, &key)
    }
    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
