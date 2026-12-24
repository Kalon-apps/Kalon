import Foundation

/// What the launcher has to offer: every setting, command and extension, with the names the settings app shows.
extension Launcher {
    struct Command: Identifiable {
        let id: String, name: String, symbol: String
        /// The extension it belongs to, or one of the names below.
        let owner: String
    }
    static let yours = "yours", itself = "itself"

    // MARK: settings
    /// A section with the values that count: the person's, and for the rest the ones it starts with.
    func section(_ path: [String]) -> Table {
        let first = path.isEmpty ? start : start.get(path) as? Table ?? [:]
        let own = path.isEmpty ? table : table.get(path) as? Table ?? [:]
        return first.merging(own) { $1 }
    }
    /// Whether the launcher has such a setting. A file may still hold some that are gone. Before it was asked, everything counts.
    func knows(_ path: [String]) -> Bool { start.isEmpty || start.get(path) != nil }
    /// All settings of a section: first those with words of our own, then what the launcher's file says about itself.
    func settings(_ path: [String]) -> [Setting] {
        let place = (["launcher"] + (path.first == "scripts" ? ["scripts"] : path)).joined(separator: ".")
        let known = SettingsList.launcher.filter { $0.places == [place] }.map { known in
            var known = known
            known.fallback = start.get(path + [known.key]) ?? known.fallback
            return known
        }
        let all = known + (path.first == "scripts" ? [] : rest(path))
        guard !["extensions", "scripts"].contains(path.first) else { return all }
        return all.map { setting in
            var setting = setting
            if setting.section.isEmpty { setting.section = Self.others(path) }
            return setting
        }
    }
    /// What the settings are called together that say nothing about where they belong.
    private static func others(_ path: [String]) -> String {
        switch path.first {
        case nil: "More about opening"
        case "appearance": "More about its look"
        case "search": "More about searching"
        case "keybinds": "Inside the launcher"
        case "show": "Leave out groups of commands"
        default: title(path.last ?? "")
        }
    }
    /// The sections of the launcher page. Sections a newer launcher adds come along by themselves.
    func sections(_ part: String) -> [[String]] {
        switch part {
        case Self.shown: return [["show"]]
        case "look": return [["appearance"]]
        case "search": return [[], ["search"]]
        case "shortcuts": return [["keybinds"]]
        case "more":
            let elsewhere: Set = [
                "show", "appearance", "search", "keybinds", "hotkeys", "commands", "buried", "aliases", "extensions", "scripts", "link_groups", "prefix",
            ]
            return section([]).filter { $0.value is Table && !elsewhere.contains($0.key) && knows([$0.key]) }.keys.sorted().map { [$0] }
        default: return []
        }
    }
    static let shown = "what it shows"
    static let parts = [shown, "look", "search", "shortcuts", "commands", "more"]

    /// Every place in the file that the settings app can change. A star stands for any name.
    var reach: [[String]] {
        let pages = Self.parts.flatMap(sections) + features.map { ["extensions", $0] }
        return pages.flatMap { path in settings(path).map { path + [$0.key] } } + rows.flatMap(\.on) + rows.compactMap(\.prefix) + features.map { ["extensions", $0, "enabled"] } + [
            ["commands", "disabled"], ["commands", "symbols", "*"], ["buried", "apps"], ["buried", "commands"], ["hotkeys", "apps", "*"],
            ["hotkeys", "commands", "*"], ["hotkeys", "launcher", "*"], ["aliases", "apps", "*"], ["aliases", "commands", "*"], ["apps", "shortcuts", "*"],
            ["scripts", "*"], ["link_groups", "*"], ["prefix", "commands", "*"],
        ]
    }

    // MARK: tables with names the person chooses
    /// Such as the short names of apps. More than one value is shown with commas.
    func pairs(_ path: [String]) -> [(name: String, value: String)] {
        section(path).compactMap { name, value in
            (value as? String ?? (value as? [Any])?.compactMap { $0 as? String }.joined(separator: ", ")).map { (name, $0) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func list(_ path: [String]) -> [String] { ((table.get(path) ?? start.get(path)) as? [Any] ?? []).compactMap { $0 as? String } }
    func has(_ item: String, in path: [String]) -> Bool { list(path).contains(item) }

    // MARK: extensions and commands
    var features: [String] { section(["extensions"]).keys.filter { section(["extensions", $0])["enabled"] is Bool && knows(["extensions", $0]) }.sorted() }
    func about(_ feature: String) -> (name: String, icon: String, about: String, words: String) {
        let known = SettingsList.launcherExtensions[feature]
        func text(_ key: String) -> String? { known?[key] as? String }
        return (
            text("name") ?? Self.title(feature), text("icon") ?? "puzzlepiece.extension", text("about") ?? notes["extensions." + feature] ?? "",
            text("words") ?? ""
        )
    }
    var commands: [Command] {
        let symbols = section(["commands", "symbols"])
        let offered = (start.get(["commands", "symbols"]) as? Table).map { Array($0.keys) } ?? symbols.keys.filter { !$0.hasPrefix("script:") }
        let features = Set(features)
        func symbol(_ id: String) -> String? { symbols[id] as? String }
        let built = offered.map { id in
            Command(
                id: id, name: Self.title(id.split(separator: ":").last.map(String.init) ?? id), symbol: symbol(id) ?? "terminal",
                owner: Self.owner(id, features))
        }
        let scripts = section(["scripts"]).compactMap { id, value in
            (value as? Table).map {
                Command(
                    id: "script:" + id, name: $0["name"] as? String ?? Self.title(id), symbol: symbol("script:" + id) ?? $0["symbol"] as? String ?? "terminal",
                    owner: Self.yours)
            }
        }
        let files = Self.files.map { Command(id: "script:lua:" + $0.id, name: $0.name, symbol: symbol("script:lua:" + $0.id) ?? $0.symbol, owner: Self.yours) }
        let links = section(["link_groups"]).keys.map {
            Command(id: $0 + ":search", name: Self.title($0), symbol: symbol($0 + ":search") ?? "link", owner: Self.yours)
        }
        return (built + scripts + files + links).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// "clipboard:history" belongs to the clipboard. A few carry another name than their extension.
    private static func owner(_ id: String, _ features: Set<String>) -> String {
        let first = id.split(separator: ":").first.map(String.init) ?? id
        if first == "words" { return "dictionary" }
        return features.contains(first) ? first : itself
    }

    /// The person's own Lua commands: a file each, with a few words about itself on top.
    static var files: [(id: String, name: String, about: String, symbol: String, file: URL)] {
        let folder = LauncherCommands.folder
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter {
            $0.pathExtension == "lua" && !LauncherCommands.isMade($0.lastPathComponent)  // one for everything in the bar would hide the rest
        }.map {
            file in
            let id = file.deletingPathExtension().lastPathComponent
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            let head =
                text.hasPrefix(LauncherCommands.head) ? text.components(separatedBy: "]]")[0].split(separator: "\n").dropFirst().joined(separator: "\n") : ""
            let said = (try? Toml.parse(head)) ?? [:]
            return (id, said["name"] as? String ?? title(id), said["description"] as? String ?? "", said["symbol"] as? String ?? "terminal", file)
        }.sorted { $0.id < $1.id }
    }

    // MARK: asking the launcher itself
    /// Lets the installed launcher write down everything it knows, in an empty folder, and reads that. It opens nothing.
    func learn(_ done: @escaping () -> Void = {}) {
        guard start.isEmpty, let program = LauncherApp.program else {
            done()
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-launcher-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        run(status: program, ["--check"], extra: ["XDG_CONFIG_HOME": folder.path]) { [weak self] _ in
            if let self, let text = try? String(contentsOf: folder.appendingPathComponent(LauncherApp.word + "/config.toml"), encoding: .utf8) {
                begin(with: text)
            }
            try? FileManager.default.removeItem(at: folder)
            done()
        }
    }
}

extension SettingsList {
    static let launcherExtensions: [String: Table] = Dictionary(
        (launcherTable["extension"] as? [Table] ?? []).compactMap { one in (one["id"] as? String).map { ($0, one) } }, uniquingKeysWith: { $1 })
}
