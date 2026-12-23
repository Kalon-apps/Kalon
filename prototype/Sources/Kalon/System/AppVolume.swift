import AppKit
import CoreAudio

/// An app that makes sound, and how loud the person wants it. 1 is untouched.
struct SoundApp: Identifiable, Equatable {
    let id: String, name: String
    var level: Float
    var playing: Bool
}

/// Apps that play something now, and those with a volume of their own.
final class AppVolumeSource: Source {
    static let shared = AppVolumeSource()
    @Published private(set) var apps: [SoundApp] = []
    private var system: AudioListener?, each: [AudioListener] = [], waiting: DispatchWorkItem?

    override func start() {
        system = AudioObject.system.listen(.init(kAudioHardwarePropertyProcessObjectList)) { [weak self] in self?.follow() }
        follow()
    }
    override func stop() {
        system = nil
        each = []
        waiting?.cancel()
    }

    private func follow() {
        each = AudioObject.system.objects(.init(kAudioHardwarePropertyProcessObjectList)).map {
            $0.listen(.init(kAudioProcessPropertyIsRunningOutput)) { [weak self] in self?.soon() }
        }
        read()
    }
    private func soon() {
        waiting?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.read() }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }
    private func read() {
        let levels = AppVolumes.saved
        let playing = Set(Self.members().filter { $0.value.contains { $0.flag(.init(kAudioProcessPropertyIsRunningOutput)) == true } }.keys)
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
        let new = playing.union(levels.keys.filter(running.contains)).map {
            SoundApp(id: $0, name: AppName.of(path: $0), level: levels[$0] ?? 1, playing: playing.contains($0))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if new != apps {
            apps = new
            changed()
        }
    }
    /// Shows the new level at once; the bar carries it out.
    func set(_ app: String, _ level: Float) {
        if let index = apps.firstIndex(where: { $0.id == app }) { apps[index].level = level }
        Bridges.current.set(volume: level, of: app)
    }
    /// The sound system's own objects for each app, helpers included, by the app's path.
    static func members() -> [String: [AudioObject]] {
        AudioObject.system.objects(.init(kAudioHardwarePropertyProcessObjectList)).reduce(into: [:]) { found, object in
            if let pid = object.get(.init(kAudioProcessPropertyPID), like: pid_t(0)), pid != getpid(), let app = AppName.path(pid) {
                found[app, default: []].append(object)
            }
        }
    }
}

/// What the person chose, kept until they set it back to full. A helper program does the work, and runs only while an app is turned down.
final class AppVolumes {
    static let shared = AppVolumes()
    private static let store = UserDefaults(suiteName: "dev.kalon.volumes"), key = "levels"
    static var saved: [String: Float] { (store?.dictionary(forKey: key) ?? [:]).compactMapValues { ($0 as? NSNumber)?.floatValue } }
    private lazy var helper: LineProcess = {
        let helper = LineProcess(.init(program: Bundle.main.executablePath!, arguments: ["--mixer"], environment: SpareMemory.environment)) { _ in }
        helper.started = { [weak self] in self?.tell() }
        return helper
    }()

    /// Only in the bar.
    func start() { if !Self.saved.isEmpty { apply() } }
    func set(_ app: String, _ level: Float) {
        guard !Rehearsal.quiet else { return }
        var all = Self.saved
        all[app] = level > 0.99 ? nil : max(0, level)
        Self.store?.set(all, forKey: Self.key)
        apply()
    }
    func stop() { helper.stop() }
    private func apply() {
        let all = Self.saved
        // Without the permission macOS hands over silence, and the app would go quiet altogether.
        guard !Rehearsal.quiet, !all.isEmpty, SoundPermission.state == .granted else {
            helper.stop()
            return
        }
        helper.start()
        tell()
    }
    private func tell() { if let line = try? JSONEncoder().encode(Self.saved) { helper.send(line) } }
}

/// macOS counts changing an app's sound as recording it, so it asks the person once.
enum SoundPermission {
    enum State { case granted, denied, unasked }
    private static let library = "/System/Library/PrivateFrameworks/TCC.framework/TCC", service = "kTCCServiceAudioCapture" as CFString
    static var state: State {
        guard let ask = PrivateCall.function(library, "TCCAccessPreflight", as: (@convention(c) (CFString, CFDictionary?) -> Int).self) else { return .unasked }
        return [0: .granted, 1: .denied][ask(service, nil)] ?? .unasked
    }
    static func ask(_ done: @escaping (Bool) -> Void) {
        guard !Rehearsal.quiet,
            let ask = PrivateCall.function(
                library, "TCCAccessRequest", as: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void).self)
        else {
            done(false)
            return
        }
        ask(service, nil) { yes in DispatchQueue.main.async { done(yes) } }
    }
}
