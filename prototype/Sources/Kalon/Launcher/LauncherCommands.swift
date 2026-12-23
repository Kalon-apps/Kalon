import Foundation

/// The bar's commands in the launcher: a file each in its commands folder.
enum LauncherCommands {
    static var folder: URL { LauncherApp.home.appendingPathComponent("commands") }
    /// How the launcher's names for all of them begin.
    static let ids = "script:lua:kalon-"
    /// How a command file begins. What it says about itself follows.
    static let head = "--[[" + LauncherApp.word
    /// The name of the file for these words, in plain letters. What is in another script is written as numbers, so two names stay two files.
    static func file(_ start: String, _ words: [String]) -> String {
        start + words.joined(separator: "-").unicodeScalars.map { $0.isASCII ? String($0) : String($0.value, radix: 16) }.joined().prefix(150)
    }
    /// The commands that come as they are, a file each.
    static func files(_ store: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: store.appendingPathComponent("launcher"), includingPropertiesForKeys: nil)) ?? []).filter {
            $0.pathExtension == "lua"
        }
    }
    static func connected(_ store: URL) -> Bool {
        let l = files(store)
        return !l.isEmpty && l.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.lastPathComponent).path) }
    }

    /// Adds Kalon's commands to the launcher's. They are ours by name (kalon-*), so nothing of yours is touched.
    static func connect(store: URL, bar: String, settings: String, looks: [String], palettes: [String], more: [String: String]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func list(_ l: [String]) -> String { l.map { "\"\(safe($0))\"" }.joined(separator: ", ") }
        let words = [
            "LAUNCHER": LauncherApp.word, "KALON": safe(bar), "SETTINGS": safe(settings), "EDGES": list(["top", "bottom", "left", "right"]),
            "LOOKS": list(looks), "PALETTES": list(["wallpaper"] + palettes),
        ]
        for f in files(store) {
            let text = words.reduce(try String(contentsOf: f, encoding: .utf8)) { $0.replacingOccurrences(of: "@\($1.key)@", with: $1.value) }
            try put(text, folder.appendingPathComponent(f.lastPathComponent))
        }
        for old in made() where more[old.deletingPathExtension().lastPathComponent] == nil { try? FileManager.default.removeItem(at: old) }
        for (name, text) in more { try put(text, folder.appendingPathComponent(name + ".lua")) }
    }
    /// Only what is different, so the launcher has no reason to read everything again.
    private static func put(_ text: String, _ file: URL) throws {
        if (try? String(contentsOf: file, encoding: .utf8)) != text { try text.write(to: file, atomically: true, encoding: .utf8) }
    }
    private static func safe(_ text: String) -> String { text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    static func quoted(_ text: String) -> String { "\"" + safe(text) + "\"" }
    /// Lua for the words that were typed.
    static let typed = LauncherApp.word + ".query"
    /// Lua that runs a program. The words are Lua too, so they come quoted, or as `typed`.
    static func exec(_ words: [String]) -> String { "\(LauncherApp.word).exec({\(words.joined(separator: ", "))})" }
    /// One command, and the Lua it runs.
    /// Two closing brackets would end the part about itself, and what follows would run. An extension may have written these words.
    static func command(name: String, about: String, symbol: String, output: String, hint: String? = nil, run: String) -> String {
        var said = [("name", name), ("description", about), ("symbol", symbol), ("output", output)]
        if let hint { said.append(("argument", hint)) }
        return head + "\n" + said.map { "\($0) = \(TomlEdit.literal($1.replacingOccurrences(of: "]", with: ")")))\n" }.joined() + "]]\n" + run + "\n"
    }
    /// Files that begin like this are made from Kalon's own lists: one for each setting, and one for each action.
    static func isMade(_ file: String) -> Bool { file.hasSuffix(".lua") && ["kalon-set-", "kalon-do-"].contains { file.hasPrefix($0) } }
    private static func made() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { isMade($0.lastPathComponent) }
    }
    static func disconnect(store: URL) {
        for f in made() { try? FileManager.default.removeItem(at: f) }
        for f in files(store) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f.lastPathComponent)) }
    }
}
