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
    var all: [AppTheme], template: Template
    var tell: ((AppTheme) -> Bool)?
    /// What was there before, for each app that is on.
    private struct Before: Codable {
        var line: String?, values: [String?] = []
        /// The same, by the file each stands in: a list of vaults changes.
        var named: [String: String]?
    }
    private static var notes: URL { HomeFolder.full("~/Library/Application Support/Kalon/themed-apps.json") }
    private static func read() -> [String: Before] {
        (try? Data(contentsOf: notes)).flatMap { try? JSONDecoder().decode([String: Before].self, from: $0) } ?? [:]
    }
    private static func write(_ all: [String: Before]) throws {
        try FileManager.default.createDirectory(at: notes.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: notes, options: .atomic)
    }
    static var active: Set<String> { Set(read().keys) }

    /// The apps whose move from their old names is done. It is never done twice: what is chosen later is the person's own.
    private static var movedList: URL { HomeFolder.full("~/Library/Application Support/Kalon/moved-names.json") }
    private static func moved() -> Set<String> {
        Set((try? Data(contentsOf: movedList)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
    }

    /// Everything one change of colours does: old names move, then the colours are written. Tells what went wrong, by app.
    /// `tell` makes a running app look again; without it the app's signal and command do.
    static func run(_ chosen: [String], own: URL, shipped: URL, template: Template, tell: ((AppTheme) -> Bool)? = nil) -> [String] {
        let done = moved()
        let pending = Renaming.all(shipped).filter { chosen.contains($0.id) && !done.contains($0.id) }.sorted { $0.id < $1.id }
        var themes = AppThemes(all: AppTheme.all(own, shipped: shipped), template: template)
        themes.tell = tell
        var problems = themes.apply(chosen.filter { id in !pending.contains { $0.id == id } }, keeping: chosen)
        for renaming in pending {
            do { try themes.move(renaming, own: own, shipped: shipped) } catch {
                problems.append("\(themes.all.first { $0.id == renaming.id }?.name ?? renaming.id): \(error.localizedDescription)")
                // As it was. A format of the person's own still writes the old names, so it goes on colouring. The shipped
                // one would write the new names over the old, which the next try needs to read.
                if renaming.wroteOld(in: own) { problems += themes.apply([renaming.id], keeping: chosen).filter { !problems.contains($0) } }
            }
        }
        return problems
    }
    /// What a move that has begun still has to finish. It is written down, so that a run that was stopped is not the end.
    private struct Move: Codable { var old: [String], names: [String: String] }
    private static var movingList: URL { HomeFolder.full("~/Library/Application Support/Kalon/moving-names.json") }
    private static func moving() -> [String: Move] {
        (try? Data(contentsOf: movingList)).flatMap { try? JSONDecoder().decode([String: Move].self, from: $0) } ?? [:]
    }
    private static func note(_ move: Move?, of id: String) throws {
        var all = moving()
        all[id] = move
        try FileManager.default.createDirectory(at: movingList.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: movingList, options: .atomic)
    }

    /// One app to its new names, in this order: copies, the new theme, the app's settings, telling the app, and the
    /// old files last. Whatever fails before the app is told, every file gets back what it held.
    private func move(_ renaming: Renaming, own: URL, shipped: URL) throws {
        let id = renaming.id
        let wasOn = Self.active.contains(id)
        let begun = Self.moving()[id]
        let now = all.first { $0.id == id }
        let written = wasOn ? (now?.files ?? []).map { HomeFolder.full($0.to) } : []
        var names = renaming.names(ours: written)
        // Where no format of the person's own wrote the old names, only those that carry Kalon's name, or that one of
        // Kalon's files says, are Kalon's. Somebody's own matugen stays theirs.
        if begun == nil, !renaming.wroteOld(in: own) {
            names = names.filter { old, _ in old.localizedCaseInsensitiveContains(ThemeName.file) || renaming.was.theirs[old] != nil }
        }
        names.merge(begun?.names ?? [:]) { $1 }
        let format = renaming.formatFiles(in: own)
        let personal = format.contains { $0.lastPathComponent == "app.toml" }
        // Old files of Kalon's own list count only where no format of the person's own stood in its place.
        let listed = personal ? [] : renaming.was.files.compactMap { $0.value.isEmpty && !$0.key.hasPrefix("*") ? $0.key : nil }

        let settings = renaming.settingsFiles.map(\.url)
        for url in format + settings + written + listed.map(HomeFolder.full) { try Renaming.keep(url) }
        let before = Snapshot(format + settings + [Self.notes, Self.movingList])
        var made = Snapshot([])
        do {
            let found = try renaming.format(in: own, shipped: shipped, names: names) + listed
            let old = (begun?.old ?? []) + found.filter { !(begun?.old ?? []).contains($0) }
            try Self.note(Move(old: old, names: names), of: id)
            var next = self
            next.all = AppTheme.all(own, shipped: shipped)
            guard let theme = next.all.first(where: { $0.id == id }), theme.present else {
                before.restore()
                return
            }
            let targets = theme.files.map { HomeFolder.full($0.to) }
            let others = [theme.line?.file].compactMap { $0 }.map(HomeFolder.full) + theme.values.map { HomeFolder.full($0.file) }
            let carried = renaming.carried(old).map(\.to)
            for url in old.map(HomeFolder.full) + targets + others { try Renaming.keep(url) }
            made = Snapshot(targets + targets.map(Self.spare) + others + carried)
            // Only this app is written: whatever another app has wrong is not this move's trouble.
            let trouble = next.apply([id], keeping: next.all.map(\.id), telling: false)
            if let first = trouble.first { throw Template.Problem(what: String(first.drop { $0 != ":" }.dropFirst(2))) }
            if wasOn {
                try renaming.follow(old, names)
                try Self.point(theme, names)
                try Self.forget(id, names)
            }
            // The app looks again only now, when its files and settings agree. Its own program changes settings by itself,
            // so those are copied above.
            let told = next.told(theme)
            // Where only the app's program knows the theme in use, the old files wait until it has said yes, and the
            // next run asks again.
            guard !wasOn || told || !renaming.was.settings.isEmpty || theme.run == nil else { return }
            if wasOn {
                let new = Set(targets.map(\.path))
                try renaming.remove(old.filter { path in !new.contains(HomeFolder.full(path).path) }, names)
            }
            try Self.note(moved: id)
            try Self.note(nil, of: id)
        } catch {
            made.restore()
            before.restore()
            throw error
        }
    }
    /// The line and the values of the app's format, where they still say an old name.
    private static func point(_ theme: AppTheme, _ names: [String: String]) throws {
        if let line = theme.line {
            try SettingsFile(HomeFolder.full(line.file)).edit { text in
                text.components(separatedBy: "\n").map { $0 != line.text && Renaming.rename($0, names) == line.text ? line.text : $0 }.joined(separator: "\n")
            }
        }
        for value in theme.values {
            let file = SettingsFile(HomeFolder.full(value.file))
            let text = try file.read()
            guard let now = try Self.value(value, in: text) as? String, now != value.value,
                Renaming.renamed(value: now, names) == value.value
            else { continue }
            try file.write(Self.set(value, value.value, in: text), over: text)
        }
    }
    private static func note(moved id: String) throws {
        try FileManager.default.createDirectory(at: movedList.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(moved().union([id]).sorted()).write(to: movedList, options: .atomic)
    }
    /// What would be given back on switching off must not be a theme that is gone.
    private static func forget(_ id: String, _ names: [String: String]) throws {
        var all = read()
        guard var before = all[id] else { return }
        func gone(_ text: String?) -> Bool { text.map { Renaming.rename($0, names) != $0 } ?? false }
        if gone(before.line) { before.line = nil }
        before.values = before.values.map { gone($0) ? nil : $0 }
        before.named = before.named?.filter { !gone($0.value) }
        all[id] = before
        try write(all)
    }

    /// Tells what went wrong, by app.
    /// `keeping` are all the apps that are chosen, where `chosen` are the ones to write now.
    func apply(_ chosen: [String], keeping: [String]? = nil, telling: Bool = true) -> [String] {
        var problems: [String] = []
        var before = Self.read()
        for theme in all where before[theme.id] != nil && !(keeping ?? chosen).contains(theme.id) {
            do {
                try takeOut(theme, before[theme.id]!, files: theme.files, switchingOff: true)
                before[theme.id] = nil
                try Self.write(before)
                _ = told(theme)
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
                    if telling { _ = told(theme) }
                } else if try zip(theme.files, texts).map({ try save($1, to: $0.to) }).contains(true), telling {
                    _ = told(theme)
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
            try? takeOut(theme, before, files: done, switchingOff: false)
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
        if isThere, Self.left()[place.path] != Self.mark(place) || Self.left()[place.path] == nil, !files.fileExists(atPath: spare.path) { try files.moveItem(at: place, to: spare) }
        if (try? files.destinationOfSymbolicLink(atPath: place.path)) != nil {
            throw Template.Problem(what: "\(spare.lastPathComponent) is in the way. Move it somewhere else first.")
        }
    }
    /// Themes of ours that stayed behind when an app was switched off, by what they held then. As long as one holds
    /// that, it is not somebody's own to set aside.
    private static var leftList: URL { HomeFolder.full("~/Library/Application Support/Kalon/left-themes.json") }
    private static func left() -> [String: String] {
        (try? Data(contentsOf: leftList)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }
    private static func mark(_ place: URL) -> String? {
        (try? Data(contentsOf: place)).map { Insecure.MD5.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
    }
    private static func spare(_ place: URL) -> URL { place.deletingLastPathComponent().appendingPathComponent(place.lastPathComponent + ".before-kalon") }

    // MARK: the app's own settings
    private func remember(_ theme: AppTheme) throws -> Before {
        var before = Before()
        if let line = theme.line {
            before.line = try SettingsFile(HomeFolder.full(line.file)).read().components(separatedBy: "\n").last { Self.replaces(line, $0) }
        }
        var named: [String: String] = [:]
        before.values = try theme.values.map { value in
            let old = try Self.value(value, in: SettingsFile(HomeFolder.full(value.file)).read())
            // Only a name can be put back exactly as it was.
            guard old == nil || old is String else {
                throw Template.Problem(what: "Its “\(value.key)” in \(value.file) is more than a name, so it was left alone. Set it to “\(value.value)” there.")
            }
            named[value.file + "#" + value.key] = old as? String
            return old as? String
        }
        before.named = named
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
    private func takeOut(_ theme: AppTheme, _ before: Before, files gone: [AppTheme.File], switchingOff: Bool) throws {
        if let line = theme.line { try SettingsFile(HomeFolder.full(line.file)).edit { Self.remove(line, from: $0, before: before.line) } }
        for (index, value) in theme.values.enumerated() {
            let file = SettingsFile(HomeFolder.full(value.file))
            let text = try file.read()
            if try Self.value(value, in: text) as? String == value.value {
                let old = before.named.map { $0[value.file + "#" + value.key] } ?? (before.values.indices.contains(index) ? before.values[index] : nil)
                try file.write(Self.set(value, old, in: text), over: text)
            }
        }
        var stay = Self.left()
        // A theme with our name can be chosen inside the app. A file without it is the setting itself.
        let chosenByName = gone.contains { Self.carriesName($0.to) }
        for file in gone {
            let place = HomeFolder.full(file.to)
            let spare = Self.spare(place)
            let files = FileManager.default
            let givesBack = files.fileExists(atPath: spare.path)
            // Where Kalon set no line or value, or a setting still says the name, the person or a program chose the
            // theme. It stays, so that no setting names a theme that is gone.
            if switchingOff, !givesBack, (theme.line == nil && theme.values.isEmpty && chosenByName) || Self.stillNamed(theme) {
                stay[place.path] = Self.mark(place)
                continue
            }
            stay[place.path] = nil
            try? files.removeItem(at: place)
            if givesBack { try files.moveItem(at: spare, to: place) } else { rmdir(place.deletingLastPathComponent().path) }  // only an empty folder goes
        }
        if stay != Self.left() { try JSONEncoder().encode(stay).write(to: Self.leftList, options: .atomic) }
    }
    private static func carriesName(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        return url.lastPathComponent.localizedCaseInsensitiveContains(ThemeName.file) || url.deletingLastPathComponent().lastPathComponent == ThemeName.title
    }
    /// Whether a line about themes in the app's settings still says Kalon's name. The home folder's own path does not count.
    private static func stillNamed(_ theme: AppTheme) -> Bool {
        let about = ["theme", "include", "color", "colour", "skin", "import"]
        let files = Set([theme.line?.file].compactMap { $0 } + theme.values.map(\.file))
        return files.contains { file in
            let text = (try? SettingsFile(HomeFolder.full(file)).read()) ?? ""
            return text.replacingOccurrences(of: HomeFolder.full("~").path, with: "~").components(separatedBy: "\n").contains { line in
                line.localizedCaseInsensitiveContains(ThemeName.file) && about.contains { line.localizedCaseInsensitiveContains($0) }
            }
        }
    }

    /// Tells a running app to look again. Never while another home folder is being checked.
    /// Whether the app's own program, where it has one, said that all is well.
    private func told(_ theme: AppTheme) -> Bool {
        if let tell { return tell(theme) }
        guard HomeFolder.path == HomeFolder.real else { return true }
        if theme.signal.count == 2 { Self.start("/usr/bin/pkill", ["-" + theme.signal[1], "-U", "\(getuid())", "-x", theme.signal[0]]) }
        return theme.run.map { Self.start("/bin/sh", ["-c", $0], in: theme.folder, isDark: template.isDark) } ?? true
    }
    @discardableResult
    static func start(_ program: String, _ arguments: [String], in folder: URL? = nil, isDark: Bool? = nil) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        let names = ["KALON_NAME": ThemeName.title, "KALON_FILE": ThemeName.file]
        process.environment = helperEnvironment.merging(isDark.map { names.merging(["KALON_MODE": $0 ? "dark" : "light"]) { $1 } } ?? names) { $1 }
        if let folder { process.currentDirectoryURL = folder }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { process.terminate() } }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
