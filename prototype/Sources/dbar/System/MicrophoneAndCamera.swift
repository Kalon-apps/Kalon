import AppKit
import CoreAudio
import CoreMediaIO

/// Which apps are listening, and whether a camera is on. macOS tells anyone who asks, so this needs no permission.
final class PrivacySource: Source {
    static let shared = PrivacySource()
    @Published private(set) var listening: [String] = []
    @Published private(set) var camera = false

    private var system: [AudioListener] = [], microphones: [AudioListener] = [], again: DispatchWorkItem?

    private let cameras = CameraWatch()

    override func start() {
        system = [AudioObject.system.listen(.init(kAudioHardwarePropertyDevices)) { [weak self] in self?.follow() },
                  AudioObject.system.listen(.init(kAudioHardwarePropertyProcessObjectList)) { [weak self] in self?.soon() }]
        cameras.start { [weak self] in self?.soon() }
        follow()
    }
    override func stop() { system = []; microphones = []; cameras.stop(); again?.cancel() }

    private func follow() {
        microphones = AudioObject.system.objects(.init(kAudioHardwarePropertyDevices))
            .filter { !$0.objects(.init(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)).isEmpty }
            .map { $0.listen(.init(kAudioDevicePropertyDeviceIsRunningSomewhere)) { [weak self] in self?.soon() } }
        read()
    }
    /// Reads at once and again shortly after: the device can report a change just before the app does.
    private func soon() {
        read(); again?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.read() }
        again = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    private func read() {
        guard running else { return }
        let new = (Self.listeners(), cameras.busy)
        guard new != (listening, camera) else { return }
        (listening, camera) = new
        changed()
    }

    private static func listeners() -> [String] {
        var names: [String] = []
        for app in AudioObject.system.objects(.init(kAudioHardwarePropertyProcessObjectList)) where app.flag(.init(kAudioProcessPropertyIsRunningInput)) == true {
            if app.text(.init(kAudioProcessPropertyBundleID))?.lowercased().hasPrefix("com.apple.corespeech") == true { continue }   // always listening for "Hey Siri"
            let name = appName(app.get(.init(kAudioProcessPropertyPID), like: pid_t(0)) ?? 0)
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names
    }
    /// A helper inside an app is named after the app.
    private static func appName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let path = NSRunningApplication(processIdentifier: pid)?.bundleURL?.path ?? (proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : "")
        let app = path.range(of: ".app").map { String(path[..<$0.upperBound]) } ?? path
        return (((app as NSString).lastPathComponent) as NSString).deletingPathExtension
    }
}

/// Tells when any camera starts or stops, whichever app uses it.
final class CameraWatch {
    private var system: Listener?, each: [Listener] = []
    private static let everything = CMIOObjectID(kCMIOObjectSystemObject), inUse = Int(kCMIODevicePropertyDeviceIsRunningSomewhere)

    func start(_ heard: @escaping () -> Void) {
        system = Listener(Self.everything, kCMIOHardwarePropertyDevices) { [weak self] in self?.follow(heard); heard() }
        follow(heard)
    }
    func stop() { system = nil; each = [] }
    private func follow(_ heard: @escaping () -> Void) { each = Self.cameras.map { Listener($0, Self.inUse, heard) } }

    var busy: Bool {
        Self.cameras.contains { camera in
            var address = Self.address(Self.inUse), on = UInt32(0), used = UInt32(0)
            return CMIOObjectGetPropertyData(camera, &address, 0, nil, 4, &used, &on) == noErr && on != 0
        }
    }
    private static var cameras: [CMIOObjectID] {
        var address = address(kCMIOHardwarePropertyDevices), size = UInt32(0), used = UInt32(0)
        CMIOObjectGetPropertyDataSize(everything, &address, 0, nil, &size); guard size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        CMIOObjectGetPropertyData(everything, &address, 0, nil, size, &used, &ids); return ids
    }
    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private final class Listener {
        private let object: CMIOObjectID, ticket: Int
        private var address: CMIOObjectPropertyAddress
        init(_ object: CMIOObjectID, _ selector: Int, _ heard: @escaping () -> Void) {
            self.object = object; address = CameraWatch.address(selector); ticket = Tickets.take(heard)
            CMIOObjectAddPropertyListener(object, &address, Self.call, Tickets.pointer(ticket))
        }
        deinit { CMIOObjectRemovePropertyListener(object, &address, Self.call, Tickets.pointer(ticket)); Tickets.giveBack(ticket) }
        private static let call: CMIOObjectPropertyListenerProc = { _, _, _, ticket in Tickets.call(ticket); return noErr }
    }
}
