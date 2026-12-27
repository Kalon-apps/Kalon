import AppKit
import CoreAudio

/// Starts and stops `kalon-record`, the program that records the screen, and knows how far it is. It is a program of its own,
/// so nothing of recording is in the bar, and it is the bar that starts it, so macOS always asks for Kalon.
final class Recorder: Source {
    static let shared = Recorder()
    static var program = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/kalon-record")
    /// "idle", "starting" (choosing what, or counting down), "recording" or "saving".
    private(set) var phase = "idle"
    private(set) var last: URL?
    private var count: Int?, began: Date?, problem: String?
    /// What is recorded, and what opens the place where a problem can be put right.
    private var what = "", fix: String?, microphone: [AudioListener] = []
    private var child: Child?, buffer = Data(), shrinking = false
    /// The widgets with the red dot, which no crowded bar may leave out while this runs.
    private var dots: Set<String> = []
    /// Panels and menus get out of the picture first.
    var willStart: () -> Void = {}
    /// The program the closing menu belongs to, and whether a bar with this widget can be seen.
    var panels: () -> pid_t? = { nil }
    var seen: (String) -> Bool = { _ in true }
    private var outside = false
    /// What another program asks for is started with a countdown and words on the screen.
    func fromOutside(_ ask: () -> Void) {
        outside = true
        defer { outside = false }
        ask()
    }
    var told: (String) -> Void = { Notifications.shared.deliver(Note(app: "Kalon", title: "Screen recording", body: $0)) }

    /// What an extension with the "recording" permission hears.
    var message: Table {
        var message: Table = ["phase": phase]
        if let count { message["count"] = count }
        if let began { message["seconds"] = max(0, Date().timeIntervalSince(began)) }
        if let last { message["file"] = last.lastPathComponent }
        if let problem { message["problem"] = problem }
        if let fix { message["fix"] = fix }
        if !what.isEmpty { message["what"] = what }
        message["microphone"] = Self.microphoneName
        return message
    }

    private static let chosen = AudioObject.Property(kAudioHardwarePropertyDefaultInputDevice)
    private static var microphoneName: String? {
        AudioObject.system.get(chosen, like: AudioObjectID(0)).flatMap { AudioObject(id: $0).text(.init(kAudioObjectPropertyName)) }
    }
    override func start() { microphone = [AudioObject.system.listen(Self.chosen) { [weak self] in self?.changed() }] }
    override func stop() { microphone = [] }

    /// "screen", "region", "window", "toggle", "stop", "open", "show", "copy" or "shrink".
    func obey(_ word: String, _ config: Config) {
        switch word {
        case "screen", "region", "window": begin(word, config)
        case "toggle": phase == "idle" ? begin("screen", config) : finish()
        case "stop": finish()
        default:
            guard let last, FileManager.default.fileExists(atPath: last.path) else { return told("There is no recording to do that with yet.") }
            guard !Rehearsal.quiet else { return }
            switch word {
            case "open": NSWorkspace.shared.open(last)
            case "show": NSWorkspace.shared.activateFileViewerSelecting([last])
            case "copy":
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([last as NSURL])
            case "shrink":
                let shrink = Self.program.deletingLastPathComponent().appendingPathComponent("kalon-shrink").path
                guard !shrinking else { return told("Still making it smaller.") }
                shrinking = true
                told("Making it smaller…")
                run(shrink, [last.path], limit: 900) { [weak self] in
                    self?.shrinking = false
                    let said = String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    self?.told(said.isEmpty ? "It could not be made smaller." : said)
                }
            default: break
            }
        }
    }

    /// Taken off the bar, or switched off, while it records: with it go the red dot and the way to stop, so it stops.
    func follow(_ config: Config) {
        if phase != "idle", indicator(config) == nil { finish() }
    }
    private func indicator(_ config: Config) -> Extension? {
        config.inUse.filter { config.type($0) == "extension" }.compactMap { Extension.installed($0, config.dir) }
            .first { $0.permissions.contains("recording") && $0.missing == nil }
    }

    private func begin(_ what: String, _ config: Config) {
        guard phase == "idle" else { return }
        // The red dot and the way to stop are an extension's, so without one on a bar nothing is started. A bar that is hidden
        // or behind a full screen hides the dot with it; macOS shows its own mark for recording then.
        guard let ext = indicator(config) else {
            return told("Switch on Screen recorder first: Kalon Settings, Extensions.")
        }
        try? FileManager.default.createDirectory(at: ext.data, withIntermediateDirectories: true)
        let settings = ext.settings.compactMap { s in (config.own(ext.id, s.key) ?? s.fallback).map { "\(s.key)=\($0)" } }
        var more = panels().map { ["without=\($0)"] } ?? []
        if outside { more.append("announce=outside") } else if !seen(ext.id) { more.append("announce=unseen") }
        willStart()
        (buffer, problem, fix, count, began, self.what) = (Data(), nil, nil, nil, nil, what)
        phase = "starting"
        dots = Set(config.inUse.filter { Extension.installed($0, config.dir)?.permissions.contains("recording") == true })
        Widget.mustShow.formUnion(dots)
        child = Child(
            .init(program: Self.program.path, arguments: [what] + settings + more + ["remember=" + ext.data.appendingPathComponent("region").path]),
            heard: { [weak self] in self?.hear($0) }
        ) { [weak self] in self?.ended($0) }
        if child == nil { ended(127) } else { changed() }
    }
    private func finish() {
        guard phase == "starting" || phase == "recording" else { return }
        child?.send(Data("stop".utf8))
        guard phase == "recording" else { return }
        (phase, began) = ("saving", nil)
        changed()
    }

    private func hear(_ data: Data) {
        buffer += data
        while let end = buffer.firstIndex(of: 10) {
            let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
            buffer.removeSubrange(...end)
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            let rest = parts.count > 1 ? parts[1] : ""
            switch parts.first {
            case "count": count = Int(rest)
            case "recording": (phase, began, count) = ("recording", Date(), nil)
            case "fix":
                fix = rest
                continue
            case "saved":
                last = URL(fileURLWithPath: rest)
                told("Saved \(last!.lastPathComponent) in \((last!.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath).")
            case "problem":
                problem = rest
                told(rest)
            default: continue
            }
            changed()
        }
    }
    private func ended(_ status: Int32) {
        child = nil
        if status != 0, problem == nil {
            problem = "The recorder stopped without a reason."
            told(problem!)
        }
        (phase, began, count) = ("idle", nil, nil)
        Widget.mustShow.subtract(dots)
        changed()
    }
}
