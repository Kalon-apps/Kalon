import Foundation

/// What a saved desktop can hold. Each is chosen when it is saved, and what was not chosen stays as it is when the desktop is used.
enum DesktopPart: String, CaseIterable {
    case wallpaper, colors, bar, launcher, files
}

/// The whole look of the desktop kept under a name: wallpaper, colours, bar, and how the launcher and the file manager look.
///
/// Each is a folder, `desktops/NAME`, in the settings folder. `bar.toml` is a bar as `SavedBars` keeps it, `desktop.toml` has a section for
/// each other part. Shortcuts, commands and places are never in it, so an old desktop brings back no old keys.
struct SavedDesktops {
    let settings: SettingsFile, launcher: SettingsFile, files: SettingsFile
    private let wallpaper: () -> URL?, hang: (URL) throws -> Void
    /// Tests give files and a wallpaper of their own.
    init(
        _ settings: SettingsFile, launcher: SettingsFile = Launcher.file, files: SettingsFile = FilesApp.file, wallpaper: @escaping () -> URL? = { ThemeJob.wallpaper },
        hang: @escaping (URL) throws -> Void = { if !Rehearsal.quiet { try ThemeJob.use(wallpaper: $0) } }
    ) {
        (self.settings, self.launcher, self.files, self.wallpaper, self.hang) = (settings, launcher, files, wallpaper, hang)
    }

    enum Problem: LocalizedError, Equatable {
        case name, nothing
        case missing(String), taken(String), picture(String), broken(String)
        var errorDescription: String? {
            switch self {
            case .name: "A desktop needs a name, without “/” and not starting with a dot."
            case .nothing: "Choose at least one thing to save."
            case .missing(let name): "There is no saved desktop called “\(name)”."
            case .taken(let name): "There is a desktop called “\(name)” already."
            case .picture(let name): "The wallpaper “\(name)” is no longer there. Everything else was changed."
            case .broken(let name): "The settings of \(name) have a mistake, so nothing was changed."
            }
        }
    }

    // MARK: places
    private var folder: URL { settings.url.deletingLastPathComponent() }
    private var desktops: URL { folder.appendingPathComponent("desktops") }
    /// The one before the last switch. Its dot keeps it out of the list.
    private var before: URL { desktops.appendingPathComponent(".before") }
    private func place(_ name: String) throws -> URL {
        guard let name = Shelf.safe(name.trimmingCharacters(in: .whitespaces)) else { throw Problem.name }
        return desktops.appendingPathComponent(name)
    }
    private func existing(_ name: String) throws -> URL {
        let place = try place(name)
        guard exists(place) else { throw Problem.missing(name) }
        return place
    }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    var names: [String] {
        ((try? FileManager.default.contentsOfDirectory(at: desktops, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { exists($0.appendingPathComponent("desktop.toml")) }.map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    /// What there is to save on this Mac.
    var offered: Set<DesktopPart> {
        Set(DesktopPart.allCases).subtracting(exists(launcher.url) ? [] : [.launcher]).subtracting(exists(files.url) ? [] : [.files])
    }
    func parts(of name: String) -> Set<DesktopPart> { (try? place(name)).flatMap(kept).map { Set($0.parts) } ?? [] }
    func picture(of name: String) -> URL? { (try? place(name)).flatMap(kept)?.picture }
    /// The bar in it, as text; nil when it has none.
    func bar(of name: String) -> String? { (try? place(name)).flatMap(kept)?.bar }
    /// The saved desktop that is exactly the one on the screen. Of several the one that holds the most.
    var current: String? {
        guard let now = try? Desktop(of: self, offered) else { return nil }
        return names.compactMap { name in (try? place(name)).flatMap(kept).map { (name, $0) } }
            .filter { $0.1.isPart(of: now) }.max { $0.1.parts.count < $1.1.parts.count }?.0
    }

    // MARK: keeping and using
    /// An older one of this name goes to the Trash.
    func save(_ name: String, _ parts: Set<DesktopPart>) throws {
        let place = try place(name)
        let desktop = try Desktop(of: self, parts.intersection(offered))
        guard !desktop.parts.isEmpty else { throw Problem.nothing }
        if exists(place) { try FileManager.default.trashItem(at: place, resultingItemURL: nil) }
        try write(desktop, to: place)
    }
    func use(_ name: String) throws { try put(existing(name)) }
    var canGoBack: Bool { exists(before) }
    /// Takes the last switch back. Done twice, it is there again.
    func goBack() throws { if canGoBack { try put(before) } }
    func rename(_ name: String, _ new: String) throws {
        let from = try existing(name), to = try place(new)
        guard !exists(to) || name.lowercased() == new.trimmingCharacters(in: .whitespaces).lowercased() else { throw Problem.taken(new) }
        try FileManager.default.moveItem(at: from, to: to)
    }
    func remove(_ name: String) throws { try FileManager.default.trashItem(at: existing(name), resultingItemURL: nil) }

    private func put(_ place: URL) throws {
        guard let desktop = kept(place) else { throw Problem.missing(place.lastPathComponent) }
        let parts = Set(desktop.parts).intersection(offered)
        // Everything is worked out before anything is written.
        let now = try Desktop(of: self, parts)
        let changes = try [settings, launcher, files].map { file in
            let old = exists(file.url) ? try file.read() : ""
            return (file, old, try desktop.laid(over: old, file.url == settings.url ? .settings : file.url == launcher.url ? .launcher : .files, parts, bars: SavedBars(settings)))
        }
        if let source = desktop.theme?["source"] as? String, parts.contains(.colors), source != "wallpaper" { Shelf.take("palettes/\(source).json", into: folder) }
        try? FileManager.default.removeItem(at: before)
        try write(now, to: before)
        var done: [(SettingsFile, String, String)] = []
        do {
            for (file, old, new) in changes where new != old {
                try file.write(new, over: old)
                done.append((file, old, new))
            }
        } catch {
            for (file, old, new) in done { try? file.write(old, over: new) }
            throw error
        }
        if parts.contains(.wallpaper), let picture = desktop.picture, picture.standardizedFileURL != wallpaper()?.standardizedFileURL {
            guard exists(picture) else { throw Problem.picture(picture.lastPathComponent) }
            try hang(picture)
        }
    }

    // MARK: the folder of one
    private func kept(_ place: URL) -> Desktop? {
        guard let text = try? String(contentsOf: place.appendingPathComponent("desktop.toml"), encoding: .utf8), let table = try? Toml.parse(text) else { return nil }
        return Desktop(table, bar: try? String(contentsOf: place.appendingPathComponent("bar.toml"), encoding: .utf8))
    }
    private func write(_ desktop: Desktop, to place: URL) throws {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        if let bar = desktop.bar { try Data(bar.utf8).write(to: place.appendingPathComponent("bar.toml")) }
        try Data(desktop.text.utf8).write(to: place.appendingPathComponent("desktop.toml"))
    }

    /// The parts of one desktop, saved or on the screen.
    private struct Desktop {
        enum Kind { case settings, launcher, files }
        var bar: String?
        /// The sections of `desktop.toml`: "wallpaper", "theme", "launcher_colors", "launcher", "launcher_match", "files.look" …
        private var sections: Table = [:]

        /// These stand in [theme] but are about which other apps follow.
        private static let notColors: Set = ["apps", "command"]
        private static let launcherColors = Set(Launcher.match.map(\.0))
        private static let follows = ["match_colors", "match_shape"]
        private static let filesParts = ["look", "list", "grid", "columns", "sidebar", "preview"]
        /// These are not about how it looks.
        private static let notLook: Set = ["places"]

        init(_ sections: Table, bar: String?) { (self.sections, self.bar) = (sections, bar) }
        /// The desktop as it is now.
        init(of all: SavedDesktops, _ parts: Set<DesktopPart>) throws {
            func table(_ file: SettingsFile, _ name: String) throws -> Table {
                do { return try Toml.parse(all.exists(file.url) ? file.read() : "") } catch is TomlError { throw Problem.broken(name) }
            }
            let settings = try table(all.settings, "Kalon")
            let look = parts.isDisjoint(with: [.launcher, .colors]) ? [:] : try table(all.launcher, LauncherApp.name)["appearance"] as? Table ?? [:]
            if parts.contains(.wallpaper), let picture = all.wallpaper() { sections["wallpaper"] = ["picture": picture.path] as Table }
            if parts.contains(.colors) {
                sections["theme"] = (settings["theme"] as? Table ?? [:]).filter { !Self.notColors.contains($0.key) }
                sections["launcher_colors"] = look.filter { Self.launcherColors.contains($0.key) }
            }
            if parts.contains(.bar) { bar = try SavedBars.bar(all.settings.read()) }
            if parts.contains(.launcher) {
                sections["launcher"] = look.filter { !Self.launcherColors.contains($0.key) }
                sections["launcher_match"] = (settings["launcher"] as? Table ?? [:]).filter { Self.follows.contains($0.key) }
            }
            if parts.contains(.files) {
                let files = try table(all.files, FilesApp.name)
                for part in Self.filesParts { sections["files_" + part] = (files[part] as? Table ?? [:]).filter { !Self.notLook.contains($0.key) } }
            }
        }

        var theme: Table? { sections["theme"] as? Table }
        var picture: URL? { (sections["wallpaper"] as? Table)?["picture"].flatMap { $0 as? String }.map { HomeFolder.full($0) } }
        var parts: [DesktopPart] {
            DesktopPart.allCases.filter {
                switch $0 {
                case .wallpaper: sections["wallpaper"] != nil
                case .colors: theme != nil
                case .bar: bar != nil
                case .launcher: sections["launcher"] != nil
                case .files: sections["files_look"] != nil
                }
            }
        }
        var text: String {
            "# A saved desktop of Kalon. A section that is not here is left alone when it is used.\n"
                + sections.keys.sorted().map { name in
                    let table = sections[name] as? Table ?? [:]
                    return "\n[\(name)]\n" + table.keys.sorted().map { "\(TomlEdit.name($0)) = \(TomlEdit.literal(table[$0]!))\n" }.joined()
                }.joined()
        }
        func isPart(of now: Desktop) -> Bool {
            guard (bar == nil) == (bar == nil || now.bar == nil), bar.map({ one in now.bar.map { SavedBars.isSame(one, $0) } ?? false }) ?? true else { return false }
            return sections.allSatisfy { name, table in
                guard let table = table as? Table, let other = now.sections[name] as? Table else { return false }
                return NSDictionary(dictionary: table).isEqual(to: other)
            }
        }

        /// The settings of one program with this desktop in them. What a section has and the desktop has not goes, so it is as usual again.
        func laid(over old: String, _ kind: Kind, _ parts: Set<DesktopPart>, bars: SavedBars) throws -> String {
            var text = old
            func lay(_ name: String, in path: [String], where fits: (String) -> Bool) throws {
                guard let new = sections[name] as? Table else { return }
                let now = try Toml.parse(text).get(path) as? Table ?? [:]
                for key in Set(now.keys).union(new.keys).sorted() where fits(key) {
                    if let value = new[key] {
                        if !NSDictionary(dictionary: [0: value]).isEqual(to: now[key].map { [0: $0] } ?? [:]) { text = TomlEdit.set(text, path, key, value) }
                    } else {
                        text = TomlEdit.set(text, path, key, nil)
                    }
                }
            }
            switch kind {
            case .settings:
                if parts.contains(.bar), let bar { text = try bars.text(old, with: bar) }
                if parts.contains(.colors) { try lay("theme", in: ["theme"]) { !Self.notColors.contains($0) } }
                if parts.contains(.launcher) { try lay("launcher_match", in: ["launcher"]) { Self.follows.contains($0) } }
            case .launcher:
                if parts.contains(.colors) { try lay("launcher_colors", in: ["appearance"]) { Self.launcherColors.contains($0) } }
                if parts.contains(.launcher) { try lay("launcher", in: ["appearance"]) { !Self.launcherColors.contains($0) } }
            case .files:
                guard parts.contains(.files) else { break }
                for part in Self.filesParts { try lay("files_" + part, in: [part]) { !Self.notLook.contains($0) } }
            }
            _ = try Toml.parse(text)  // never written with a mistake in it
            return text
        }
    }
}

/// The file manager that goes with the bar. Nothing depends on it.
enum FilesApp {
    static let name = "Theke"
    private static let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? NSHomeDirectory() + "/.config")
    static var file: SettingsFile { SettingsFile(home.appendingPathComponent(name.lowercased() + "/config.toml")) }
}
