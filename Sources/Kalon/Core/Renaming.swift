import Foundation

/// Moves an app from the names its theme had before (the `was` table in the list of apps) to the one name.
/// Every file is copied aside before it is changed for the first time, and a second run finds nothing to do.
struct Renaming {
    /// A line that chooses a theme, in the app's own settings.
    struct Setting { let file: String, line: String }
    struct Was {
        /// Old path to new one. "*/" stands for any folder before. An empty new one: the shipped files take its place.
        var files: [String: String] = [:]
        var names: [String: String] = [:]
        /// Names that are somebody else's too: an old one, and what our own file must say for it to count.
        var theirs: [String: String] = [:]
        var settings: [Setting] = []
        var take: [String: String] = [:]
        var carry: [String] = []

        init(_ table: Table) {
            func words(_ key: String) -> [String: String] {
                Dictionary((table[key] as? Table ?? [:]).compactMap { old, new in (new as? String).map { (ThemeName.fill(old), ThemeName.fill($0)) } }) { $1 }
            }
            (files, names, take, theirs) = (words("files"), words("names"), words("take"), words("theirs"))
            settings = (table["settings"] as? [Any] ?? []).compactMap { $0 as? Table }.compactMap { one in
                (one["file"] as? String).flatMap { file in (one["line"] as? String).map { Setting(file: file, line: $0) } }
            }
            carry = (table["carry"] as? [Any] ?? []).compactMap { $0 as? String }
        }
    }

    let id: String, was: Was
    /// The apps that have a history, from the list that comes with Kalon.
    static func all(_ shipped: URL) -> [Renaming] {
        guard let text = try? String(contentsOf: shipped.appendingPathComponent("apps.toml"), encoding: .utf8), let table = try? Toml.parse(text) else {
            return []
        }
        return table.compactMap { id, value in ((value as? Table)?["was"] as? Table).map { Renaming(id: id, was: Was($0)) } }
    }

    // MARK: what is there now
    /// The settings files that are there, with "*" for any folder.
    var settingsFiles: [(url: URL, line: String)] {
        was.settings.flatMap { setting in Places.expand(setting.file).flatMap(Self.each).map { (HomeFolder.full($0), setting.line) } }
            .filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }
    private static func each(_ path: String) -> [String] {
        guard let star = path.range(of: "/*/") else { return [path] }
        let parent = String(path[..<star.lowerBound])
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: HomeFolder.full(parent).path)) ?? []
        return folders.sorted().flatMap { each(parent + "/" + $0 + "/" + path[star.upperBound...]) }
    }
    /// The names to move. One that is somebody else's too counts only where a file Kalon wrote says it.
    func names(ours written: [URL]) -> [String: String] {
        let text = written.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        return was.names.filter { old, _ in was.theirs[old].map { text.contains($0) } ?? true }
    }
    /// The format's own folder in the settings, and everything in it.
    func formatFiles(in own: URL) -> [URL] {
        let folder = own.appendingPathComponent("themes/\(id)")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.map(folder.appendingPathComponent)
    }

    // MARK: before the new files are written
    /// Whether a format of the person's own writes an old path: the proof that the old names were Kalon's here.
    func wroteOld(in own: URL) -> Bool {
        let text = (try? SettingsFile(own.appendingPathComponent("themes/\(id)/app.toml")).read()) ?? ""
        let files = ((try? Toml.parse(text))?[id] as? Table)?["files"] as? [Any] ?? []
        return files.compactMap { ($0 as? Table)?["to"] as? String }.contains { to in
            was.files.keys.contains { Self.matches(to, $0) || (!$0.hasPrefix("*") && to.hasPrefix($0 + "/")) }
        }
    }
    /// Whether a settings file still says this file's name, once the names that move have moved.
    private func named(_ path: String, _ names: [String: String]) -> Bool {
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return settingsFiles.contains { url, _ in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return true }
            let after = Self.rename(text, names)
            return Self.rename(after, [stem: ""]) != after
        }
    }
    /// A format of the person's own, from before, gets the new paths and names. Returns the old files it wrote.
    func format(in own: URL, shipped: URL, names: [String: String]) throws -> [String] {
        let folder = own.appendingPathComponent("themes/\(id)")
        let file = SettingsFile(folder.appendingPathComponent("app.toml"))
        let text = try file.read()
        guard !text.isEmpty, var table = try Toml.parse(text)[id] as? Table, let files = table["files"] as? [Any] else { return [] }
        let ours = Self.shippedTable(id, shipped) ?? [:]
        var old: [String] = []
        var added: [String] = []
        var changed = false
        var kept: [Any] = []
        for var one in files.compactMap({ $0 as? Table }) {
            guard let to = one["to"] as? String else { continue }
            if let match = was.files.first(where: { Self.matches(to, $0.key) }) {
                changed = true
                if match.value.isEmpty {
                    added = ["replaced"]
                    // One that is still switched on stays, and stays coloured.
                    if named(to, names) { kept.append(one) } else { old.append(to) }
                    continue
                }
                old.append(to)
                one["to"] = Self.moved(to, match.key, match.value)
            }
            // A whole folder that was renamed: the entry names it, and the files are inside.
            for (before, after) in was.files where !before.hasPrefix("*") && to.hasPrefix(before + "/") {
                old.append(to)
                one["to"] = after + to.dropFirst(before.count)
                // It says which folder the app is found by. That one is not there yet, so the app's own stands for it.
                if (table["needs"] as? String)?.hasPrefix(before) == true { table["needs"] = ours["needs"] }
                changed = true
            }
            kept.append(one)
        }
        if !added.isEmpty {
            for var one in (ours["files"] as? [Any] ?? []).compactMap({ $0 as? Table }) {
                guard let from = one["from"] as? String else { continue }
                one["from"] = try Self.place(from, of: shipped, in: folder)
                kept.append(one)
            }
            for key in ["needs", "values", "tip"] { table[key] = ours[key] }
            // What tells the running app comes along, with the program it names.
            for key in ["signal", "run"] where ours[key] != nil { table[key] = ours[key] }
            for word in (ours["run"] as? String ?? "").split(separator: " ").map(String.init)
            where FileManager.default.fileExists(atPath: shipped.appendingPathComponent(word).path) {
                _ = try Self.place(word, of: shipped, in: folder)
            }
        }
        // The line and the values that choose the theme in the app's settings.
        if var line = table["line"] as? Table, let text = line["text"] as? String, Self.rename(text, names) != text {
            line["text"] = Self.rename(text, names)
            table["line"] = line
            changed = true
        }
        if var values = table["values"] as? [Any] {
            for (index, value) in values.enumerated() {
                guard var one = value as? Table, let text = one["value"] as? String else { continue }
                let new = Self.renamed(value: text, names)
                guard new != text else { continue }
                one["value"] = new
                values[index] = one
                changed = true
            }
            table["values"] = values
        }
        // Templates and programs beside the format.
        for beside in formatFiles(in: own) where beside.lastPathComponent != "app.toml" {
            let file = SettingsFile(beside)
            guard let before = try? file.read(), !before.isEmpty else { continue }
            var after = Self.rename(before, names)
            // Only one that still uses an old name is replaced.
            if let program = was.take[beside.lastPathComponent] {
                guard before.contains("Wallpaper") || before.contains("wallpaper") else { continue }
                after = try String(contentsOf: shipped.appendingPathComponent(program), encoding: .utf8)
            }
            try file.write(after, over: before)
        }
        if changed {
            table["files"] = kept
            try file.write("[\(TomlEdit.name(id))]\n" + table.keys.sorted().map { "\(TomlEdit.name($0)) = \(TomlEdit.literal(table[$0]!))\n" }.joined(), over: text)
        }
        return old
    }

    /// A shipped file beside the person's format. A file of the same name that says something else is theirs and
    /// stays as it is: the shipped one then takes another name. Returns the name.
    private static func place(_ file: String, of shipped: URL, in folder: URL) throws -> String {
        let data = try Data(contentsOf: shipped.appendingPathComponent(file))
        let there = try? Data(contentsOf: folder.appendingPathComponent(file))
        let name = there == nil || there == data ? file : "\(ThemeName.file)-\(file)"
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return name
    }

    // MARK: after they are written
    /// The app's settings name the new theme where they named one of the old ones. Files that go with a folder come
    /// along, and so does what stood beside an old theme before Kalon, to be given back when the app is switched off.
    func follow(_ old: [String], _ names: [String: String]) throws {
        for (url, line) in settingsFiles {
            let file = SettingsFile(url)
            let text = try file.read()
            guard !text.isEmpty, let chooses = try? Regex(line) else { continue }
            try file.write(text.components(separatedBy: "\n").map { $0.contains(chooses) ? Self.rename($0, names) : $0 }.joined(separator: "\n"), over: text)
        }
        let files = FileManager.default
        for (from, to) in carried(old) where !files.fileExists(atPath: to.path) {
            try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard from.lastPathComponent.hasSuffix(".before-kalon"), let text = try? String(contentsOf: from, encoding: .utf8) else {
                try files.copyItem(at: from, to: to)
                continue
            }
            try Data(Self.rename(text, names).utf8).write(to: to, options: .atomic)
        }
    }
    /// What `follow` brings from an old place to the new one.
    func carried(_ old: [String]) -> [(from: URL, to: URL)] {
        old.flatMap { path -> [(URL, URL)] in
            let new: String, folders: (URL, URL)
            if let match = was.files.first(where: { !$0.value.isEmpty && Self.matches(path, $0.key) }) {
                new = Self.moved(path, match.key, match.value)
                folders = (HomeFolder.full(path), HomeFolder.full(new))
            } else if let match = was.files.first(where: { !$0.value.isEmpty && path.hasPrefix($0.key + "/") }) {
                new = match.value + path.dropFirst(match.key.count)
                folders = (HomeFolder.full(match.key), HomeFolder.full(match.value))
            } else {
                return []
            }
            let spare = (URL(fileURLWithPath: HomeFolder.full(path).path + ".before-kalon"), URL(fileURLWithPath: HomeFolder.full(new).path + ".before-kalon"))
            return (was.carry.map { (folders.0.appendingPathComponent($0), folders.1.appendingPathComponent($0)) } + [spare])
                .filter { FileManager.default.fileExists(atPath: $0.0.path) }
        }
    }
    /// The old theme files go, and nothing else that lies beside them, unless a settings file still says one of their names somewhere. Then all of them stay.
    func remove(_ old: [String], _ names: [String: String]) throws {
        let places = old.map(HomeFolder.full)
        // A file inside a renamed folder goes by the folder's name, which is among the names that move.
        let themes = zip(old, places).filter { path, _ in was.files.keys.contains { Self.matches(path, $0) } }.map(\.1)
        var said = Dictionary(themes.flatMap { [($0.lastPathComponent, ""), ($0.deletingPathExtension().lastPathComponent, "")] }) { $1 }
        // Where a new name is "kalon" itself, the word cannot tell old from new.
        if names.values.contains(where: { Self.rename($0, [ThemeName.file: ""]) != $0 }) { said[ThemeName.file] = nil }
        let referred = settingsFiles.contains { url, _ in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return true }
            return Self.rename(text, names) != text || Self.rename(text, said) != text
        }
        guard !referred else { return }
        for place in places {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: place.path, isDirectory: &isFolder), !isFolder.boolValue else { continue }
            try FileManager.default.removeItem(at: place)
            rmdir(place.deletingLastPathComponent().path)  // only an empty folder goes
        }
    }

    // MARK: words
    /// A value by itself. In a file it stands in quotes, and some old names are known with them.
    static func renamed(value: String, _ names: [String: String]) -> String {
        let quoted = rename("\"\(value)\"", names)
        return quoted == "\"\(value)\"" ? rename(value, names) : String(quoted.dropFirst().dropLast())
    }
    private static func matches(_ path: String, _ old: String) -> Bool { old.hasPrefix("*/") ? path.hasSuffix(String(old.dropFirst())) : path == old }
    private static func moved(_ path: String, _ old: String, _ new: String) -> String {
        old.hasPrefix("*/") ? String(path.dropLast(old.count - 1)) + String(new.dropFirst()) : new
    }
    /// Whole names only: "kalon" is not found in "kalon-dark".
    static func rename(_ text: String, _ names: [String: String]) -> String {
        var text = text
        func joins(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" } ?? false }
        for (old, new) in names.sorted(by: { $0.key.count > $1.key.count }) {
            var from = text.startIndex
            while let found = text.range(of: old, range: from..<text.endIndex) {
                let before = found.lowerBound > text.startIndex ? text[text.index(before: found.lowerBound)] : nil
                let after = found.upperBound < text.endIndex ? text[found.upperBound] : nil
                if (joins(old.first) && joins(before)) || (joins(old.last) && joins(after)) {
                    from = found.upperBound
                    continue
                }
                let start = text.distance(from: text.startIndex, to: found.lowerBound)
                text.replaceSubrange(found, with: new)
                from = text.index(text.startIndex, offsetBy: start + new.count)
            }
        }
        return text
    }
    private static func shippedTable(_ id: String, _ shipped: URL) -> Table? {
        (try? String(contentsOf: shipped.appendingPathComponent("apps.toml"), encoding: .utf8)).flatMap { try? Toml.parse($0) }?[id] as? Table
    }
    /// A copy as it was before the first change, under the same path in Kalon's folder. Some of these files hold keys,
    /// so only the person's own account can read the copies.
    static func keep(_ url: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return }
        let home = HomeFolder.full("~").standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        let kept = HomeFolder.full("~/Library/Application Support/Kalon/before-names")
        let copy = kept.appendingPathComponent(path.hasPrefix(home) ? String(path.dropFirst(home.count)) : String(path.drop { $0 == "/" }))
        var isFolder: ObjCBool = false
        _ = files.fileExists(atPath: url.path, isDirectory: &isFolder)
        guard !isFolder.boolValue, !files.fileExists(atPath: copy.path) else { return }
        try files.createDirectory(at: kept, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: kept.path)
        try files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        // What a link leads to, so that the copy holds the text and not the link.
        let from = url.real
        try files.copyItem(at: from, to: copy)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
        guard files.contentsEqual(atPath: from.path, andPath: copy.path) else {
            try? files.removeItem(at: copy)
            throw Template.Problem(what: "\(url.lastPathComponent) could not be copied first, so nothing was changed.")
        }
    }
}

/// What a group of files held, to give it back when a step fails.
struct Snapshot {
    private var held: [URL: Data?] = [:]
    init(_ urls: [URL]) {
        for url in urls.map(\.real) {
            var isFolder: ObjCBool = false
            if !FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) {
                held[url] = .some(nil)
            } else if !isFolder.boolValue {
                held[url] = try? Data(contentsOf: url)
            }
        }
    }
    func restore() {
        for (url, data) in held {
            let now = try? Data(contentsOf: url)
            if let data {
                guard now != data else { continue }
                // Into the file where it is, so that its mode stays; anew where it is gone.
                if let file = try? FileHandle(forWritingTo: url) {
                    try? file.truncate(atOffset: 0)
                    try? file.write(contentsOf: data)
                    try? file.close()
                } else {
                    try? data.write(to: url, options: .atomic)
                }
            } else if now != nil {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
