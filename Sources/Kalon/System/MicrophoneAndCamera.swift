import AppKit
import CoreAudio
import CoreMediaIO

/// Which apps use the microphone, the camera and, when asked for, the screen. None of this needs a permission.
///
/// The sound system tells who records. For the camera it only says "on", so the app's name comes from a line macOS writes
/// in its log for its own indicator. A small log reader runs only while the camera is on,
/// or all the time for those who want to see screen recording, which has no event at all.
final class PrivacySource: Source {
    static let shared = PrivacySource()
    @Published private(set) var listening: [String] = []
    @Published private(set) var camera = false
    /// The apps behind the camera. Empty for a moment after it turns on, while macOS is being asked.
    @Published private(set) var watching: [String] = []
    @Published private(set) var recording: [String] = []
    var watchesScreen = false { didSet { if running, watchesScreen != oldValue { followLog(since: "2h") } } }

    private var system: [AudioListener] = [], devices: [AudioListener] = [], apps: [AudioListener] = [], again: DispatchWorkItem?
    private let cameras = CameraWatch()
    private var log: LineProcess?, logged: [String: [String]]?

    override func start() {
        system = [
            AudioObject.system.listen(.init(kAudioHardwarePropertyDevices)) { [weak self] in self?.followDevices() },
            AudioObject.system.listen(.init(kAudioHardwarePropertyProcessObjectList)) { [weak self] in self?.followApps() },
        ]
        cameras.start { [weak self] in self?.soon() }
        followApps()
        followDevices()
        followLog(since: "2h")
    }
    override func stop() {
        system = []
        devices = []
        apps = []
        cameras.stop()
        again?.cancel()
        log?.stop()
        log = nil
        watching = []
        recording = []
        logged = nil  // at the next start the past is read again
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
        let switched = now.1 != camera
        (listening, camera) = now
        if switched { followLog(since: "10s") }
        changed()
    }

    // MARK: names from macOS's log
    /// Follows the log while there is a reason to, so an app that takes over the camera is named too.
    private func followLog(since: String) {
        guard camera || watchesScreen else {
            log?.stop()
            log = nil
            logged = nil
            name()
            return
        }
        name()
        guard log == nil else { return }
        log = LineProcess(.init(program: "/usr/bin/log", arguments: ["stream", "--style", "ndjson", "--predicate", ActivityLog.query])) { [weak self] line in
            if let now = ActivityLog.read(line) { self?.hear(now) }
        }
        log?.start()
        // What was written before that started, or while it did.
        for wait in [0.6, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, log != nil, logged == nil else { return }
                run("/usr/bin/log", ["show", "--last", since, "--style", "ndjson", "--predicate", ActivityLog.query], limit: 20) { [weak self] data in
                    guard let self, log != nil, logged == nil else { return }
                    if let last = data.split(separator: 10).compactMap({ ActivityLog.read(Data($0)) }).last { hear(last) }
                }
            }
        }
    }
    func hear(_ now: [String: [String]]) {
        logged = now
        name()
    }
    func name() {
        let new = (camera ? logged?["cam"] ?? [] : [], watchesScreen ? logged?["scr"] ?? [] : [])
        guard new != (watching, recording) else { return }
        (watching, recording) = new
        changed()
    }

    private static func listeners() -> [String] {
        var names: [String] = []
        for app in AudioObject.system.objects(.init(kAudioHardwarePropertyProcessObjectList)) where app.flag(.init(kAudioProcessPropertyIsRunningInput)) == true
        {
            if app.text(.init(kAudioProcessPropertyBundleID))?.lowercased().hasPrefix("com.apple.corespeech") == true { continue }  // always listening for "Hey Siri"
            let pid = app.get(.init(kAudioProcessPropertyPID), like: pid_t(0)) ?? 0
            if AppName.isOurs(pid) { continue }  // the helper for the volume of single apps takes their sound, which counts as recording
            let name = AppName.of(pid)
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
            let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end,
            let list = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String]
        else { return nil }
        return list.reduce(into: [:]) { found, item in
            let parts = item.split(separator: ":", maxSplits: 1).map(String.init)
            // Kalon looks at the screen only for a copy of the icons in the menu bar, or for a recording, which has its own red dot.
            guard parts.count == 2, parts != ["scr", AppName.kalon] else { return }
            let app = name(parts[1])
            if !found[parts[0], default: []].contains(app) { found[parts[0], default: []].append(app) }
        }
    }
}

/// What people call an app. A helper inside an app is named after the app.
enum AppName {
    static let kalon = "dev.kalon.Kalon"
    static func of(_ pid: pid_t) -> String { program(pid).map(of(path:)) ?? "" }
    private static func program(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let path =
            NSRunningApplication(processIdentifier: pid)?.bundleURL?.path
            ?? (proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil)
        // The sound of Safari and many others comes from a helper that belongs to macOS. macOS knows whom it works for.
        if let path, app(in: path) == nil, path.contains(".xpc/"), let owner = owner?(pid), owner > 0, owner != pid { return program(owner) }
        return path
    }
    private static let owner = PrivateCall.function(
        "/usr/lib/libSystem.B.dylib", "responsibility_get_pid_responsible_for_pid", as: (@convention(c) (pid_t) -> pid_t).self)
    static func isOurs(_ pid: pid_t) -> Bool {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == Bundle.main.executableURL?.real.path
    }
    /// The app a program belongs to. nil for one outside any app.
    static func path(_ pid: pid_t) -> String? { program(pid).flatMap(app(in:)) }
    /// The outermost app in a path. "com.apple.WebKit" is none.
    static func app(in path: String) -> String? { path.range(of: ".app(?=/|$)", options: .regularExpression).map { String(path[..<$0.upperBound]) } }
    static func of(bundle: String) -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first, let url = app.bundleURL { return of(path: url.path) }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { return of(path: url.path) }
        // "com.superlogical.rex.server" is a helper of "com.superlogical.rex".
        let shorter = bundle.split(separator: ".").dropLast().joined(separator: ".")
        return shorter.split(separator: ".").count > 2 ? of(bundle: shorter) : bundle.split(separator: ".").last.map { $0.capitalized } ?? bundle
    }
    static func of(path: String) -> String {
        let app = app(in: path) ?? path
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
        guard CMIOObjectGetPropertyData(everything, &address, 0, nil, size, &used, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))  // one may have gone in between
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
