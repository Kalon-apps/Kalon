import AppKit

/// The volume and brightness keys. Kalon takes them before macOS does, so only Kalon's own pop-up appears.
/// If Kalon ever stops answering, macOS takes the keys back by itself.
final class MediaKeys {
    enum Key: Int {
        case volumeUp = 0
        case volumeDown = 1
        case brightnessUp = 2
        case brightnessDown = 3
        case mute = 7
    }
    private var tap: CFMachPort?, loop: CFRunLoopSource?
    /// Says whether it dealt with the key. Otherwise macOS gets it. `fine` is with ⇧⌥, for small steps.
    private let press: (Key, _ fine: Bool) -> Bool

    init?(_ press: @escaping (Key, Bool) -> Bool) {
        self.press = press
        guard !Rehearsal.quiet, AXIsProcessTrusted() else { return nil }
        let call: CGEventTapCallBack = { _, type, event, me in
            Unmanaged<MediaKeys>.fromOpaque(me!).takeUnretainedValue().hear(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << 14, callback: call,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return nil }
        loop = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes)
    }
    deinit {
        if let loop { CFRunLoopRemoveSource(CFRunLoopGetMain(), loop, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
    }

    private func hear(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let event = NSEvent(cgEvent: event), event.subtype.rawValue == 8, let (key, down) = Self.read(event.data1) else { return false }
        // The key that was taken going down must also be taken coming up.
        return down
            ? {
                taken = press(key, event.modifierFlags.isSuperset(of: [.shift, .option])) ? key : nil
                return taken != nil
            }() : taken == key
    }
    private var taken: Key?
    static func read(_ data: Int) -> (key: Key, down: Bool)? { Key(rawValue: (data >> 16) & 0xFFFF).map { ($0, (data >> 8) & 0xFF == 0x0A) } }
}
