import Foundation

/// Works with the raymarch launcher when it is there; nothing depends on it.
enum Raymarch {
    static var home = URL(fileURLWithPath: (ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? NSHomeDirectory() + "/.config") + "/raymarch")
    static var installed: Bool { FileManager.default.fileExists(atPath: home.appendingPathComponent("config.toml").path) }
    /// The shortcut that opens it, from its own settings.
    static var hotkey: String? {
        (try? String(contentsOf: home.appendingPathComponent("config.toml"), encoding: .utf8))?.split(separator: "\n").first { $0.hasPrefix("hotkey") }.flatMap
        { try? Toml.parse(String($0))["hotkey"] as? String }
    }
    private static func files(_ store: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: store.appendingPathComponent("raymarch"), includingPropertiesForKeys: nil)) ?? []).filter {
            $0.pathExtension == "lua"
        }
    }
    static func connected(_ store: URL) -> Bool {
        let l = files(store)
        return !l.isEmpty && l.allSatisfy { FileManager.default.fileExists(atPath: home.appendingPathComponent("commands/\($0.lastPathComponent)").path) }
    }

    /// Adds dbar's commands to raymarch's commands folder. They are ours by name (dbar-*), so nothing of yours is touched.
    static func connect(store: URL, bar: String, settings: String, looks: [String], palettes: [String], more: [String: String]) throws {
        let to = home.appendingPathComponent("commands")
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        func list(_ l: [String]) -> String { l.map { "\"\(safe($0))\"" }.joined(separator: ", ") }
        for f in files(store) {
            let s = try String(contentsOf: f, encoding: .utf8).replacingOccurrences(of: "@DBAR@", with: safe(bar)).replacingOccurrences(
                of: "@SETTINGS@", with: safe(settings)
            ).replacingOccurrences(
                of: "@EDGES@", with: list(["top", "bottom", "left", "right"])
            )
            .replacingOccurrences(of: "@LOOKS@", with: list(looks)).replacingOccurrences(of: "@PALETTES@", with: list(["wallpaper"] + palettes))
            try put(s, to.appendingPathComponent(f.lastPathComponent))
        }
        for old in made() where more[old.deletingPathExtension().lastPathComponent] == nil { try? FileManager.default.removeItem(at: old) }
        for (name, text) in more { try put(text, to.appendingPathComponent(name + ".lua")) }
    }
    /// Only what is different, so the launcher has no reason to read everything again.
    private static func put(_ text: String, _ file: URL) throws {
        if (try? String(contentsOf: file, encoding: .utf8)) != text { try text.write(to: file, atomically: true, encoding: .utf8) }
    }
    private static func safe(_ text: String) -> String { text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    static func quoted(_ text: String) -> String { "\"" + safe(text) + "\"" }
    /// The commands made from the list of settings.
    private static func made() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: home.appendingPathComponent("commands"), includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix("dbar-set-") && $0.pathExtension == "lua" }
    }
    static func disconnect(store: URL) {
        for f in made() { try? FileManager.default.removeItem(at: f) }
        for f in files(store) { try? FileManager.default.removeItem(at: home.appendingPathComponent("commands/\(f.lastPathComponent)")) }
    }
}
