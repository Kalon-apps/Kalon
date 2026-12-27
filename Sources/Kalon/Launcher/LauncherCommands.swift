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
    /// `icon` is the app whose icon the commands about Kalon itself show, and `known` what the launcher lets a command say.
    static func connect(
        store: URL, bar: String, settings: String, icon: String, looks: [String], palettes: [String], more: [String: String],
        known: Set<String> = LauncherApp.commandKeys
    ) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func list(_ l: [String]) -> String { l.map { "\"\(safe($0))\"" }.joined(separator: ", ") }
        let words = [
            "LAUNCHER": LauncherApp.word, "KALON": safe(bar), "SETTINGS": safe(settings), "ICON": safe(icon),
            "LOOK_CHOICES": choices(looks), "PALETTE_CHOICES": choices(["wallpaper"] + palettes),
            "EDGES": list(["top", "bottom", "left", "right"]), "LOOKS": list(looks), "PALETTES": list(["wallpaper"] + palettes),
        ]
        for f in files(store) {
            let text = words.reduce(try String(contentsOf: f, encoding: .utf8)) { $0.replacingOccurrences(of: "@\($1.key)@", with: $1.value) }
            try put(fit(text, known), folder.appendingPathComponent(f.lastPathComponent))
        }
        retire()
        for old in made() where more[old.deletingPathExtension().lastPathComponent] == nil { try? FileManager.default.removeItem(at: old) }
        for (name, text) in more { try put(fit(text, known), folder.appendingPathComponent(name + ".lua")) }
    }
    /// Without what this launcher does not know yet: it would refuse the whole command.
    private static func fit(_ text: String, _ known: Set<String>) -> String {
        guard let end = text.range(of: "]]") else { return text }
        let kept = text[..<end.lowerBound].components(separatedBy: "\n").filter { line in
            !["app", "words", "choices", "search_choices"].contains { line.hasPrefix($0 + " = ") && !known.contains($0) }
        }
        return kept.joined(separator: "\n") + text[end.lowerBound...]
    }

    /// Commands that Kalon wrote once and that are no longer needed, as they were: @WORD@ and @PATH@ were different in some.
    /// Kalon Settings is an app, and the launcher finds it by itself.
    private static let retired = [
        "kalon-settings": """
        --[[\(LauncherApp.word)
        name = "Bar Settings"
        description = "Open @WORD@'s settings: layout, look, widgets, colours, wallpaper and extensions of the status bar."
        symbol = "slider.horizontal.3"
        output = "silent"
        ]]
        \(LauncherApp.word).exec({"@PATH@", "do", "settings.open"})

        """
    ]
    /// Takes them away. One that somebody changed is theirs and stays.
    private static func retire() {
        for (name, text) in retired {
            let file = folder.appendingPathComponent(name + ".lua")
            let ours = NSRegularExpression.escapedPattern(for: text).replacingOccurrences(of: "@WORD@", with: "[A-Za-z]+")
                .replacingOccurrences(of: "@PATH@", with: "[^\"\n]+")
            guard let now = try? String(contentsOf: file, encoding: .utf8),
                now.range(of: "^" + ours + "$", options: .regularExpression) == now.startIndex..<now.endIndex
            else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
    /// Only what is different, so the launcher has no reason to read everything again.
    private static func put(_ text: String, _ file: URL) throws {
        if (try? String(contentsOf: file, encoding: .utf8)) != text { try text.write(to: file, atomically: true, encoding: .utf8) }
    }
    private static func safe(_ text: String) -> String { text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    /// The names to choose from, for the part of a command about itself. Two closing brackets would end that part, so they are written as numbers.
    static func choices(_ names: [String]) -> String {
        "[" + names.map { TomlEdit.literal($0).replacingOccurrences(of: "]", with: "\\u005D") }.joined(separator: ", ") + "]"
    }
    /// The launcher offers these names from now on: only that one line of the command changes.
    static func offer(_ names: [String], for action: String) {
        let start = "kalon-do-" + action.replacingOccurrences(of: ".", with: "-") + "-"
        for file in made() where file.lastPathComponent.hasPrefix(start) {
            guard var lines = (try? String(contentsOf: file, encoding: .utf8))?.components(separatedBy: "\n"),
                let line = lines.firstIndex(where: { $0.hasPrefix("choices = ") })
            else { continue }
            lines[line] = "choices = " + choices(names)
            try? put(lines.joined(separator: "\n"), file)
        }
    }
    static func quoted(_ text: String) -> String { "\"" + safe(text) + "\"" }
    /// Lua for the words that were typed.
    static let typed = LauncherApp.word + ".query"
    /// Lua that runs a program. The words are Lua too, so they come quoted, or as `typed`.
    static func exec(_ words: [String]) -> String { "\(LauncherApp.word).exec({\(words.joined(separator: ", "))})" }
    /// One command, and the Lua it runs.
    /// Two closing brackets would end the part about itself, and what follows would run. An extension may have written these words.
    /// `choices` are all the words it takes, to choose from; with `everywhere` the launcher finds them without opening the command first.
    /// `app` is shown instead of the symbol, and `words` find it although nobody sees them.
    static func command(
        name: String, about: String, symbol: String, app: String? = nil, words: String? = nil, output: String, hint: String? = nil,
        choices names: [String]? = nil, everywhere: Bool = false, run: String
    ) -> String {
        var said = [("name", name), ("description", about), ("symbol", symbol), ("output", output)]
        if let app { said.append(("app", app)) }
        if let words { said.append(("words", words)) }
        if let hint { said.append(("argument", hint)) }
        let offered = names.map { "choices = \(choices($0))\n" + (everywhere ? "search_choices = true\n" : "") } ?? ""
        return head + "\n" + said.map { "\($0) = \(TomlEdit.literal($1.replacingOccurrences(of: "]", with: ")")))\n" }.joined() + offered + "]]\n" + run + "\n"
    }
    /// Files that begin like this are made from Kalon's own lists: one for each setting, and one for each action.
    static func isMade(_ file: String) -> Bool { file.hasSuffix(".lua") && ["kalon-set-", "kalon-do-"].contains { file.hasPrefix($0) } }
    private static func made() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { isMade($0.lastPathComponent) }
    }
    static func disconnect(store: URL) {
        retire()
        for f in made() { try? FileManager.default.removeItem(at: f) }
        for f in files(store) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f.lastPathComponent)) }
    }
}
