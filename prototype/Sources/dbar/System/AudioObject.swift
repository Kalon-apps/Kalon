import CoreAudio
import Foundation

/// A plain face for one Core Audio object: the sound system itself, a device, or an app that uses sound.
struct AudioObject: Hashable {
    let id: AudioObjectID
    static let system = AudioObject(id: AudioObjectID(kAudioObjectSystemObject))

    /// Which property, and of which side of a device.
    struct Property {
        fileprivate var address: AudioObjectPropertyAddress
        init(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
            address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
    }

    func has(_ property: Property) -> Bool {
        var address = property.address
        return AudioObjectHasProperty(id, &address)
    }

    /// The property's value, or nil when this object does not have it. `like` gives the type.
    func get<T: BitwiseCopyable>(_ property: Property, like start: T) -> T? {
        var address = property.address
        var value = start
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &address), AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
    func flag(_ property: Property) -> Bool? { get(property, like: UInt32(0)).map { $0 != 0 } }

    func text(_ property: Property) -> String? {
        var address = property.address
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    func objects(_ property: Property) -> [AudioObject] {
        var address = property.address
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).map(AudioObject.init)
    }

    @discardableResult func set<T: BitwiseCopyable>(_ property: Property, to new: T) -> Bool {
        var address = property.address
        var value = new
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    /// Calls back on the main queue after every change, for as long as the listener is kept.
    func listen(_ property: Property, _ heard: @escaping () -> Void) -> AudioListener { AudioListener(self, property.address, heard) }
}

final class AudioListener {
    private let object: AudioObject, ticket: Int
    private var address: AudioObjectPropertyAddress

    fileprivate init(_ object: AudioObject, _ address: AudioObjectPropertyAddress, _ heard: @escaping () -> Void) {
        self.object = object
        self.address = address
        ticket = Tickets.take(heard)
        AudioObjectAddPropertyListener(object.id, &self.address, Self.call, Tickets.pointer(ticket))
    }
    deinit {
        AudioObjectRemovePropertyListener(object.id, &address, Self.call, Tickets.pointer(ticket))
        Tickets.giveBack(ticket)
    }

    private static let call: AudioObjectPropertyListenerProc = { _, _, _, ticket in
        Tickets.call(ticket)
        return noErr
    }
}

/// Lets a C function find the Swift code it should call.
///
/// Core Audio and the camera system can also take a Swift closure, but then never let go of it: Swift wraps the closure
/// anew each time, so "remove" does not recognise it, and every stop and start would leave another listener behind.
/// A number has no such problem. A call that arrives after the ticket was given back does nothing. Main queue only.
enum Tickets {
    private static var next = 1, heard: [Int: () -> Void] = [:]
    static var count: Int { heard.count }

    static func take(_ block: @escaping () -> Void) -> Int {
        defer { next += 1 }
        heard[next] = block
        return next
    }
    static func giveBack(_ ticket: Int) { heard[ticket] = nil }
    static func pointer(_ ticket: Int) -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: ticket) }
    static func call(_ pointer: UnsafeMutableRawPointer?) {
        let ticket = Int(bitPattern: pointer)
        DispatchQueue.main.async { heard[ticket]?() }
    }
}
