import Foundation

/// Bars kept under a name, to switch between them. With several bars they are kept together. Each is one file, `bars/NAME.toml` in the settings folder: the parts of
/// the settings that are about the bar, word for word and with their notes.
struct SavedBars {
    let settings: SettingsFile
    init(_ settings: SettingsFile) { self.settings = settings }

    /// What a bar is made of. Everything else, such as colours, launcher and notifications, stays as it is.
    private static let parts = ["bar", "bars", "style", "group", "widget", "panel"]
    /// These stand in [bar] but are about this Mac. The screens of another bar belong to how the bars share the place, so they stay with it.
    private static let ofThisMac = ["start_at_login", "hide_apple_menu", "wm_room", "wm_gap", "screens", "saved"]

    enum Problem: LocalizedError {
        case name
        case missing(String)
        case taken(String)
        case unclear
        var errorDescription: String? {
            switch self {
            case .name: "A bar needs a name, without “/” and not starting with a dot."
            case .missing(let name): "There is no saved bar called “\(name)”."
            case .taken(let name): "There is a bar called “\(name)” already."
            case .unclear: "The two settings files could not be put together, so nothing was changed."
            }
        }
    }

    private var folder: URL { settings.url.deletingLastPathComponent() }
    private func file(_ name: String) throws -> SettingsFile {
        guard let name = Shelf.safe(name.trimmingCharacters(in: .whitespaces)) else { throw Problem.name }
        return SettingsFile(folder.appendingPathComponent("bars/\(name).toml"))
    }
    private func exists(_ name: String) -> Bool { (try? file(name)).map { FileManager.default.fileExists(atPath: $0.url.path) } ?? false }
    var names: [String] { Shelf.names("bars", "toml", in: [folder]) }
    /// The saved bar in use, changed since or not.
    var current: String? {
        ((try? Toml.parse(settings.read()))?.get(["bar", "saved"]) as? String).flatMap { exists($0) ? $0 : nil }
    }
    /// Whether the bar on the screen differs from every saved one.
    var changed: Bool {
        guard let now = try? table(settings.read()) else { return false }
        return !names.contains { (try? table(self.file($0).read())).map { Self.same($0, now) } ?? false }
    }
    /// The one after the bar in use, for a single key that goes round.
    var next: String? {
        let names = names
        guard let at = current.flatMap(names.firstIndex) else { return names.first }
        return names.count > 1 ? names[(at + 1) % names.count] : nil
    }

    // MARK: keeping and using
    /// An older one of this name goes to the Trash.
    func save(_ name: String) throws {
        let file = try file(name)
        let own = file.url.deletingPathExtension().lastPathComponent
        try keep(settings.read(), as: file)
        try settings.put("bar", "saved", own)
    }
    func use(_ name: String) throws {
        let file = try file(name)
        guard exists(name) else { throw Problem.missing(name) }
        let bar = try file.read()
        let old = try settings.read()
        let new = try Self.joined(Self.bar(bar), old, name: file.url.deletingPathExtension().lastPathComponent)
        if changed { try keep(old, as: self.file(spare)) }
        try settings.write(new, over: old)
    }
    func rename(_ name: String, _ new: String) throws {
        let from = try file(name)
        let to = try file(new)
        guard exists(name) else { throw Problem.missing(name) }
        guard !exists(new) || name.lowercased() == new.lowercased() else { throw Problem.taken(new) }
        let used = current == name
        try FileManager.default.moveItem(at: from.url, to: to.url)
        if used { try settings.put("bar", "saved", to.url.deletingPathExtension().lastPathComponent) }
    }
    func remove(_ name: String) throws { try FileManager.default.trashItem(at: file(name).url, resultingItemURL: nil) }

    /// Where unsaved changes go when another bar is chosen.
    private var spare: String {
        guard let current else { return "Unsaved" }
        return current.hasSuffix("nsaved)") || current == "Unsaved" ? current : current + " (unsaved)"
    }
    private func keep(_ text: String, as file: SettingsFile) throws {
        let new = try Self.bar(text)
        let old = try file.read()
        guard new != old else { return }
        if !old.isEmpty { try FileManager.default.trashItem(at: file.url, resultingItemURL: nil) }
        try file.write(new, over: "")
    }

    // MARK: for saved desktops
    /// The settings with this bar in them. It has the name of the saved bar it is equal to, if there is one.
    func text(_ settings: String, with bar: String) throws -> String {
        let name = names.first { (try? file($0).read()).map { Self.isSame($0, bar) } ?? false }
        return try Self.joined(bar, settings, name: name)
    }
    static func isSame(_ one: String, _ other: String) -> Bool {
        guard let one = try? about(Toml.parse(one), bar: true), let other = try? about(Toml.parse(other), bar: true) else { return false }
        return same(one, other)
    }

    // MARK: the text
    private func table(_ text: String) throws -> Table { try Self.about(Toml.parse(text), bar: true) }
    /// The half of the settings that is about the bar, or the other half.
    private static func about(_ all: Table, bar: Bool) -> Table {
        var half = all.filter { parts.contains($0.key) == bar }
        let own = (all["bar"] as? Table ?? [:]).filter { ofThisMac.contains($0.key) != bar && $0.key != "saved" }
        half["bar"] = own.isEmpty ? nil : own
        return half
    }
    private static func same(_ one: Table, _ other: Table) -> Bool { NSDictionary(dictionary: one).isEqual(to: other) }

    /// Only the parts that make up the bar.
    static func bar(_ text: String) throws -> String {
        var body = split(text).body
        for name in try Toml.parse(text).keys.sorted() where !parts.contains(name) { body = TomlEdit.remove(body, [name]) }
        for key in ofThisMac { body = TomlEdit.set(body, ["bar"], key, nil) }
        return trimmed(body)
    }
    /// The settings with this bar in them instead of the one there was.
    private static func joined(_ bar: String, _ text: String, name: String?) throws -> String {
        let old = try Toml.parse(text)
        let (head, body) = split(text)
        var rest = parts.reduce(body) { TomlEdit.remove($0, [$1]) }
        var new = bar
        // Settings above the first section belong to no section, so they cannot follow one.
        for entry in try Toml(rest).entries where entry.section == -1 && !entry.inside {
            new = TomlEdit.set(new, Array(entry.path.dropLast()), entry.path.last!, old.get(entry.path))
            rest = TomlEdit.set(rest, Array(entry.path.dropLast()), entry.path.last!, nil)
        }
        for key in ofThisMac { if let value = old.get(["bar", key]) { new = TomlEdit.set(new, ["bar"], key, value) } }
        new = head + trimmed(TomlEdit.set(new, ["bar"], "saved", name)) + (trimmed(rest).isEmpty ? "" : "\n" + trimmed(rest))
        // Both halves must have come through whole.
        let result = try Toml.parse(new)
        guard try same(about(result, bar: true), about(Toml.parse(bar), bar: true)), same(about(result, bar: false), about(old, bar: false)) else {
            throw Problem.unclear
        }
        return new
    }
    /// Notes at the very top, up to an empty line, are about the whole file.
    private static func split(_ text: String) -> (head: String, body: String) {
        guard text.hasPrefix("#"), let end = text.range(of: "\n\n"),
            text[..<end.lowerBound].components(separatedBy: "\n").allSatisfy({ $0.hasPrefix("#") })
        else { return ("", "\n" + text) }  // so that no note is on the first line, where it would count as the file's
        return (String(text[..<end.upperBound]), "\n" + text[end.upperBound...])
    }
    private static func trimmed(_ text: String) -> String {
        let bare = text.trimmingCharacters(in: .newlines)
        return bare.isEmpty ? "" : bare + "\n"
    }
}
