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
        var settings: [Setting] = []
        var take: [String: String] = [:]
        var carry: [String] = []

        init(_ table: Table) {
            func words(_ key: String) -> [String: String] {
                Dictionary((table[key] as? Table ?? [:]).compactMap { old, new in (new as? String).map { (ThemeName.fill(old), ThemeName.fill($0)) } }) { $1 }
            }
            (files, names, take) = (words("files"), words("names"), words("take"))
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

    // MARK: before the new files are written
    /// A format of the person's own, from before, gets the new paths and names. Returns the old files it wrote.
    func format(in own: URL, shipped: URL) throws -> [String] {
        let folder = own.appendingPathComponent("themes/\(id)")
        let file = SettingsFile(folder.appendingPathComponent("app.toml"))
        let text = try file.read()
        guard !text.isEmpty, let table = try Toml.parse(text)[id] as? Table, let files = table["files"] as? [Any] else { return [] }
        let targets = files.compactMap { ($0 as? Table)?["to"] as? String }
        var new = text
        var old: [String] = []
        var replaced = false
        var kept: [Any] = []
        for one in files.compactMap({ $0 as? Table }) {
            guard var to = one["to"] as? String else { continue }
            var one = one
            if let match = was.files.first(where: { Self.matches(to, $0.key) }) {
                old.append(to)
                if match.value.isEmpty {
                    replaced = true
                    continue
                }
                to = Self.moved(to, match.key, match.value)
                one["to"] = to
            }
            kept.append(one)
        }
        // A whole folder that was renamed: the entry names it, and the files are inside.
        for (before, after) in was.files where !before.hasPrefix("*") && targets.contains(where: { $0.hasPrefix(before + "/") }) {
            old.append(before)
            new = new.replacingOccurrences(of: before + "/", with: after + "/").replacingOccurrences(of: before + "\"", with: after + "\"")
        }
        for path in old where targets.contains(path) && !replaced {
            if let match = was.files.first(where: { Self.matches(path, $0.key) }) {
                new = new.replacingOccurrences(of: "\"\(path)\"", with: "\"\(Self.moved(path, match.key, match.value))\"")
            }
        }
        if replaced, let ours = Self.shippedTable(id, shipped) {
            var table = table
            for one in (ours["files"] as? [Any] ?? []).compactMap({ $0 as? Table }) {
                guard let from = one["from"] as? String else { continue }
                let place = folder.appendingPathComponent(from)
                if FileManager.default.fileExists(atPath: place.path) { try Self.keep(place) }
                try Data(contentsOf: shipped.appendingPathComponent(from)).write(to: place, options: .atomic)
                kept.append(one)
            }
            table["files"] = kept
            table["needs"] = ours["needs"]
            table["values"] = ours["values"]
            table["tip"] = ours["tip"]
            new = "[\(TomlEdit.name(id))]\n" + table.keys.sorted().map { "\(TomlEdit.name($0)) = \(TomlEdit.literal(table[$0]!))\n" }.joined()
        }
        // Templates and programs beside the format.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name != "app.toml" && !name.hasPrefix(".") {
            let beside = SettingsFile(folder.appendingPathComponent(name))
            guard let before = try? beside.read(), !before.isEmpty else { continue }
            let after: String
            if let ours = was.take[name] {
                // Only one that still uses an old name or an old way is replaced.
                guard before.contains("Wallpaper") || before.contains("wallpaper") else { continue }
                after = try String(contentsOf: shipped.appendingPathComponent(ours), encoding: .utf8)
            } else {
                after = Self.rename(before, was.names)
            }
            guard after != before else { continue }
            try Self.keep(beside.url)
            try beside.write(after, over: before)
        }
        if new != text {
            try Self.keep(file.url)
            try file.write(new, over: text)
        }
        return old
    }

    // MARK: after they are written
    /// The app's settings name the new theme where they named one of the old ones, and the old files go aside.
    /// `old` are files this app's theme was written to before.
    func finish(_ old: [String]) throws {
        for setting in was.settings {
            for path in Places.expand(setting.file) {
                let file = SettingsFile(HomeFolder.full(path))
                let text = try file.read()
                guard !text.isEmpty, let chooses = try? Regex(setting.line) else { continue }
                let new = text.components(separatedBy: "\n").map { $0.contains(chooses) ? Self.rename($0, was.names) : $0 }.joined(separator: "\n")
                guard new != text else { continue }
                try Self.keep(file.url)
                try file.write(new, over: text)
            }
        }
        // While a settings file still says an old name anywhere, the old files stay.
        let referred = was.settings.flatMap { Places.expand($0.file) }.contains { path in
            let text = (try? SettingsFile(HomeFolder.full(path)).read()) ?? ""
            return old.contains { text.contains(HomeFolder.full($0).deletingPathExtension().lastPathComponent) && Self.rename(text, was.names) != text }
        }
        guard !referred else { return }
        for path in old {
            let place = HomeFolder.full(path)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: place.path, isDirectory: &isFolder) else { continue }
            if isFolder.boolValue {
                guard let match = was.files[path] else { continue }
                for name in was.carry {
                    let from = place.appendingPathComponent(name)
                    let to = HomeFolder.full(match).appendingPathComponent(name)
                    if FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) {
                        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try FileManager.default.copyItem(at: from, to: to)
                    }
                }
            }
            try Self.keep(place)
            try FileManager.default.removeItem(at: place)
        }
    }

    // MARK: words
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
    /// A copy as it was before the first change, under the same path in Kalon's folder.
    static func keep(_ url: URL) throws {
        let home = HomeFolder.full("~").standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        let copy = HomeFolder.full("~/Library/Application Support/Kalon/before-names").appendingPathComponent(
            path.hasPrefix(home) ? String(path.dropFirst(home.count)) : String(path.drop { $0 == "/" }))
        guard !FileManager.default.fileExists(atPath: copy.path) else { return }
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        // What a link leads to, so that the copy holds the text and not the link.
        try FileManager.default.copyItem(at: url.real, to: copy)
    }
}
