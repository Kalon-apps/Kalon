import AppKit
import CoreAudio

/// Starts and stops `kalon-record`, the program that records the screen or takes one picture of it, and knows how far it is. It is a
/// program of its own, so nothing of recording is in the bar, and it is the bar that starts it, so macOS always asks for Kalon.
final class Recorder: Source {
    static let shared = Recorder()
    static var program = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/kalon-record")
    /// "idle", "starting" (choosing what, or counting down), "recording" or "saving".
    private(set) var phase = "idle"
    private(set) var last: URL?
    /// What the phase is about, "film" or "shot", once there was one.
    private var kind: String?
    private var shot: LastShot?, coming = LastShot(), data: URL?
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
    var told: (_ title: String, _ words: String) -> Void = { Notifications.shared.deliver(Note(app: "Kalon", title: $0, body: $1)) }
    private func tell(_ words: String, shot: Bool = false) { told(shot ? "Screenshot" : "Screen recording", words) }
    /// Whether this belongs in the bar for now, also when its extension is only in the control center: the red dot of a film, and the
    /// countdown of a screenshot, which is gone before the picture is taken.
    var isInSight: Bool { phase != "idle" && (kind == "film" || count ?? 0 > 1) }
    /// Where a screenshot is copied to.
    var board = NSPasteboard.general

    /// What an extension with the "recording" permission hears.
    var message: Table {
        var message: Table = ["phase": phase]
        if let count { message["count"] = count }
        if let began { message["seconds"] = max(0, Date().timeIntervalSince(began)) }
        if let kind { message["kind"] = kind }
        if let last {
            message["file"] = last.lastPathComponent
            message["picture"] = picture("last-film.png")
        }
        if let shot {
            var told: Table = ["copied": shot.copied]
            told["file"] = shot.file?.lastPathComponent
            told["picture"] = picture("last-shot.png")
            message["shot"] = told
        }
        if let problem { message["problem"] = problem }
        if let fix { message["fix"] = fix }
        if !what.isEmpty { message["what"] = what }
        message["microphone"] = Self.microphoneName
        return message
    }

    /// Where the last screenshot and the last film are, for a panel they can be dragged out of. Only for an extension that may record.
    func files(for widget: String) -> [String: String] {
        guard Extension.mayRecord(widget) else { return [:] }
        return ["shot": shot?.file ?? shot?.kept, "film": last].compactMapValues { $0?.path }
    }

    /// A small picture the program left in the extension's folder, unless it could make none.
    private func picture(_ name: String) -> String? {
        data.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) } == true ? name : nil
    }

    private static let chosen = AudioObject.Property(kAudioHardwarePropertyDefaultInputDevice)
    private static var microphoneName: String? {
        AudioObject.system.get(chosen, like: AudioObjectID(0)).flatMap { AudioObject(id: $0).text(.init(kAudioObjectPropertyName)) }
    }
    override func start() { microphone = [AudioObject.system.listen(Self.chosen) { [weak self] in self?.changed() }] }
    override func stop() { microphone = [] }

    /// "screen", "region" or "window", and "open", "show" or "copy" for the last one, also about a screenshot. For a film "toggle" and
    /// "shrink" as well. "stop" ends whichever there is.
    func obey(_ word: String, _ config: Config, shot: Bool = false) {
        switch word {
        case "screen" where shot, "region" where shot, "window" where shot:
            guard phase == "idle" || kind == "shot" else { return tell("The screen is being recorded. Stop that first.", shot: true) }
            begin(word, config, shot: true)
        case _ where shot: use(word)
        case "screen", "region", "window": begin(word, config)
        case "toggle": phase == "idle" ? begin("screen", config) : finish()
        case "stop": finish()
        default:
            guard let last, FileManager.default.fileExists(atPath: last.path) else { return tell("There is no recording to do that with yet.") }
            guard !Rehearsal.quiet else { return }
            switch word {
            case "open": NSWorkspace.shared.open(last)
            case "show": NSWorkspace.shared.activateFileViewerSelecting([last])
            case "copy":
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([last as NSURL])
            case "shrink":
                let shrink = Self.program.deletingLastPathComponent().appendingPathComponent("kalon-shrink").path
                guard !shrinking else { return tell("Still making it smaller.") }
                shrinking = true
                tell("Making it smaller…")
                run(shrink, [last.path], limit: 900) { [weak self] in
                    self?.shrinking = false
                    let said = String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    self?.tell(said.isEmpty ? "It could not be made smaller." : said)
                }
            default: break
            }
        }
    }

    /// Something with the last screenshot, as long as it is where it was saved.
    private func use(_ word: String) {
        guard let file = shot?.file, FileManager.default.fileExists(atPath: file.path) else {
            return tell("There is no saved screenshot to do that with.", shot: true)
        }
        guard !Rehearsal.quiet else { return }
        switch word {
        case "open": NSWorkspace.shared.open(file)
        case "show": NSWorkspace.shared.activateFileViewerSelecting([file])
        case "copy":
            guard let picture = try? Data(contentsOf: file) else { return }
            board.clearContents()
            board.setData(picture, forType: .png)
        default: break
        }
    }

    /// Switched off while it records: with it go the red dot and the way to stop, so it stops.
    func follow(_ config: Config) {
        if phase != "idle", indicator(config) == nil { finish() }
    }
    private func indicator(_ config: Config) -> Extension? {
        (config.inUse.filter { config.type($0) == "extension" }.compactMap { Extension.installed($0, config.dir) } + config.inControl)
            .first { $0.permissions.contains("recording") && $0.missing == nil }
    }

    private func begin(_ what: String, _ config: Config, shot: Bool = false) {
        guard phase == "idle" else { return }
        // The red dot and the way to stop are an extension's, so without one nothing is started. One that is only in the control center
        // comes into the bar for as long. A bar that is hidden or behind a full screen hides the dot with it; macOS shows its own mark for
        // recording then.
        guard let ext = indicator(config) else {
            return tell("Switch on Screen Capture first: Kalon Settings, Extensions.", shot: shot)
        }
        try? FileManager.default.createDirectory(at: ext.data, withIntermediateDirectories: true)
        func value(_ setting: Setting) -> Any? { config.own(ext.id, setting.key) ?? setting.fallback }
        var words =
            shot
            ? LastShot.words { key in ext.settings.first { $0.key == key }.flatMap(value) as? String }
            : ext.settings.filter { !LastShot.settings.contains($0.key) }.compactMap { s in value(s).map { "\(s.key)=\($0)" } }
        if shot { words.append("keep=" + ext.data.path) }
        words.append("thumb=" + ext.data.appendingPathComponent(shot ? "last-shot.png" : "last-film.png").path)
        var more = panels().map { ["without=\($0)"] } ?? []
        willStart()
        (buffer, problem, fix, count, began, self.what) = (Data(), nil, nil, nil, nil, what)
        (kind, coming, data) = (shot ? "shot" : "film", LastShot(), ext.data)
        phase = "starting"
        if outside { more.append("announce=outside") } else if !seen(ext.id) { more.append("announce=unseen") }
        dots = Set(config.inUse.filter { Extension.installed($0, config.dir)?.permissions.contains("recording") == true })
        Widget.mustShow.formUnion(dots)
        child = Child(
            .init(program: Self.program.path, arguments: [what] + words + more + ["remember=" + ext.data.appendingPathComponent("region").path]),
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
            case "copied": coming.copied = true
            case "kept": coming.kept = URL(fileURLWithPath: rest)
            case "saved" where kind == "shot": coming.file = URL(fileURLWithPath: rest)
            case "saved":
                last = URL(fileURLWithPath: rest)
                tell("Saved \(last!.lastPathComponent) in \((last!.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath).")
            case "problem":
                problem = rest
                if kind == "film" { tell(rest) }  // about a screenshot everything is said at the end, in one
            default: continue
            }
            changed()
        }
    }
    private func ended(_ status: Int32) {
        child = nil
        if status != 0, problem == nil {
            problem = "The \(kind == "shot" ? "screenshot" : "recorder") stopped without a reason."
            if kind == "film" { tell(problem!) }
        }
        if coming.copied || coming.file != nil { shot = coming }
        // What did work and what did not, in one notification. Nothing at all after leaving with Esc.
        let news = [coming.news, problem].compactMap { $0 }
        if kind == "shot", !news.isEmpty { tell(news.joined(separator: " "), shot: true) }
        (phase, began, count) = ("idle", nil, nil)
        Widget.mustShow.subtract(dots)
        changed()
    }
}
