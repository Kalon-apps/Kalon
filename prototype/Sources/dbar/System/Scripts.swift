import Foundation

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
