import AppKit
import CoreAudio
import CoreMediaIO

/// Which apps use the microphone, the camera and, when asked for, the screen. None of this needs a permission.
///
/// The sound system tells who records. For the camera it only says "on", so the app's name comes from a line macOS writes
/// in its log for its own indicator. Screen recording has no event at all, so only that keeps a small log reader running.
final class PrivacySource: Source {
    static let shared = PrivacySource()
    @Published private(set) var listening: [String] = []
    @Published private(set) var camera = false
    /// The apps behind the camera. Empty for a moment after it turns on, while macOS is being asked.
    @Published private(set) var watching: [String] = []
    @Published private(set) var recording: [String] = []
    var watchesScreen = false { didSet { if running, watchesScreen != oldValue { followScreen() } } }

    private var system: [AudioListener] = [], devices: [AudioListener] = [], apps: [AudioListener] = [], again: DispatchWorkItem?
    private let cameras = CameraWatch()
    private var screen: LineProcess?

    override func start() {
        system = [
            AudioObject.system.listen(.init(kAudioHardwarePropertyDevices)) { [weak self] in self?.followDevices() },
            AudioObject.system.listen(.init(kAudioHardwarePropertyProcessObjectList)) { [weak self] in self?.followApps() },
        ]
        cameras.start { [weak self] in self?.soon() }
        followApps()
        followDevices()
        followScreen()
        if camera { nameCamera(since: "2h") }
    }
    override func stop() {
        system = []
        devices = []
        apps = []
        cameras.stop()
        again?.cancel()
        screen?.stop()
        screen = nil
        watching = []
        recording = []
    }

    private func followDevices() {
        devices = AudioObject.system.objects(.init(kAudioHardwarePropertyDevices))
            .filter { !$0.objects(.init(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)).isEmpty }
            .map { $0.listen(.init(kAudioDevicePropertyDeviceIsRunningSomewhere)) { [weak self] in self?.soon() } }
        read()
    }
    /// A second app that joins a microphone already in use changes nothing about the device, so each app is followed too.
    private func followApps() {
        apps = AudioObject.system.objects(.init(kAudioHardwarePropertyProcessObjectList)).map {
            $0.listen(.init(kAudioProcessPropertyIsRunningInput)) { [weak self] in self?.soon() }
        }
        soon()
    }
    /// Reads at once and again shortly after: the device can report a change just before the app does.
    private func soon() {
        read()
        again?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.read() }
        again = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    private func read() {
        guard running else { return }
        let now = (Self.listeners(), cameras.busy)
        guard now != (listening, camera) else { return }
        if now.1 != camera {
            watching = []
            if now.1 { nameCamera(since: "10s") }
        }
        (listening, camera) = now
        changed()
    }

    // MARK: names from macOS's log
    private func nameCamera(since: String) {
        // macOS writes its line a moment after the camera starts.
        for wait in [0.6, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, running, camera, watching.isEmpty else { return }
                run("/usr/bin/log", ["show", "--last", since, "--style", "ndjson", "--predicate", ActivityLog.query], limit: 20) { [weak self] data in
                    guard let self, running, camera, let names = data.split(separator: 10).compactMap({ ActivityLog.read(Data($0)) }).last?["cam"],
                        !names.isEmpty
                    else { return }
                    watching = names
                    changed()
                }
            }
        }
    }
    private func followScreen() {
        screen?.stop()
        screen = nil
        recording = []
        guard watchesScreen else { return }
        screen = LineProcess(.init(program: "/usr/bin/log", arguments: ["stream", "--style", "ndjson", "--predicate", ActivityLog.query])) { [weak self] line in
            guard let self, let now = ActivityLog.read(line) else { return }
            let names = now["scr"] ?? []
            if names != recording {
                recording = names
                changed()
            }
        }
        screen?.start()
    }

    private static func listeners() -> [String] {
        var names: [String] = []
        for app in AudioObject.system.objects(.init(kAudioHardwarePropertyProcessObjectList)) where app.flag(.init(kAudioProcessPropertyIsRunningInput)) == true
        {
            if app.text(.init(kAudioProcessPropertyBundleID))?.lowercased().hasPrefix("com.apple.corespeech") == true { continue }  // always listening for "Hey Siri"
            let name = AppName.of(app.get(.init(kAudioProcessPropertyPID), like: pid_t(0)) ?? 0)
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names
    }
}

/// The line macOS writes when an app starts or stops using a sensor: Active activity attributions changed to ["cam:us.zoom.xos", "mic:us.zoom.xos"]
enum ActivityLog {
    static let query = #"process == "ControlCenter" AND category == "sensor-indicators" AND eventMessage BEGINSWITH "Active activity attributions""#
    /// The names of the apps by sensor: "mic", "cam", "scr" or "loc".
    static func read(_ line: Data, name: (String) -> String = AppName.of(bundle:)) -> [String: [String]]? {
        guard let entry = try? JSONSerialization.jsonObject(with: line) as? Table, let text = entry["eventMessage"] as? String,
            let start = text.firstIndex(of: "["), let list = try? JSONSerialization.jsonObject(with: Data(text[start...].utf8)) as? [String]
        else { return nil }
        return list.reduce(into: [:]) { found, item in
            let parts = item.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return }
            let app = name(parts[1])
            if !found[parts[0], default: []].contains(app) { found[parts[0], default: []].append(app) }
        }
    }
}

/// What people call an app. A helper inside an app is named after the app.
enum AppName {
    static func of(_ pid: pid_t) -> String { program(pid).map(of(path:)) ?? "" }
    private static func program(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return NSRunningApplication(processIdentifier: pid)?.bundleURL?.path
            ?? (proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil)
    }
    /// The app a program belongs to. nil for one outside any app.
    static func path(_ pid: pid_t) -> String? { program(pid).flatMap { path in path.range(of: ".app").map { String(path[..<$0.upperBound]) } } }
    static func of(bundle: String) -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first, let url = app.bundleURL { return of(path: url.path) }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { return of(path: url.path) }
        // "com.superlogical.rex.server" is a helper of "com.superlogical.rex".
        let shorter = bundle.split(separator: ".").dropLast().joined(separator: ".")
        return shorter.split(separator: ".").count > 2 ? of(bundle: shorter) : bundle.split(separator: ".").last.map { $0.capitalized } ?? bundle
    }
    static func of(path: String) -> String {
        let app = path.range(of: ".app").map { String(path[..<$0.upperBound]) } ?? path
        return (((app as NSString).lastPathComponent) as NSString).deletingPathExtension
    }
}

/// Tells when any camera starts or stops, whichever app uses it.
final class CameraWatch {
    private var system: Listener?, each: [Listener] = []
    private static let everything = CMIOObjectID(kCMIOObjectSystemObject), inUse = Int(kCMIODevicePropertyDeviceIsRunningSomewhere)

    func start(_ heard: @escaping () -> Void) {
        system = Listener(Self.everything, kCMIOHardwarePropertyDevices) { [weak self] in
            self?.follow(heard)
            heard()
        }
        follow(heard)
    }
    func stop() {
        system = nil
        each = []
    }
    private func follow(_ heard: @escaping () -> Void) { each = Self.cameras.map { Listener($0, Self.inUse, heard) } }

    var busy: Bool {
        Self.cameras.contains { camera in
            var address = Self.address(Self.inUse)
            var on = UInt32(0)
            var used = UInt32(0)
            return CMIOObjectGetPropertyData(camera, &address, 0, nil, 4, &used, &on) == noErr && on != 0
        }
    }
    private static var cameras: [CMIOObjectID] {
        var address = address(kCMIOHardwarePropertyDevices)
        var size = UInt32(0)
        var used = UInt32(0)
        CMIOObjectGetPropertyDataSize(everything, &address, 0, nil, &size)
        guard size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        CMIOObjectGetPropertyData(everything, &address, 0, nil, size, &used, &ids)
        return ids
    }
    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private final class Listener {
        private let object: CMIOObjectID, ticket: Int
        private var address: CMIOObjectPropertyAddress
        init(_ object: CMIOObjectID, _ selector: Int, _ heard: @escaping () -> Void) {
            self.object = object
            address = CameraWatch.address(selector)
            ticket = Tickets.take(heard)
            CMIOObjectAddPropertyListener(object, &address, Self.call, Tickets.pointer(ticket))
        }
        deinit {
            CMIOObjectRemovePropertyListener(object, &address, Self.call, Tickets.pointer(ticket))
            Tickets.giveBack(ticket)
        }
        private static let call: CMIOObjectPropertyListenerProc = { _, _, _, ticket in
            Tickets.call(ticket)
            return noErr
        }
    }
}
