import Carbon.HIToolbox

/// Keyboard shortcuts that work in every app. macOS watches for them, so waiting for one costs nothing, and no permission is needed.
final class HotKeys {
    /// A test or a hidden copy leaves the keyboard alone.
    static var isAllowed: Bool { Events.mayUseTheMac(bundle: Bundle.main.bundleIdentifier, rehearsal: Rehearsal.quiet) }
    private var held: [EventHotKeyRef] = [], handler: EventHandlerRef?, keys: [String] = []
    /// What each of them does. The place in here is its number for macOS.
    private var actions: [String] = []
    private static let mark: OSType = 0x6b61_6c6f  // "kalo"

    /// These instead of the ones before.
    func use(_ all: [(keys: String, action: String)]) {
        guard Self.isAllowed, all.map(\.keys) != keys else { return }
        keys = all.map(\.keys)
        actions = all.map(\.action)
        held.forEach { UnregisterEventHotKey($0) }
        held = []
        for (number, one) in all.enumerated() {
            guard let key = Keys.hot(one.keys) else { continue }
            listen()
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(key.code, key.modifiers, EventHotKeyID(signature: Self.mark, id: UInt32(number)), GetEventDispatcherTarget(), 0, &ref)
            if let ref { held.append(ref) } else { NSLog("Kalon: macOS did not take the shortcut “\(one.keys)” (\(result))") }
        }
    }
    private func listen() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, me in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard let me, id.signature == HotKeys.mark else { return OSStatus(eventNotHandledErr) }
                Unmanaged<HotKeys>.fromOpaque(me).takeUnretainedValue().press(Int(id.id))
                return noErr
            }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    private func press(_ number: Int) { if actions.indices.contains(number) { Actions.perform(actions[number]) } }
    deinit {
        held.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
