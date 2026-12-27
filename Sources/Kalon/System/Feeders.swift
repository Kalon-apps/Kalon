import AppKit

/// Runs whatever keeps one custom widget up to date.
protocol Feeder: AnyObject {
    /// Two feeders with the same recipe do the same work, so changing how a widget looks need not restart it.
    var recipe: String { get }
    func start()
    func stop()
    func refresh()
    func send(_ name: String, _ value: Any?)
    func heard(_ source: Source)
    /// The Mac was asleep, and timers do not count that time.
    func wake()
}
extension Feeder {
    func refresh() {}
    func send(_: String, _: Any?) {}
    func heard(_: Source) {}
    func wake() { refresh() }
}

/// All running feeders. Only what changed is restarted.
final class Feeders {
    static let shared = Feeders()
    private var active: [String: Feeder] = [:]
    /// The control center is open, or may be again in a moment, so what only has a button there runs too.
    var visited = false
    /// The extensions with a button in the control center, and those of them that are in no bar.
    private(set) var buttons: Set<String> = [], visitors: Set<String> = []
    /// How long after waking they are told: the network takes a moment to come back.
    var afterSleep = 5.0
    private var woke: NSObjectProtocol?
    /// Those that were in the middle of something, also in a file: after a restart of the bar they run again, so that it goes on.
    private var unfinished: Set<String> {
        didSet {
            guard unfinished != oldValue else { return }
            try? FileManager.default.createDirectory(at: Self.list.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? unfinished.sorted().joined(separator: "\n").write(to: Self.list, atomically: true, encoding: .utf8)
        }
    }
    private static var list: URL { HomeFolder.full("~/Library/Application Support/Kalon/.unfinished") }

    init() {
        unfinished = Set((try? String(contentsOf: Self.list, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? [])
        woke = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + (self?.afterSleep ?? 0)) { self?.active.values.forEach { $0.wake() } }
        }
    }
    deinit { woke.map(NSWorkspace.shared.notificationCenter.removeObserver) }

    func use(_ config: Config, restart: Bool = false) {
        var old = active
        active = [:]
        for widget in wanted(config) {
            guard let new = Self.feeder(widget, config) else { continue }
            if !restart, let same = old[widget], same.recipe == new.recipe {
                active[widget] = same
                old[widget] = nil
            } else {
                old.removeValue(forKey: widget)?.stop()
                active[widget] = new
                new.start()
            }
        }
        // The button of one that comes back with the control center shows its last word until it says a new one.
        let before = buttons.union(old.keys)
        buttons = Set(config.inControl.map(\.id))
        visitors = Set(visitors(config).map(\.id))
        old.values.forEach { $0.stop() }
        before.subtracting(buttons).subtracting(active.keys).forEach(FeedSource.shared.forget)
    }
    /// What runs with these settings: what is in a bar, and what only has a button in the control center while that may be open, or while
    /// it is busy.
    func wanted(_ config: Config) -> [String] { config.inUse + (visited ? visitors(config).map(\.id) : busy(config)) }
    /// Those with only a button that are in the middle of something. The bar shows them for as long, so that nothing goes on unseen.
    func busy(_ config: Config) -> [String] {
        let busy = visitors(config).filter {
            // Whether the screen is being recorded is Kalon's to say.
            $0.permissions.contains("recording")
                ? $0.missing == nil && Recorder.shared.isInSight : FeedSource.shared.feeds[$0.id]?.running ?? unfinished.contains($0.id)
        }
        unfinished = Set(busy.filter { !$0.permissions.contains("recording") }.map(\.id))
        return busy.map(\.id)
    }
    private func visitors(_ config: Config) -> [Extension] {
        let inBar = config.inUse
        return config.inControl.filter { !inBar.contains($0.id) }
    }
    func refresh(_ widget: String) { active[widget]?.refresh() }
    func send(_ widget: String, _ name: String, _ value: SentValue?) {
        switch value {
        case .number(let number): active[widget]?.send(name, number)
        case .text(let text): active[widget]?.send(name, text)
        case nil: active[widget]?.send(name, nil)
        }
    }
    func heard(_ source: Source) { active.values.forEach { $0.heard(source) } }
    /// What the extensions that run may hear about, so that it runs too.
    func needs(_ config: Config) -> [Source] {
        wanted(config).filter { config.type($0) == "extension" }.compactMap { Extension.installed($0, config.dir) }.filter { $0.missing == nil }.flatMap(
            \.permissions
        ).compactMap { ExtensionFeeder.sources[$0] }
    }
    func stop() {
        active.values.forEach { $0.stop() }
        active = [:]
    }

    private static func feeder(_ widget: String, _ config: Config) -> Feeder? {
        switch config.type(widget) {
        case "script": ScriptFeeder(widget, config)
        case "extension": Extension.installed(widget, config.dir).map { ExtensionFeeder($0, config) }
        default: nil
        }
    }
}

/// A person's own command: run once, every so often, or kept running and read line by line.
final class ScriptFeeder: Feeder {
    let recipe: String
    private let widget: String, command: String, every: Double, streaming: Bool, folder: String
    private var timer: Timer?, stream: LineProcess?, current: Child?

    init(_ widget: String, _ config: Config) {
        self.widget = widget
        command = config.own(widget, "run") as? String ?? ""
        every = Config.seconds(config.own(widget, "every"))
        streaming = config.own(widget, "stream") as? Bool ?? false
        folder = config.dir.path
        recipe = [command, "\(every)", "\(streaming)", folder].joined(separator: "\n")
    }
    func start() {
        guard !command.isEmpty else { return }
        if streaming {
            stream = LineProcess(.init(program: "/bin/sh", arguments: ["-c", command], folder: folder)) { [widget] in
                FeedSource.shared.accept($0, trusted: true, for: widget)
            }
            stream?.start()
            return
        }
        refresh()
        guard every > 0 else { return }
        timer = .scheduledTimer(withTimeInterval: max(0.5, every), repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = every / 10
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        stream?.stop()
        stream = nil
        current?.stop()
        current = nil
    }
    func refresh() {
        guard !streaming, !command.isEmpty, current == nil else { return }  // still busy with the last time
        current = run("/bin/sh", ["-c", command], folder: folder, limit: max(60, every)) { [weak self, widget] in
            self?.current = nil
            FeedSource.shared.accept(Feed($0, trusted: true), for: widget)
        }
    }
}

/// One extension: its own process, inside a macOS sandbox that allows only what it asked for.
final class ExtensionFeeder: Feeder {
    /// The program that runs one extension.
    static var host = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/kalon-lua")
    let recipe: String
    private let ext: Extension, settings: String
    private lazy var process = makeProcess()

    init(_ ext: Extension, _ config: Config) {
        self.ext = ext
        var values = Table()
        for setting in ext.settings { values[setting.key] = config.own(ext.id, setting.key) ?? setting.fallback }
        settings = JSON.data(values, .sortedKeys).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        recipe = ([ext.dir.path, ext.version, settings, "\(ext.missing == nil)", ext.stamp] + ext.permissions).joined(separator: "\n")
    }
    func start() {
        if let missing = ext.missing {
            FeedSource.shared.accept(missing, for: ext.id)
            return
        }
        try? FileManager.default.createDirectory(at: ext.data, withIntermediateDirectories: true)
        process.start()
        ext.permissions.forEach(tell)  // what is so already
    }
    func stop() { process.stop() }
    /// Any line ends its waiting, and then it runs what is overdue by a clock that did go on.
    func wake() { if ext.missing == nil { send("woke", nil) } }
    /// Facts an extension can ask to be told, by the permission it needs for them.
    static let sources: [String: Source] = ["music": MusicSource.shared, "system": SystemSource.shared, "recording": Recorder.shared]
    func heard(_ source: Source) { for name in ext.permissions where Self.sources[name] === source { tell(name) } }
    private func tell(_ name: String) {
        guard ext.missing == nil else { return }
        switch name {
        case "music":
            send(
                "music",
                MusicSource.shared.song.map {
                    [
                        "title": $0.title, "artist": $0.artist, "album": $0.album, "length": $0.length, "position": $0.position(at: Date()),
                        "playing": $0.playing,
                    ] as Table
                } ?? Table())
        case "system":
            let now = SystemSource.shared.load
            send(
                "system",
                [
                    "processor": now.processor, "memory": now.memory, "memory_used": Double(now.memoryUsed), "memory_total": Double(SystemSource.memory),
                    "disk": now.disk, "disk_free": Double(now.diskFree), "down": now.down, "up": now.up,
                ] as Table)
        case "recording": send("recording", Recorder.shared.message)
        default: break
        }
    }
    func send(_ name: String, _ value: Any?) {
        // When, by the clock that kalon.now() reads: an extension may be busy and hear of it later.
        var message: Table = ["name": name, "at": Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9]
        message["value"] = value
        if let line = JSON.data(message) { process.send(line) }
    }

    private func makeProcess() -> LineProcess {
        let host = Self.host.path
        let id = ext.id
        // Nothing of the person's own environment, which may hold passwords and keys.
        let environment = [
            "PATH": helperEnvironment["PATH"]!, "LANG": "en_US.UTF-8", "HOME": NSHomeDirectory(), "TMPDIR": ext.data.path, "KALON_DATA": ext.data.path,
            "KALON_SETTINGS": settings, SpareMemory.word: "1",
        ]
        let recipe = Child.Recipe(
            program: "/usr/bin/sandbox-exec", arguments: ["-p", ext.sandbox(host: host), host, ext.folder.appendingPathComponent("main.lua").path],
            environment: environment)
        // An address can carry away whatever the extension read, so links count as using the internet.
        let links = !Set(ext.permissions).isDisjoint(with: ["network", "commands"])
        var told = Date.distantPast
        let process = LineProcess(recipe, log: ext.log) { [name = ext.name] line in
            guard line.starts(with: Data(#"{"notify":"#.utf8)) else { return FeedSource.shared.accept(line, trusted: false, links: links, for: id) }
            // One a second, so that a broken one cannot bury the screen.
            guard Date().timeIntervalSince(told) >= 1, let note = Self.note(line, from: name) else { return }
            told = Date()
            Notifications.shared.deliver(note)
        }
        process.failed = { [ext] in FeedSource.shared.accept(Self.apology(ext), for: id) }
        return process
    }
    /// kalon.notify(), as a notification under the extension's name.
    private static func note(_ line: Data, from name: String) -> Note? {
        guard let words = ((try? JSONSerialization.jsonObject(with: line)) as? Table)?["notify"] as? Table, let title = words["title"] as? String else {
            return nil
        }
        return Note(app: name, title: String(title.prefix(200)), body: String((words["text"] as? String ?? "").prefix(500)))
    }
    /// A broken extension says so in its own place, with the reason and a way to try again.
    private static func apology(_ ext: Extension) -> Feed {
        let reason = (try? String(contentsOf: ext.log, encoding: .utf8))?.split(separator: "\n").last.map(String.init) ?? "It stopped without a reason."
        return Feed(
            icon: "exclamationmark.triangle", color: "error",
            panel: [
                ["type": "text", "text": "\(ext.name) has a problem"], ["type": "note", "text": reason],
                ["type": "button", "text": "Try again", "action": "bar.reload"],
            ])
    }
}
