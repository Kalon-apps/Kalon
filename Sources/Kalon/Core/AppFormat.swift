import Foundation

/// How to colour one more app, as somebody shares it: a folder with a small TOML file and the templates it names.
/// Kalon's own form is read, and so are the ones of Noctalia's community and of matugen.
struct AppFormat: Identifiable {
    let id: String, theme: AppTheme
    private let table: Table, templates: [(name: String, data: Data)]
    /// What it would do, for the person to read before it is added.
    var deeds: [String] {
        theme.files.map { "Writes \($0.to)" } + (theme.line.map { ["Changes a line in \($0.file)"] } ?? [])
            + Set(theme.values.map(\.file)).sorted().map { "Changes a setting in \($0)" }
            + (theme.run.map { ["Then runs: \($0)" + (programs.isEmpty ? "" : ", a program that comes with it")] } ?? [])
    }
    /// Files beside the templates that its command names.
    private var programs: [URL] {
        (theme.run ?? "").split(separator: " ").compactMap { word in
            guard let name = Shelf.safe(String(word)) else { return nil }
            let file = theme.folder.appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
    }
    /// Light, dark and similar versions of one app count once.
    private static func title(_ part: String) -> String {
        part.replacingOccurrences(of: "-(light|dark|eink|paper|caelestia|theme).*$", with: "", options: .regularExpression).capitalized
    }

    // MARK: reading
    private static let names = ["app.toml", "apps.toml", "template.toml", "config.toml"]
    static func read(_ place: URL) throws -> [AppFormat] {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: place.path, isDirectory: &isFolder)
        let file = isFolder.boolValue ? names.map { place.appendingPathComponent($0) }.first { FileManager.default.fileExists(atPath: $0.path) } : place
        guard let file else {
            throw Template.Problem(what: "“\(place.lastPathComponent)” has no app.toml or template.toml, so there is nothing Kalon can read.")
        }
        let text = try SettingsFile(file).read()
        let all: Table
        do { all = try Toml.parse(text) } catch let error as TomlError {
            throw Template.Problem(what: "Line \(error.line) of \(file.lastPathComponent): \(error.message)")
        }
        let folder = file.deletingLastPathComponent()
        let tables = (all["templates"] as? Table).map { converted($0, all, folder) } ?? all.compactMapValues { $0 as? Table }
        let found = try tables.sorted { $0.key < $1.key }.map { try AppFormat($0.key, $0.value, folder) }
        guard !found.isEmpty else { throw Template.Problem(what: "\(file.lastPathComponent) does not say how to colour an app.") }
        return found
    }
    private init(_ id: String, _ table: Table, _ folder: URL) throws {
        func wrong(_ what: String) -> Template.Problem { Template.Problem(what: "\(table["name"] as? String ?? id): \(what)") }
        guard Shelf.safe(id) != nil, let first = AppTheme(id, table, folder: folder), !first.files.isEmpty else {
            throw wrong("it needs at least “needs” and “files”.")
        }
        var templates: [(String, Data)] = []
        var files: [Any] = []
        for (number, file) in first.files.enumerated() {
            let from = folder.appendingPathComponent(file.from).real
            guard from.path.hasPrefix(folder.real.path + "/") else { throw wrong("the template “\(file.from)” is outside of its folder.") }
            guard let data = try? Data(contentsOf: from), String(data: data, encoding: .utf8) != nil else {
                throw wrong("the template “\(file.from)” is missing.")
            }
            guard Self.isInHome(file.to) else { throw wrong("it wants to write \(file.to), which is not in your home folder.") }
            let name = first.files.count == 1 ? from.lastPathComponent : "\(number + 1)-\(from.lastPathComponent)"
            templates.append((name, data))
            var entry: Table = ["from": name, "to": file.to]
            if let side = file.side { entry["side"] = side }
            files.append(entry)
        }
        for path in [first.line?.file].compactMap({ $0 }) + first.values.map(\.file) where !Self.isInHome(path) {
            throw wrong("it wants to change \(path), which is not in your home folder.")
        }
        var table = table
        table["files"] = files
        guard let theme = AppTheme(id, table, folder: folder) else { throw wrong("it could not be read.") }
        (self.id, self.table, self.templates, self.theme) = (id, table, templates, theme)
    }
    private static func isInHome(_ path: String) -> Bool { path.hasPrefix("~/") && !path.components(separatedBy: "/").contains("..") }

    /// [templates.NAME] with input_path and output_path. A command that comes with one is not taken over, only mentioned.
    private static func converted(_ parts: Table, _ all: Table, _ folder: URL) -> [String: Table] {
        let catalog = (all["catalog"] as? Table)?.first
        var out: [String: Table] = [:]
        for (part, value) in parts.sorted(by: { $0.key < $1.key }) {
            guard let value = value as? Table, let from = value["input_path"] as? String, let given = value["output_path"] as? String else { continue }
            let title = (catalog?.value as? Table)?["name"] as? String ?? Self.title(part)
            let id = catalog?.key ?? title.lowercased().replacingOccurrences(of: " ", with: "-")
            var to = given
            for (old, new) in [
                ("${XDG_CONFIG_HOME}", "~/.config"), ("$XDG_CONFIG_HOME", "~/.config"), ("${HOME}", "~"), ("$HOME", "~"), (HomeFolder.real + "/", "~/"),
            ] {
                to = to.replacingOccurrences(of: old, with: new)
            }
            var app = out[id] ?? ["name": title, "needs": owner(to), "files": [Any]()]
            app["files"] = (app["files"] as? [Any] ?? []) + [["from": from.replacingOccurrences(of: "./", with: "", options: .anchored), "to": to] as Table]
            if value["post_hook"] != nil {
                app["tip"] = "It came with a command that Kalon does not run. If \(title) keeps its old colours, choose the new theme in \(title)."
            }
            out[id] = app
        }
        return out
    }
    /// The app's own folder, from a file in it: "~/.config/yazi/flavors/x" is in "~/.config/yazi".
    private static func owner(_ path: String) -> String {
        let parts = path.components(separatedBy: "/")
        let deep = path.hasPrefix("~/.config/") ? 3 : path.hasPrefix("~/Library/") ? 4 : 2
        return parts.count > deep ? parts[..<deep].joined(separator: "/") : parts.dropLast().joined(separator: "/")
    }

    // MARK: keeping
    static func folders(_ own: URL) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: own.appendingPathComponent("themes"), includingPropertiesForKeys: nil)) ?? []
        return all.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("app.toml").path) }.sorted { $0.path < $1.path }
    }
    /// One that was added before under this name makes room, and goes to the Trash.
    func add(to own: URL, _ template: Template?) throws {
        if let template {
            for (name, data) in templates {
                do { _ = try template.fill(String(decoding: data, as: UTF8.self)) } catch {
                    throw Template.Problem(what: "\(theme.name), \(name): \(error.localizedDescription)")
                }
            }
        }
        let files = FileManager.default
        let to = own.appendingPathComponent("themes/\(id)")
        let fresh = own.appendingPathComponent("themes/.\(id).new")
        try? files.removeItem(at: fresh)
        try files.createDirectory(at: fresh, withIntermediateDirectories: true)
        for (name, data) in templates { try data.write(to: fresh.appendingPathComponent(name)) }
        for file in programs { try files.copyItem(at: file, to: fresh.appendingPathComponent(file.lastPathComponent)) }
        var text = "# How Kalon colours \(theme.name). See themes/apps.toml in Kalon for everything that can stand here.\n\n[\(TomlEdit.name(id))]\n"
        for key in table.keys.sorted() { text += "\(TomlEdit.name(key)) = \(TomlEdit.literal(table[key]!))\n" }
        try Data(text.utf8).write(to: fresh.appendingPathComponent("app.toml"))
        if files.fileExists(atPath: to.path) { try files.trashItem(at: to, resultingItemURL: nil) }
        try files.moveItem(at: fresh, to: to)
    }
    /// A small one that works, to change into whatever is wanted.
    static func start(in own: URL) throws -> URL {
        var number = 1
        while FileManager.default.fileExists(atPath: own.appendingPathComponent("themes/my-app-\(number)").path) { number += 1 }
        let id = "my-app-\(number)"
        let folder = own.appendingPathComponent("themes/\(id)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(
            """
            # How Kalon colours an app. To share it, send this folder.
            [\(id)]
            name = "My app \(number)"
            # A file or folder that is there when you have the app.
            needs = "~/.config"
            # The template beside this file, and where the app reads its colours.
            files = [{ from = "colours.conf", to = "~/.config/\(id)/colours.conf" }]
            # A line for the app's own settings, so that it uses them:
            # line = { file = "~/.config/\(id)/config", text = "include colours.conf" }
            # A command that makes the running app look again:
            # run = "pkill -USR1 my-app"
            # It starts in this folder with KALON_MODE=dark or light, so it can also be a program here: run = "sh apply.sh"

            """.utf8
        ).write(to: folder.appendingPathComponent("app.toml"))
        try Data(
            """
            # Write it the way your app wants it, with a name in place of each colour:
            # default is the side in use, light and dark are always those. After it: hex, hex_stripped or rgb.
            background = {{colors.surface.default.hex}}
            foreground = {{colors.on_surface.default.hex}}
            accent = {{colors.primary.default.hex}}
            quiet = {{colors.on_surface_variant.default.hex}}
            red = {{colors.terminal_normal_red.default.hex}}
            green = {{colors.terminal_normal_green.default.hex}}

            """.utf8
        ).write(to: folder.appendingPathComponent("colours.conf"))
        return folder
    }
}
