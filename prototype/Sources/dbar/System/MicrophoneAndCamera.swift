import AppKit
import CoreAudio
import CoreMediaIO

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
