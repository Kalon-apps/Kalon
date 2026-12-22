import AppKit
import CoreAudio
import CoreLocation
import CoreMediaIO
import CoreWLAN
import IOBluetooth
import IOKit.ps

enum Topic: String, CaseIterable { case workspaces, music, battery, wifi, bluetooth, volume, app, clock, script, tray, brightness, privacy }

struct Workspace: Equatable { var number: Int; var name: String; var focused: Bool; var windows: Int }
struct Music { var title = "", artist = "", album = "", bundle = "", playing = false, duration = 0.0, elapsed = 0.0, stamp = Date(), art: NSImage?
    func position(_ now: Date) -> Double { min(duration, elapsed + (playing ? now.timeIntervalSince(stamp) : 0)) }
}
struct Battery { var percent = 0, charging = false, plugged = false, minutes = -1 }
struct Wifi { var on = false, connected = false, name: String?, rssi = 0, rate = 0.0 }
struct BTDevice: Identifiable { var id: String; var name: String; var connected: Bool; var battery: Int? }
struct Privacy: Equatable { var mic: [String] = [], camera = false }
struct Input: Identifiable, Equatable { var id: AudioObjectID; var name: String }
/// The microphone itself: which one, how loud, muted or not.
struct Mic: Equatable { var inputs: [Input] = [], current: AudioObjectID = 0, level: Float?, muted: Bool? }
struct ScriptOutput { var text = "", icon: String?, color: String?, panel: [Table] = [], problem: String? }

/// Everything the bar knows. Sources write here; widgets and panels read.
final class Store: ObservableObject {
    static let shared = Store()
    @Published var workspaces: [Workspace] = []
    @Published var music: Music?
    @Published var battery: Battery?
    @Published var wifi = Wifi()
    @Published var btOn = false
    @Published var btDevices: [BTDevice] = []
    @Published var volume: Float = 0
    @Published var muted = false
    @Published var privacy = Privacy()
    @Published var mic = Mic()
    @Published var brightness: Float = 0
    @Published var app: NSRunningApplication?
    @Published var scripts: [String: ScriptOutput] = [:]
    @Published var tray: [TrayItem] = []
    var listener: (Topic) -> Void = { _ in }
    func changed(_ t: Topic) { listener(t) }
    /// The looks, palettes and extensions that come with dbar live in the settings app.
    static let shelf: URL = {
        let own = Bundle.main.resourceURL!.appendingPathComponent("store")
        return FileManager.default.fileExists(atPath: own.path) ? own : Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("dbar Settings.app/Contents/Resources/store")
    }()
    /// Copies something from the shelf to the settings folder if it is not there yet. false when there is no such thing.
    @discardableResult static func fetch(_ p: String, into dir: URL) -> Bool {
        let to = dir.appendingPathComponent(p), f = FileManager.default; if p.contains("..") { return false }; if f.fileExists(atPath: to.path) { return true }
        try? f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); return (try? f.copyItem(at: shelf.appendingPathComponent(p), to: to)) != nil
    }
}

protocol Source: AnyObject { func start(); func stop() }

/// A long-running helper that reports by printing lines. Restarts if it dies.
final class LineProcess {
    private var process: Process?, buffer = Data(), wanted = false
    let launch: String, args: [String], onLine: (Data) -> Void
    var extra: [String: String] = [:], errors: URL?, onFail: ((Int) -> Void)?      // extensions only
    private var input: Pipe?, failures = 0
    static var environment: [String: String] = {
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:" + (e["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        return e
    }()
    init(_ launch: String, _ args: [String], onLine: @escaping (Data) -> Void) { self.launch = launch; self.args = args; self.onLine = onLine }
    func start() {
        guard process == nil else { return }
        wanted = true
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: launch); p.arguments = args; p.environment = Self.environment.merging(extra) { $1 }
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        if let e = errors { FileManager.default.createFile(atPath: e.path, contents: nil); p.standardError = FileHandle(forWritingAtPath: e.path); input = Pipe(); p.standardInput = input }
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.feed(d) }
        }
        p.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                guard let self, self.process === p, self.wanted, self.errors != nil, ended.terminationStatus != 0 else { return }
                self.failures += 1; self.onFail?(self.failures)
            }
            let wait = min(300, 2 * pow(4, Double(max(0, (self?.failures ?? 0)))))          // a broken extension is retried less and less often
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                guard let self, self.process === p else { return }
                self.process = nil; if self.wanted { self.start() }
            }
        }
        do { try p.run(); process = p } catch { NSLog("dbar: cannot start \(launch): \(error)") }
    }
    private func feed(_ d: Data) {
        guard wanted else { return }
        buffer.append(d)
        while let n = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<n)
            buffer.removeSubrange(buffer.startIndex...n)
            if !line.isEmpty { onLine(line) }
        }
    }
    func send(_ line: Data) { if process?.isRunning == true { try? input?.fileHandleForWriting.write(contentsOf: line + [10]) } }
    func stop() { wanted = false; process?.terminate(); process = nil; buffer = Data() }
}

func run(_ launch: String, _ args: [String], done: ((Data) -> Void)? = nil) {
    DispatchQueue.global(qos: .userInitiated).async {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: launch); p.arguments = args; p.environment = LineProcess.environment
        p.standardOutput = done == nil ? FileHandle.nullDevice : pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        guard let done else { p.waitUntilExit(); return }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        DispatchQueue.main.async { done(d) }
    }
}

// MARK: workspaces (OmniWM)
final class WorkspaceSource: Source {
    static let tool = "/opt/homebrew/bin/omniwmctl"
    private lazy var stream = LineProcess(Self.tool, ["subscribe", "workspace-bar", "--reconnect", "--format", "ndjson"]) { line in
        guard let j = try? JSONSerialization.jsonObject(with: line) as? Table,
              let monitors = j.get(["result", "payload", "monitors"]) as? [Table] else { return }
        let list = monitors.flatMap { $0["workspaces"] as? [Table] ?? [] }.map {
            Workspace(number: $0["number"] as? Int ?? 0, name: $0["displayName"] as? String ?? "?",
                      focused: $0["isFocused"] as? Bool ?? false, windows: ($0["windows"] as? [Any])?.count ?? 0)
        }.sorted { $0.number < $1.number }
        if list != Store.shared.workspaces { Store.shared.workspaces = list; Store.shared.changed(.workspaces) }
    }
    func start() { stream.start() }
    func stop() { stream.stop() }
}

// MARK: brightness of the built-in screen (unofficial system call; there is no official one)
final class BrightnessSource: Source {
    static let shared = BrightnessSource()
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private var running = false
    private static func call<T>(_ n: String, _: T.Type) -> T? { dlsym(library, n).map { unsafeBitCast($0, to: T.self) } }
    private var display: CGDirectDisplayID { NSScreen.screens.compactMap { $0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID() }
    typealias Callback = @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void
    func start() {
        guard !running else { return }; running = true
        let heard: Callback = { _, _, _, _, _ in DispatchQueue.main.async { BrightnessSource.shared.read() } }
        _ = Self.call("DisplayServicesRegisterForBrightnessChangeNotifications", (@convention(c) (UInt32, UInt32, Callback) -> Int32).self)?(display, display, heard)
        read()
    }
    func stop() {
        guard running else { return }; running = false
        _ = Self.call("DisplayServicesUnregisterForBrightnessChangeNotifications", (@convention(c) (UInt32, UInt32) -> Int32).self)?(display, display)
    }
    private func read() {
        var v = Float(0)
        guard Self.call("DisplayServicesGetBrightness", (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)?(display, &v) == 0, v != Store.shared.brightness else { return }
        Store.shared.brightness = v; Store.shared.changed(.brightness)
    }
    func set(_ v: Float) {
        _ = Self.call("DisplayServicesSetBrightness", (@convention(c) (UInt32, Float) -> Int32).self)?(display, max(0.02, min(1, v))); read()
    }
}

// MARK: music. Either one chosen player (default Spotify), or whatever is playing.
final class MusicSource: Source {
    /// An app's bundle identifier, or "any".
    static var player = "com.spotify.client"
    private var tokens: [(NotificationCenter, Any)] = []
    static let script = Bundle.main.resourceURL!.appendingPathComponent("mediaremote-adapter.pl").path
    static let framework = Bundle.main.resourceURL!.appendingPathComponent("MediaRemoteAdapter.framework").path
    static func send(_ command: Int) {
        if player == "com.spotify.client" { tell(command == 4 ? "next track" : command == 5 ? "previous track" : "playpause"); return }
        run("/usr/bin/perl", [script, framework, "send", "\(command)"])
    }
    private static func tell(_ s: String) { run("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to \(s)"]) }
    static func seek(_ seconds: Double) {
        if player == "com.spotify.client" { tell("set player position to \(seconds)"); return }
        run("/usr/bin/perl", [script, framework, "seek", "\(Int(seconds * 1_000_000))"])
    }
    private lazy var stream = LineProcess("/usr/bin/perl", [Self.script, Self.framework, "stream", "--no-diff", "--debounce=80"]) { line in
        if let j = try? JSONSerialization.jsonObject(with: line) as? Table, let p = j["payload"] as? Table { MusicSource.accept(p) }
    }
    private static func accept(_ p: Table) {
        let s = Store.shared
        guard let title = p["title"] as? String else { s.music = nil; s.changed(.music); return }
        var m = Music()
        m.title = title; m.artist = p["artist"] as? String ?? ""; m.album = p["album"] as? String ?? ""
        m.bundle = p["parentApplicationBundleIdentifier"] as? String ?? p["bundleIdentifier"] as? String ?? ""
        m.playing = p["playing"] as? Bool ?? false
        m.duration = p["duration"] as? Double ?? 0; m.elapsed = p["elapsedTime"] as? Double ?? 0
        if let t = p["timestamp"] as? String, let d = ISO8601DateFormatter().date(from: t) { m.stamp = d }
        if let b = p["artworkData"] as? String, let d = Data(base64Encoded: b, options: .ignoreUnknownCharacters) { m.art = thumbnail(d) }
        else if let old = s.music, old.title == m.title { m.art = old.art }
        s.music = m; s.changed(.music)
    }
    static func thumbnail(_ d: Data) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil), let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240] as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    }
    /// One player: no helper stays running. Spotify announces each change; then its details are read once.
    func start() {
        if Self.player == "any" { stream.start(); return }
        guard tokens.isEmpty else { return }
        let d = DistributedNotificationCenter.default(), w = NSWorkspace.shared.notificationCenter
        tokens.append((d, d.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] _ in
            for wait in [0.15, 1.2] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self?.read() } }     // artwork arrives a little later
        }))
        tokens.append((w, w.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.player { Self.accept([:]) }
        }))
        read()
    }
    private func read() {
        guard !tokens.isEmpty, !NSRunningApplication.runningApplications(withBundleIdentifier: Self.player).isEmpty else { return }
        run("/usr/bin/perl", [Self.script, Self.framework, "get", "--bundle-id=\(Self.player)"]) { data in
            Self.accept((try? JSONSerialization.jsonObject(with: data) as? [Table])?.first ?? [:])
        }
    }
    func stop() { stream.stop(); tokens.forEach { $0.0.removeObserver($0.1) }; tokens = []; Store.shared.music = nil }
}

// MARK: battery
final class BatterySource: Source {
    private var source: CFRunLoopSource?
    func start() {
        guard source == nil else { return }
        source = IOPSNotificationCreateRunLoopSource({ _ in BatterySource.read() }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes); Self.read()
    }
    func stop() { if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }; source = nil }
    static func read() {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        guard let ps = list.first, let d = IOPSGetPowerSourceDescription(blob, ps).takeUnretainedValue() as? Table else { return }
        let charging = d[kIOPSIsChargingKey] as? Bool ?? false
        Store.shared.battery = Battery(percent: d[kIOPSCurrentCapacityKey] as? Int ?? 0, charging: charging,
            plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
            minutes: d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1)
        Store.shared.changed(.battery)
    }
}

// MARK: microphone and camera
/// Which apps are listening and whether a camera is on. macOS tells anyone who asks; no permission is needed and nothing is polled.
final class PrivacySource: Source {
    static let shared = PrivacySource()
    private var running = false, mics: [AudioObjectID] = [], cameras: [CMIOObjectID] = [], later: DispatchWorkItem?
    private let system = AudioObjectID(kAudioObjectSystemObject), cameraSystem = CMIOObjectID(kCMIOObjectSystemObject)
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.soon() }
    private lazy var devices: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach() }
    private lazy var cameraChanged: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.soon() }
    private lazy var cameraDevices: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach() }
    private func a(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: 0) }
    private func c(_ s: Int) -> CMIOObjectPropertyAddress { CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(s), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: 0) }
    private static let cameraBusy = Int(kCMIODevicePropertyDeviceIsRunningSomewhere)

    func start() {
        guard !running else { return }; running = true
        for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyProcessObjectList] { var p = a(s); AudioObjectAddPropertyListenerBlock(system, &p, .main, s == kAudioHardwarePropertyDevices ? devices : changed) }
        var p = c(kCMIOHardwarePropertyDevices); CMIOObjectAddPropertyListenerBlock(cameraSystem, &p, .main, cameraDevices); attach()
    }
    func stop() {
        guard running else { return }; running = false; detach(); later?.cancel()
        for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyProcessObjectList] { var p = a(s); AudioObjectRemovePropertyListenerBlock(system, &p, .main, s == kAudioHardwarePropertyDevices ? devices : changed) }
        var p = c(kCMIOHardwarePropertyDevices); CMIOObjectRemovePropertyListenerBlock(cameraSystem, &p, .main, cameraDevices)
    }
    private func detach() {
        for d in mics { var p = a(kAudioDevicePropertyDeviceIsRunningSomewhere); AudioObjectRemovePropertyListenerBlock(d, &p, .main, changed) }
        for d in cameras { var p = c(Self.cameraBusy); CMIOObjectRemovePropertyListenerBlock(d, &p, .main, cameraChanged) }
        mics = []; cameras = []
    }
    private func attach() {
        detach()
        mics = list(system, kAudioHardwarePropertyDevices).filter { d in var p = a(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), n = UInt32(0); return AudioObjectGetPropertyDataSize(d, &p, 0, nil, &n) == 0 && n > 0 }
        for d in mics { var p = a(kAudioDevicePropertyDeviceIsRunningSomewhere); AudioObjectAddPropertyListenerBlock(d, &p, .main, changed) }
        var p = c(kCMIOHardwarePropertyDevices), n = UInt32(0), used = UInt32(0); CMIOObjectGetPropertyDataSize(cameraSystem, &p, 0, nil, &n)
        cameras = [CMIOObjectID](repeating: 0, count: Int(n) / 4); if n > 0 { CMIOObjectGetPropertyData(cameraSystem, &p, 0, nil, n, &used, &cameras) }
        for d in cameras { var p = c(Self.cameraBusy); CMIOObjectAddPropertyListenerBlock(d, &p, .main, cameraChanged) }
        read()
    }
    private func list(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> [AudioObjectID] {
        var p = a(s), n = UInt32(0); AudioObjectGetPropertyDataSize(o, &p, 0, nil, &n); guard n > 0 else { return [] }
        var l = [AudioObjectID](repeating: 0, count: Int(n) / 4); AudioObjectGetPropertyData(o, &p, 0, nil, &n, &l); return Array(l.prefix(Int(n) / 4))
    }
    // The microphone's own settings. Read when its panel is open, and after every change.
    private func value<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ start: T) -> T? {
        var p = a(s, scope), v = start, n = UInt32(MemoryLayout<T>.size); return AudioObjectHasProperty(o, &p) && AudioObjectGetPropertyData(o, &p, 0, nil, &n, &v) == 0 ? v : nil
    }
    private func put<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ new: T) { var p = a(s, scope), v = new; AudioObjectSetPropertyData(o, &p, 0, nil, UInt32(MemoryLayout<T>.size), &v); readMic() }
    private static let main = AudioObjectPropertySelector(0x766D7663)      // 'vmvc': the level System Settings shows
    func readMic() {
        var m = Mic(); m.current = value(system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioObjectID(0)) ?? 0
        for d in list(system, kAudioHardwarePropertyDevices) {
            var p = a(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), n = UInt32(0); guard AudioObjectGetPropertyDataSize(d, &p, 0, nil, &n) == 0, n > 0 else { continue }
            if value(d, kAudioDevicePropertyIsHidden, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1 { continue }
            var s: Unmanaged<CFString>?; p = a(kAudioObjectPropertyName); n = 8; AudioObjectGetPropertyData(d, &p, 0, nil, &n, &s)
            let name = s?.takeRetainedValue() as String? ?? "Microphone"; if !name.hasPrefix("CADefaultDevice") { m.inputs.append(Input(id: d, name: name)) }
        }
        m.level = value(m.current, Self.main, kAudioObjectPropertyScopeInput, Float(0)); m.muted = value(m.current, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, UInt32(0)).map { $0 != 0 }
        if m != Store.shared.mic { Store.shared.mic = m }
    }
    func use(_ d: AudioObjectID) { put(system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, d) }
    func level(_ v: Float) { put(Store.shared.mic.current, Self.main, kAudioObjectPropertyScopeInput, v) }
    func mute(_ on: Bool) { put(Store.shared.mic.current, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, UInt32(on ? 1 : 0)) }

    /// Reads at once and again shortly after: the device can report a change just before the app does.
    private func soon() { read(); later?.cancel(); let w = DispatchWorkItem { [weak self] in self?.read() }; later = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w) }
    private func read() {
        guard running else { return }
        var new = Privacy()
        for o in list(system, kAudioHardwarePropertyProcessObjectList) {
            var p = a(kAudioProcessPropertyIsRunningInput), v = UInt32(0), n = UInt32(4)
            guard AudioObjectGetPropertyData(o, &p, 0, nil, &n, &v) == 0, v != 0 else { continue }
            var pid = pid_t(0); p = a(kAudioProcessPropertyPID); n = 4; AudioObjectGetPropertyData(o, &p, 0, nil, &n, &pid)
            var b: Unmanaged<CFString>?; p = a(kAudioProcessPropertyBundleID); n = 8; AudioObjectGetPropertyData(o, &p, 0, nil, &n, &b)
            let bundle = b?.takeRetainedValue() as String? ?? ""
            if bundle.hasPrefix("com.apple.CoreSpeech") || bundle.hasPrefix("com.apple.corespeech") { continue }        // always listening for "Hey Siri"
            // A helper inside an app is named after the app.
            let path = NSRunningApplication(processIdentifier: pid)?.bundleURL?.path ?? Self.path(pid), app = path.range(of: ".app").map { String(path[..<$0.upperBound]) }
            let name = app.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? (path as NSString).lastPathComponent
            if !name.isEmpty, !new.mic.contains(name) { new.mic.append(name) }
        }
        for d in cameras { var p = c(Self.cameraBusy), v = UInt32(0), used = UInt32(0); if CMIOObjectGetPropertyData(d, &p, 0, nil, 4, &used, &v) == 0, v != 0 { new.camera = true } }
        if new != Store.shared.privacy { Store.shared.privacy = new; Store.shared.changed(.privacy) }
    }
    private static func path(_ pid: pid_t) -> String { var b = [CChar](repeating: 0, count: 4096); return proc_pidpath(pid, &b, 4096) > 0 ? String(cString: b) : "" }
}

// MARK: Wi-Fi
final class WifiSource: NSObject, Source, CWEventDelegate, CLLocationManagerDelegate {
    static let shared = WifiSource()
    private let client = CWWiFiClient.shared(), location = CLLocationManager()
    var canSeeName: Bool { [.authorizedAlways, .authorized].contains(location.authorizationStatus) }
    func start() {
        client.delegate = self; location.delegate = self
        for e: CWEventType in [.powerDidChange, .ssidDidChange, .linkDidChange, .linkQualityDidChange] { try? client.startMonitoringEvent(with: e) }
        read()
    }
    func stop() { try? client.stopMonitoringAllEvents() }
    func read() {
        guard let i = client.interface() else { return }
        let on = i.powerOn(), rate = on ? i.transmitRate() : 0
        Store.shared.wifi = Wifi(on: on, connected: rate > 0, name: i.ssid(), rssi: i.rssiValue(), rate: rate)
        Store.shared.changed(.wifi)
    }
    func askForName() {
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!) }
    }
    func toggle() { if let i = client.interface() { try? i.setPower(!i.powerOn()) } }
    private func later() { DispatchQueue.main.async { self.read() } }
    func powerStateDidChangeForWiFiInterface(withName: String) { later() }
    func ssidDidChangeForWiFiInterface(withName: String) { later() }
    func linkDidChangeForWiFiInterface(withName: String) { later() }
    func linkQualityDidChangeForWiFiInterface(withName: String, rssi: Int, transmitRate: Double) { later() }
    func locationManagerDidChangeAuthorization(_: CLLocationManager) { later() }
}

// MARK: Bluetooth
final class BluetoothSource: NSObject, Source {
    static let shared = BluetoothSource()
    private var token: IOBluetoothUserNotification?, watched: [String: IOBluetoothUserNotification] = [:]
    func start() {
        guard token == nil else { return }
        token = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        for n in [NSNotification.Name.IOBluetoothHostControllerPoweredOn, .IOBluetoothHostControllerPoweredOff] {
            NotificationCenter.default.addObserver(self, selector: #selector(power), name: n, object: nil)
        }
        read()
    }
    func stop() {
        token?.unregister(); token = nil; watched.values.forEach { $0.unregister() }; watched = [:]
        NotificationCenter.default.removeObserver(self)
    }
    @objc private func power() { read() }
    @objc private func connected(_: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let id = device.addressString, watched[id] == nil {
            watched[id] = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        }
        read()
    }
    @objc private func disconnected(_ n: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        n.unregister(); if let id = device.addressString { watched[id] = nil }; read()
    }
    func read() {
        let s = Store.shared
        s.btOn = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        s.btDevices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).map { d in
            var level: Int?
            for key in ["batteryPercentSingle", "batteryPercentCombined", "batteryPercentLeft"] where d.responds(to: Selector(key)) {
                if let v = d.value(forKey: key) as? Int, v > 0 { level = v; break }
            }
            return BTDevice(id: d.addressString ?? UUID().uuidString, name: d.name ?? "Unknown", connected: d.isConnected(), battery: level)
        }.sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
        s.changed(.bluetooth)
    }
    func toggle() {
        typealias F = @convention(c) (Int32) -> Void
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOBluetoothPreferenceSetControllerPowerState") else { return }
        unsafeBitCast(p, to: F.self)(Store.shared.btOn ? 0 : 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.read() }
    }
    func toggle(device id: String) {
        DispatchQueue.global().async {
            guard let d = IOBluetoothDevice(addressString: id) else { return }
            _ = d.isConnected() ? d.closeConnection() : d.openConnection()
            DispatchQueue.main.async { self.read() }
        }
    }
}

// MARK: volume
final class VolumeSource: Source {
    static let shared = VolumeSource()
    private var device = AudioObjectID(kAudioObjectUnknown), running = false
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.read() }
    private lazy var deviceChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach() }
    private static let level = AudioObjectPropertySelector(0x766D7663) // 'vmvc': the volume the keyboard keys change
    private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    func start() {
        guard !running else { return }; running = true
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, deviceChanged); attach()
    }
    func stop() {
        guard running else { return }; running = false; detach()
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, deviceChanged)
    }
    private func detach() { for s in [Self.level, kAudioDevicePropertyMute] { var a = address(s); AudioObjectRemovePropertyListenerBlock(device, &a, .main, changed) } }
    private func attach() {
        detach()
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal), size = UInt32(4)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &device)
        for s in [Self.level, kAudioDevicePropertyMute] { var a = address(s); AudioObjectAddPropertyListenerBlock(device, &a, .main, changed) }
        read()
    }
    private func read() {
        var a = address(Self.level), v = Float(0), size = UInt32(4); AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
        var b = address(kAudioDevicePropertyMute), m = UInt32(0); size = 4; AudioObjectGetPropertyData(device, &b, 0, nil, &size, &m)
        Store.shared.volume = v; Store.shared.muted = m != 0; Store.shared.changed(.volume)
    }
    func set(_ v: Float) {
        var a = address(Self.level), v = max(0, min(1, v)); AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
        if Store.shared.muted, v > 0 { mute(false) }
    }
    func mute(_ on: Bool) { var a = address(kAudioDevicePropertyMute), m = UInt32(on ? 1 : 0); AudioObjectSetPropertyData(device, &a, 0, nil, 4, &m) }
}

// MARK: active app
final class AppSource: Source {
    private var token: Any?
    func start() {
        guard token == nil else { return }
        Store.shared.app = NSWorkspace.shared.frontmostApplication
        token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
            Store.shared.app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication; Store.shared.changed(.app)
        }
    }
    func stop() { if let t = token { NSWorkspace.shared.notificationCenter.removeObserver(t) }; token = nil }
}

// MARK: clock. Wakes exactly when the shown text can change: each minute, or each second if seconds are shown.
final class ClockSource: Source {
    static var showsSeconds = false
    private var timer: Timer?, token: Any?
    func start() {
        if token == nil {
            token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.tick() }
        }
        tick()
    }
    private func tick() {
        Store.shared.changed(.clock); timer?.invalidate()
        let step = Self.showsSeconds ? 1.0 : 60.0, now = Date().timeIntervalSince1970
        timer = Timer(fire: Date(timeIntervalSince1970: (floor(now / step) + 1) * step + 0.005), interval: 0, repeats: false) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }
    func stop() { timer?.invalidate(); timer = nil; if let t = token { NSWorkspace.shared.notificationCenter.removeObserver(t) }; token = nil }
}

// MARK: custom widgets
final class ScriptSource: Source {
    let name: String, command: String, every: Double, dir: URL, streaming: Bool
    private var timer: Timer?, stream: LineProcess?
    init(name: String, config: Config) {
        self.name = name; command = config.own(name, "run") as? String ?? ""; every = Config.seconds(config.own(name, "every"))
        dir = config.dir; streaming = config.own(name, "stream") as? Bool ?? false
    }
    func start() {
        if streaming {
            stream = LineProcess("/bin/sh", ["-c", "cd '\(dir.path)' && exec \(command)"]) { [name] in Self.accept(name, $0) }; stream?.start()
        } else if !command.isEmpty {
            tick(); if every > 0 { timer = .scheduledTimer(withTimeInterval: every, repeats: true) { [weak self] _ in self?.tick() }; timer?.tolerance = every / 10 }
        }
    }
    func tick() { run("/bin/sh", ["-c", "cd '\(dir.path)' && \(command)"]) { [name] in Self.accept(name, $0) } }
    func stop() { timer?.invalidate(); timer = nil; stream?.stop(); stream = nil }
    /// Plain text, or JSON: { "text", "icon", "color", "panel": [ { "type": "text|button|slider|progress", ... } ] }
    static func accept(_ name: String, _ data: Data) {
        var o = ScriptOutput()
        if let j = try? JSONSerialization.jsonObject(with: data) as? Table {
            o.text = j["text"] as? String ?? ""; o.icon = j["icon"] as? String; o.color = j["color"] as? String; o.panel = j["panel"] as? [Table] ?? []
        } else { o.text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
        Store.shared.scripts[name] = o; Store.shared.changed(.script)
    }
}

/// One extension: its own process, inside a macOS sandbox that allows only what it asked for.
final class ExtensionSource: Source {
    let ext: Extension, values: Table
    private var process: LineProcess?
    init(_ e: Extension, config: Config) {
        ext = e; var v = Table()
        for s in e.settings { v[s.key] = config.own(e.id, s.key) ?? s.fallback }
        values = v
    }
    func start() {
        let host = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/dbar-lua").path, name = ext.id
        try? FileManager.default.createDirectory(at: ext.data, withIntermediateDirectories: true)
        let p = LineProcess("/usr/bin/sandbox-exec", ["-p", ext.sandbox(host: host), host, ext.dir.appendingPathComponent("main.lua").path]) { ScriptSource.accept(name, $0) }
        p.extra = ["DBAR_DATA": ext.data.path, "DBAR_SETTINGS": (try? JSONSerialization.data(withJSONObject: values)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"]
        p.errors = ext.log
        p.onFail = { [ext] _ in
            let why = (try? String(contentsOf: ext.log, encoding: .utf8))?.split(separator: "\n").last.map(String.init) ?? "It stopped without a reason."
            Store.shared.scripts[name] = ScriptOutput(text: "", icon: "exclamationmark.triangle", color: "error", panel: [["type": "text", "text": "\(ext.name) stopped"], ["type": "note", "text": why], ["type": "button", "text": "Try again", "action": "bar.reload"]])
            Store.shared.changed(.script)
        }
        process = p; p.start()
    }
    func stop() { process?.stop(); process = nil }
    func send(_ name: String, _ value: Double?) {
        var m: Table = ["name": name]; m["value"] = value
        if let d = try? JSONSerialization.data(withJSONObject: m) { process?.send(d) }
    }
}

/// Runs only the sources that something on screen needs.
final class Sources {
    static let shared = Sources()
    private let all: [Topic: Source] = [.workspaces: WorkspaceSource(), .music: MusicSource(), .battery: BatterySource(), .wifi: WifiSource.shared,
        .bluetooth: BluetoothSource.shared, .volume: VolumeSource.shared, .app: AppSource(), .clock: ClockSource(), .brightness: BrightnessSource.shared, .tray: TraySource.shared, .privacy: PrivacySource.shared]
    private var active: Set<Topic> = [], own: [String: (source: Source, recipe: String)] = [:]
    private(set) var wanted: Set<Topic> = []
    private var running: [String: Source] = [:]
    func use(_ topics: Set<Topic>, config: Config, restart: Bool = false) {
        wanted = topics; apply(topics)
        var next: [String: (source: Source, recipe: String)] = [:]
        for n in Set(config.widgets) {
            // Changing how something looks must not restart it: only a different recipe does.
            let type = config.type(n), e = type == "extension" ? Extension.installed(n, config.dir) : nil
            guard type == "script" || e != nil else { continue }
            let recipe = e.map { TomlEdit.literal(ExtensionSource($0, config: config).values) + $0.version + $0.permissions.joined() } ?? ["run", "every", "stream"].map { TomlEdit.literal(config.own(n, $0) ?? "") }.joined()
            if let o = own[n], o.recipe == recipe, !restart { next[n] = o; own[n] = nil; continue }
            next[n] = (e.map { ExtensionSource($0, config: config) } ?? ScriptSource(name: n, config: config), recipe)
        }
        own.values.forEach { $0.source.stop() }
        let fresh = next.filter { running[$0.key] !== $0.value.source }
        own = next; running = next.mapValues(\.source); fresh.values.forEach { $0.source.start() }
    }
    func borrow(_ extra: Set<Topic>) { apply(wanted.union(extra)) }
    func refresh(script: String) { (own[script]?.source as? ScriptSource)?.tick() }
    func send(_ widget: String, _ name: String, _ value: Double?) { (own[widget]?.source as? ExtensionSource)?.send(name, value) }
    private func apply(_ t: Set<Topic>) {
        for x in active.subtracting(t) { all[x]?.stop() }
        for x in t.subtracting(active) { all[x]?.start() }
        active = t
    }
    func stopAll() { apply([]); own.values.forEach { $0.source.stop() }; own = [:]; running = [:] }
}
