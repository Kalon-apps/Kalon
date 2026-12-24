import CryptoKit
import Foundation

/// An app that can wear Kalon's colours: which files to write, and how its own settings are told to use them.
/// The list is `themes/apps.toml` that comes with Kalon, and one of the same form in the person's settings folder.
struct AppTheme: Identifiable {
    struct File {
        let from: String, to: String, md5: String?
        /// "light" or "dark" for a file that always shows that side.
        var side: String?
    }
    /// One line in a settings file. `instead` is the beginning of the line it takes the place of.
    struct Line {
        let file: String, text: String, instead: String?
        /// It has to stand before everything else.
        var top = false
    }
    struct Value { let file: String, table: [String], key: String, value: String }
    let id: String, name: String, needs: String, files: [File], line: Line?, values: [Value], signal: [String], run: String?
    /// A command whose presence also means the app is here.
    let program: String?
    /// What the person has to do once by hand.
    let tip: String?
    let folder: URL
    /// The folder of one that the person added.
    private(set) var added: URL?

    /// Where the community's templates come from: always this exact version, which was read before it was listed.
    static let community = "https://raw.githubusercontent.com/noctalia-dev/community-templates/a86865816f37812fd2838dea73a7b859d2b34832/"

    init?(_ id: String, _ table: Table, folder: URL) {
        guard let files = table["files"] as? [Any], let needs = table["needs"] as? String else { return nil }
        self.id = id
        self.folder = folder
        self.needs = ThemeName.fill(needs)
        name = table["name"] as? String ?? id
        program = table["program"] as? String
        tip = (table["tip"] as? String).map(ThemeName.fill)
        run = table["run"] as? String
        func word(_ table: Table, _ key: String) -> String? { (table[key] as? String).map(ThemeName.fill) }
        self.files = files.compactMap { $0 as? Table }.flatMap { file -> [File] in
            guard let from = file["from"] as? String, let to = word(file, "to") else { return [] }
            return Places.expand(to).map { File(from: from, to: $0, md5: file["md5"] as? String, side: file["side"] as? String) }
        }
        line = (table["line"] as? Table).flatMap { line in
            guard let file = word(line, "file").flatMap({ Places.expand($0).first }), let text = word(line, "text") else { return nil }
            return Line(file: file, text: text, instead: line["instead"] as? String, top: line["top"] as? Bool ?? false)
        }
        values = (table["values"] as? [Any] ?? []).compactMap { $0 as? Table }.flatMap { value -> [Value] in
            guard let file = word(value, "file"), let key = value["key"] as? String, let text = word(value, "value") else { return [] }
            return Places.expand(file).map { Value(file: $0, table: (value["table"] as? String).map { [$0] } ?? [], key: key, value: text) }
        }
        signal = (table["signal"] as? String ?? "").split(separator: " ").map(String.init)
    }
    static func all(_ own: URL, shipped: URL? = nil) -> [AppTheme] {
        var found: [String: AppTheme] = [:]
        for folder in [shipped ?? Shelf.folder.appendingPathComponent("themes"), own.appendingPathComponent("themes")] {
            guard let text = try? String(contentsOf: folder.appendingPathComponent("apps.toml"), encoding: .utf8), let table = try? Toml.parse(text) else {
                continue
            }
            for (id, value) in table { if let value = value as? Table, let theme = AppTheme(id, value, folder: folder) { found[id] = theme } }
        }
        for folder in AppFormat.folders(own) {  // the ones that were added, each in a folder of its own
            guard let text = try? String(contentsOf: folder.appendingPathComponent("app.toml"), encoding: .utf8), let table = try? Toml.parse(text) else {
                continue
            }
            for (id, value) in table {
                if let value = value as? Table, var theme = AppTheme(id, value, folder: folder) {
                    theme.added = folder
                    found[id] = theme
                }
            }
        }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var present: Bool {
        let files = FileManager.default
        if Places.expand(needs).contains(where: { files.fileExists(atPath: HomeFolder.full($0).path) }) { return true }
        guard let program else { return false }
        // Another home folder is being checked: the Mac's own programs do not count then.
        let folders = ["~/.local/bin"] + (HomeFolder.path == HomeFolder.real ? ["/opt/homebrew/bin", "/usr/local/bin"] : [])
        return folders.contains { files.fileExists(atPath: HomeFolder.full($0 + "/" + program).path) }
    }
    /// The file's template, filled for its side.
    func filled(_ file: File, _ template: Template) throws -> String { try (file.side.map(template.side) ?? template).fill(text(file)) }

    // MARK: the templates
    private static var fetched: URL { HomeFolder.full("~/Library/Application Support/Kalon/templates") }
    /// One with a checksum is the community's, and is downloaded when the app is switched on.
    private func place(_ file: File) -> URL { file.md5 == nil ? folder.appendingPathComponent(file.from) : Self.fetched.appendingPathComponent(file.from) }
    private static func fits(_ data: Data, _ md5: String) -> Bool { Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() == md5 }
    func text(_ file: File) throws -> String {
        guard let data = try? Data(contentsOf: place(file)), file.md5.map({ Self.fits(data, $0) }) ?? true else {
            throw Template.Problem(what: "Its template is missing. Switch \(name) off and on again.")
        }
        return String(decoding: data, as: UTF8.self)
    }
    /// Gets what is not here yet, and tells what went wrong.
    func fetch(_ done: @escaping (String?) -> Void) {
        guard let file = files.first(where: { $0.md5 != nil && (try? text($0)) == nil }), let md5 = file.md5, let url = URL(string: Self.community + file.from)
        else { return done(nil) }
        URLSession.shared.dataTask(with: Net.request(url)) { data, _, error in
            DispatchQueue.main.async {
                guard let data, Self.fits(data, md5) else { return done(error?.localizedDescription ?? "The template for \(name) could not be downloaded.") }
                let to = place(file)
                do {
                    try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: to, options: .atomic)
                } catch { return done(error.localizedDescription) }
                fetch(done)
            }
        }.resume()
    }
}

/// Puts the colours into the chosen apps, and takes them out of the ones no longer chosen.
/// What an app's settings said before is written down first, so switching it off gives that back.
struct AppThemes {
    let all: [AppTheme], template: Template
    /// What was there before, for each app that is on.
    private struct Before: Codable { var line: String?, values: [String?] = [] }
    private static var notes: URL { HomeFolder.full("~/Library/Application Support/Kalon/themed-apps.json") }
    private static func read() -> [String: Before] {
        (try? Data(contentsOf: notes)).flatMap { try? JSONDecoder().decode([String: Before].self, from: $0) } ?? [:]
    }
    private static func write(_ all: [String: Before]) throws {
        try FileManager.default.createDirectory(at: notes.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: notes, options: .atomic)
    }
    static var active: Set<String> { Set(read().keys) }

    /// Everything one change of colours does: old names move, then the colours are written. Tells what went wrong, by app.
    static func run(_ chosen: [String], own: URL, shipped: URL, template: Template) -> [String] {
        var problems: [String] = []
        var old: [(Renaming, [String])] = []
        for renaming in Renaming.all(shipped) where chosen.contains(renaming.id) {
            do {
                var files = try renaming.format(in: own, shipped: shipped)
                // Files Kalon wrote under another name, for an app that is on.
                files += renaming.was.files.compactMap { $0.value.isEmpty && !$0.key.hasPrefix("*") ? $0.key : nil }
                old.append((renaming, files))
            } catch { problems.append("\(renaming.id): \(error.localizedDescription)") }
        }
        let on = active
        let themes = AppThemes(all: AppTheme.all(own, shipped: shipped), template: template)
        let wrong = themes.apply(chosen)
        for (renaming, files) in old where on.contains(renaming.id) {
            guard let theme = themes.all.first(where: { $0.id == renaming.id }), theme.present,
                !wrong.contains(where: { $0.hasPrefix(theme.name + ":") })
            else { continue }
            do {
                try forget(renaming)
                try renaming.finish(files)
            } catch { problems.append("\(theme.name): \(error.localizedDescription)") }
        }
        return problems + wrong
    }
    /// What would be given back on switching off must not be a theme that is gone.
    private static func forget(_ renaming: Renaming) throws {
        var all = read()
        guard var before = all[renaming.id] else { return }
        func gone(_ text: String?) -> Bool { text.map { Renaming.rename($0, renaming.was.names) != $0 } ?? false }
        if gone(before.line) { before.line = nil }
        before.values = before.values.map { gone($0) ? nil : $0 }
        all[renaming.id] = before
        try write(all)
    }

    /// Tells what went wrong, by app.
    func apply(_ chosen: [String]) -> [String] {
        var problems: [String] = []
        var before = Self.read()
        for theme in all where before[theme.id] != nil && !chosen.contains(theme.id) {
            do {
                try takeOut(theme, before[theme.id]!, files: theme.files)
                before[theme.id] = nil
                try Self.write(before)
                refresh(theme)
            } catch { problems.append("\(theme.name): \(error.localizedDescription)") }
        }
        for theme in all where chosen.contains(theme.id) && theme.present {
            do {
                let texts = try theme.files.map { try theme.filled($0, template) }
                if before[theme.id] == nil {
                    before[theme.id] = try putIn(theme, texts) { note in
                        before[theme.id] = note
                        try Self.write(before)
                    }
                    refresh(theme)
                } else if try zip(theme.files, texts).map({ try save($1, to: $0.to) }).contains(true) {
                    refresh(theme)
                }
            } catch { problems.append("\(theme.name): \(error.localizedDescription)") }
        }
        return problems
    }
    enum Fit: Equatable { case good, older, elsewhere }
    /// Whether the app's files say now what they should, and whether its settings still ask for them.
    func fit(_ theme: AppTheme) -> Fit {
        let written = try? theme.files.allSatisfy { try theme.filled($0, template) == SettingsFile(HomeFolder.full($0.to)).read() }
        guard written == true else { return .older }
        func read(_ file: String) -> String { (try? SettingsFile(HomeFolder.full(file)).read()) ?? "" }
        let asks =
            theme.line.map { read($0.file).components(separatedBy: "\n").contains($0.text) } ?? true
            && theme.values.allSatisfy { (try? Self.value($0, in: read($0.file))) as? String == $0.value }
        return asks ? .good : .elsewhere
    }
    private func save(_ text: String, to path: String) throws -> Bool {
        let file = SettingsFile(HomeFolder.full(path))
        let old = try file.read()
        if !old.isEmpty, old != text { try Renaming.keep(file.url) }
        try file.write(text, over: old)
        return text != old
    }

    /// All of it or nothing: whatever fails on the way, the app is left as it was and can be tried again.
    private func putIn(_ theme: AppTheme, _ texts: [String], note: (Before?) throws -> Void) throws -> Before {
        let before = try remember(theme)
        try note(before)
        var done: [AppTheme.File] = []
        do {
            for (file, text) in zip(theme.files, texts) {
                try keep(file)
                done.append(file)
                _ = try save(text, to: file.to)
            }
            try switchOn(theme)
            return before
        } catch {
            try? takeOut(theme, before, files: done)
            try? note(nil)
            throw error
        }
    }
    /// A theme of the person's own that is already in that place waits beside it. A link is moved as it is, so what it leads to is never written.
    private func keep(_ file: AppTheme.File) throws {
        let place = HomeFolder.full(file.to)
        let spare = Self.spare(place)
        let files = FileManager.default
        let isThere = (try? files.attributesOfItem(atPath: place.path)) != nil
        if isThere, !files.fileExists(atPath: spare.path) { try files.moveItem(at: place, to: spare) }
        if (try? files.destinationOfSymbolicLink(atPath: place.path)) != nil {
            throw Template.Problem(what: "\(spare.lastPathComponent) is in the way. Move it somewhere else first.")
        }
    }
    private static func spare(_ place: URL) -> URL { place.deletingLastPathComponent().appendingPathComponent(place.lastPathComponent + ".before-kalon") }

    // MARK: the app's own settings
    private func remember(_ theme: AppTheme) throws -> Before {
        var before = Before()
        if let line = theme.line {
            before.line = try SettingsFile(HomeFolder.full(line.file)).read().components(separatedBy: "\n").last { Self.replaces(line, $0) }
        }
        before.values = try theme.values.map { value in
            let old = try Self.value(value, in: SettingsFile(HomeFolder.full(value.file)).read())
            // Only a name can be put back exactly as it was.
            guard old == nil || old is String else {
                throw Template.Problem(what: "Its “\(value.key)” in \(value.file) is more than a name, so it was left alone. Set it to “\(value.value)” there.")
            }
            return old as? String
        }
        return before
    }
    private static func replaces(_ line: AppTheme.Line, _ text: String) -> Bool {
        guard let start = line.instead, text != line.text, text.hasPrefix(start) else { return false }
        return text.dropFirst(start.count).first.map { " =\t\"".contains($0) } ?? true
    }
    private func switchOn(_ theme: AppTheme) throws {
        if let line = theme.line { try SettingsFile(HomeFolder.full(line.file)).edit { Self.add(line, to: $0) } }
        for value in theme.values { try SettingsFile(HomeFolder.full(value.file)).edit { Self.set(value, value.value, in: $0) } }
    }
    /// A setting's value, in a TOML file or, at the top level, in a JSON one.
    private static func value(_ value: AppTheme.Value, in text: String) throws -> Any? {
        guard value.file.hasSuffix(".json") else { return try Toml.parse(text).get(value.table + [value.key]) }
        if text.isEmpty { return nil }
        guard let all = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? Table else {
            throw Template.Problem(what: "\(value.file) could not be read, so it was left alone.")
        }
        return all[value.key]
    }
    /// Changes one setting and leaves the rest of the text as it was. In JSON an empty word stands for "none".
    private static func set(_ value: AppTheme.Value, _ new: String?, in text: String) -> String {
        guard value.file.hasSuffix(".json") else { return TomlEdit.set(text, value.table, value.key, new) }
        let entry = "\"\(value.key)\": \"\(new ?? "")\""
        if let found = text.range(of: "\"\(NSRegularExpression.escapedPattern(for: value.key))\"\\s*:\\s*\"[^\"]*\"", options: .regularExpression) {
            return text.replacingCharacters(in: found, with: entry)
        }
        guard new != nil else { return text }
        guard let open = text.firstIndex(of: "{") else { return "{\n  \(entry)\n}\n" }
        let rest = text[text.index(after: open)...]
        let comma = rest.drop { $0.isWhitespace }.first == "}" ? "" : ","
        return text[...open] + "\n  \(entry)\(comma)" + rest
    }
    static func add(_ line: AppTheme.Line, to text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if lines.contains(line.text) { return text }
        if line.top {
            lines.insert(line.text, at: 0)
        } else if let at = lines.lastIndex(where: { replaces(line, $0) }) {
            lines[at] = line.text
        } else if lines.last == "" {
            lines.insert(line.text, at: lines.count - 1)
        } else {
            lines += [line.text, ""]
        }
        return lines.joined(separator: "\n")
    }
    static func remove(_ line: AppTheme.Line, from text: String, before: String?) -> String {
        var lines = text.components(separatedBy: "\n")
        guard let at = lines.lastIndex(of: line.text) else { return text }
        if let before { lines[at] = before } else { lines.remove(at: at) }
        return lines.joined(separator: "\n")
    }
    /// Only what Kalon put there is changed back: a choice made since then stays.
    private func takeOut(_ theme: AppTheme, _ before: Before, files gone: [AppTheme.File]) throws {
        if let line = theme.line { try SettingsFile(HomeFolder.full(line.file)).edit { Self.remove(line, from: $0, before: before.line) } }
        for (index, value) in theme.values.enumerated() {
            let file = SettingsFile(HomeFolder.full(value.file))
            let text = try file.read()
            if try Self.value(value, in: text) as? String == value.value {
                try file.write(Self.set(value, before.values.indices.contains(index) ? before.values[index] : nil, in: text), over: text)
            }
        }
        for file in gone {
            let place = HomeFolder.full(file.to)
            let spare = Self.spare(place)
            let files = FileManager.default
            try? files.removeItem(at: place)
            if files.fileExists(atPath: spare.path) { try files.moveItem(at: spare, to: place) } else { rmdir(place.deletingLastPathComponent().path) }  // only an empty folder goes
        }
    }
    /// Tells a running app to look again. Never while another home folder is being checked.
    private func refresh(_ theme: AppTheme) {
        guard HomeFolder.path == HomeFolder.real else { return }
        if theme.signal.count == 2 { Self.start("/usr/bin/pkill", ["-" + theme.signal[1], "-U", "\(getuid())", "-x", theme.signal[0]]) }
        if let command = theme.run { Self.start("/bin/sh", ["-c", command], in: theme.folder, isDark: template.isDark) }
    }
    static func start(_ program: String, _ arguments: [String], in folder: URL? = nil, isDark: Bool? = nil) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        let names = ["KALON_NAME": ThemeName.title, "KALON_FILE": ThemeName.file]
        process.environment = helperEnvironment.merging(isDark.map { names.merging(["KALON_MODE": $0 ? "dark" : "light"]) { $1 } } ?? names) { $1 }
        if let folder { process.currentDirectoryURL = folder }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { process.terminate() } }
        process.waitUntilExit()
    }
}
