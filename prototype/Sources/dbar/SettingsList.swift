import AppKit

/// One setting: what it is called, what it accepts, where it may be used. Read from Resources/settings.toml or an extension's own file.
struct Setting: Identifiable {
    let key: String, places: [String], name: String, help: String, words: String, type: String, section: String, options: [String]
    let min: Double, max: Double, step: Double, fallback: Any?, hidden: Bool, advanced: Bool
    var id: String { places.joined() + key }
    init(_ t: Table) {
        key = t["key"] as? String ?? ""; places = (t["in"] as? [Any] ?? []).compactMap { $0 as? String }
        name = t["name"] as? String ?? key; help = t["help"] as? String ?? ""; words = t["words"] as? String ?? ""; type = t["type"] as? String ?? "text"; section = t["section"] as? String ?? ""
        options = (t["options"] as? [Any] ?? []).compactMap { $0 as? String }
        min = t["min"] as? Double ?? 0; max = t["max"] as? Double ?? 100; step = t["step"] as? Double ?? 1
        fallback = t["default"]; hidden = t["hidden"] as? Bool ?? false; advanced = t["advanced"] as? Bool ?? false
    }
}

enum SettingsList {
    static let all: [Setting] = {
        guard let u = Bundle.main.url(forResource: "settings", withExtension: "toml"), let s = try? String(contentsOf: u, encoding: .utf8) else { return [] }
        do { return (try Toml.parse(s)["setting"] as? [Table] ?? []).map(Setting.init) } catch { NSLog("dbar: settings list: \(error)"); return [] }
    }()
    static func of(_ place: String) -> [Setting] { all.filter { $0.places.contains(place) } }
    /// Shared widget settings, without those this kind of widget describes in its own way.
    static func shared(with type: String) -> [Setting] { let own = Set(of("widget." + type).map(\.key)); return of("widget").filter { !own.contains($0.key) } }

    /// The starting value of everything. Shared settings start in [style]; the rest where they belong.
    static let defaults: Table = {
        var t = Table()
        for s in all { if let v = s.fallback { for p in s.places.contains("style") ? ["style"] : s.places where p.contains(".") || ["style", "bar", "panel", "theme", "wallpaper", "launcher"].contains(p) { t.set(p.components(separatedBy: ".") + [s.key], v) } } }
        return t
    }()

    static let states = ["focused", "occupied", "empty"]

    /// Names in the user's file that mean nothing, with the closest real name.
    static func unknown(in user: Table, config: Config) -> [String] {
        var out: [String] = []
        func check(_ t: Table, _ known: Set<String>, _ at: String) {
            for k in t.keys.sorted() where !known.contains(k) {
                let near = known.min { distance(k, $0) < distance(k, $1) }
                out.append("“\(k)” in [\(at)] is not a setting" + (near.map { distance(k, $0) <= 3 ? ". Did you mean “\($0)”?" : "" } ?? ""))
            }
        }
        func keys(_ p: String...) -> Set<String> { Set(all.filter { !$0.places.filter(p.contains).isEmpty }.map(\.key)) }
        for p in ["bar", "style", "panel", "theme", "wallpaper", "launcher"] { if let t = user[p] as? Table { check(t, keys(p), p) } }
        for (n, g) in user["group"] as? Table ?? [:] { check(g as? Table ?? [:], keys("group"), "group.\(n)") }
        for (n, w) in user["widget"] as? Table ?? [:] {
            let type = config.type(n), own = Set((Extension.installed(n, config.dir)?.settings ?? []).map(\.key))
            check(w as? Table ?? [:], keys("widget", "widget.\(type)").union(own).union(type == "workspaces" ? states : []), "widget.\(n)")
            if type == "workspaces" { for s in states { if let t = (w as? Table)?[s] as? Table { check(t, keys("state"), "widget.\(n).\(s)") } } }
        }
        for g in (user["group"] as? Table ?? [:]).keys.sorted() where Config.builtin.contains(g) || Extension.installed(g, config.dir) != nil { out.append("The group “\(g)” has the same name as a widget. Rename the group") }
        for k in user.keys where !["bar", "style", "panel", "theme", "wallpaper", "launcher", "group", "widget"].contains(k) { out.append("[\(k)] is not a section") }
        return out
    }
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b); var row = Array(0...b.count)
        for i in 0..<a.count { var last = row[0]; row[0] = i + 1; for j in 0..<b.count { let c = Swift.min(row[j] + 1, row[j + 1] + 1, last + (a[i] == b[j] ? 0 : 1)); last = row[j + 1]; row[j + 1] = c } }
        return row[b.count]
    }

    /// The whole list as a commented file, for people who prefer the text file.
    static func reference() -> String {
        var out = "# Every setting, for reference. Written by build.sh from the settings list; the bar does not read it.\n# Most specific wins: a widget's state > the widget > its group > [style] > the look file.\n"
        let titles = [("bar", "[bar]"), ("style", "[style]   # all of these also work in [group.NAME] and [widget.NAME]"), ("group", "[group.NAME]"), ("widget", "[widget.NAME]")]
            + ["workspaces", "clock", "music", "volume", "brightness", "wifi", "tray", "battery", "bluetooth", "privacy", "spacer", "text", "script"].map { ("widget.\($0)", $0 == "script" ? "[widget.YOUR_OWN]" : "[widget.\($0)]") }
            + [("state", "[widget.workspaces.focused]   # also .occupied and .empty"), ("panel", "[panel]"), ("theme", "[theme]"), ("wallpaper", "[wallpaper]"), ("launcher", "[launcher]")]
        for (place, title) in titles {
            out += "\n\(title)\n"
            for s in of(place) where s.name != s.key || place == "bar" {
                if ["group", "widget", "state"].contains(place), s.places.contains("style") { continue }
                let sample = s.fallback ?? (s.type == "number" || s.type == "spacing" ? s.min : s.type == "switch" ? false : s.type == "list" || s.type == "layout" ? [Any]() : s.options.first ?? "")
                let line = "\(s.key) = \(TomlEdit.literal(sample))"
                let notes = [s.name == s.key ? "" : s.name, s.options.isEmpty ? "" : s.options.joined(separator: ", "), s.help].filter { !$0.isEmpty }.joined(separator: ". ")
                out += line.padding(toLength: Swift.max(34, line.count + 2), withPad: " ", startingAt: 0) + "# \(notes)\n"
            }
        }
        return out
    }
}

/// Changes single settings in a file's text and leaves everything else, comments included, exactly as it was.
enum TomlEdit {
    static func literal(_ v: Any) -> String {
        switch v {
        case let s as String: return "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t") + "\""
        case let b as Bool where type(of: v) == Bool.self: return b ? "true" : "false"
        case let d as Double: let r = (d * 1000).rounded() / 1000; return r == r.rounded() && abs(r) < 1e12 ? String(Int(r)) : String(r)
        case let i as Int: return String(i)
        case let l as [Any]: return "[" + l.map(literal).joined(separator: ", ") + "]"
        case let t as Table: return "{ " + t.keys.sorted().map { name($0) + " = " + literal(t[$0]!) }.joined(separator: ", ") + " }"
        default: return "\"\""
        }
    }
    static func name(_ k: String) -> String { k.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? k : literal(k) }

    /// Bracket depth added by a line and where its comment starts, ignoring anything inside quotes.
    private static func scan(_ line: String) -> (depth: Int, comment: String.Index?) {
        var depth = 0, quote: Character?, skip = false
        for i in line.indices {
            let c = line[i]
            if skip { skip = false; continue }
            if let q = quote { if c == "\\", q == "\"" { skip = true } else if c == q { quote = nil }; continue }
            switch c { case "\"", "'": quote = c; case "[", "{": depth += 1; case "]", "}": depth -= 1; case "#": return (depth, i); default: break }
        }
        return (depth, nil)
    }
    private static func header(_ line: String) -> [String]? {
        let t = line.trimmingCharacters(in: .whitespaces); guard t.hasPrefix("[") else { return nil }
        let bare = String(scan(t).comment.map { t[..<$0] } ?? t[...])
        guard let p = try? Toml.parse(bare) else { return nil }
        var path: [String] = [], at = p
        while let k = at.keys.first { path.append(k); at = at[k] as? Table ?? [:] }
        return path
    }
    private struct Entry { let table: [String], key: String, lines: Range<Int> }
    private static func entries(_ lines: [String]) -> (entries: [Entry], headers: [(path: [String], line: Int)]) {
        var table: [String] = [], out: [Entry] = [], heads: [([String], Int)] = [], i = 0
        while i < lines.count {
            let l = lines[i], t = l.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { i += 1; continue }
            if let h = header(l) { table = h; heads.append((h, i)); i += 1; continue }
            var depth = scan(l).depth, end = i + 1
            while depth > 0, end < lines.count { depth += scan(lines[end]).depth; end += 1 }
            if let p = try? Toml.parse(lines[i..<end].joined(separator: "\n")) {
                var path: [String] = [], at: Any = p; let dots = keyDepth(l)
                while path.count < dots, let d = at as? Table, let k = d.keys.first { path.append(k); at = d[k]! }
                if let k = path.last { out.append(Entry(table: table + path.dropLast(), key: k, lines: i..<end)) }
            }
            i = end
        }
        return (out, heads)
    }
    private static func keyDepth(_ line: String) -> Int {
        var n = 1, quote: Character?
        for c in line { if let q = quote { if c == q { quote = nil } } else if c == "\"" || c == "'" { quote = c } else if c == "=" { break } else if c == "." { n += 1 } }
        return n
    }

    /// nil removes the setting.
    static func set(_ text: String, _ table: [String], _ key: String, _ value: Any?) -> String {
        var lines = text.components(separatedBy: "\n"); let (all, heads) = entries(lines)
        if let e = all.last(where: { $0.table == table && $0.key == key }) {
            guard let value else { lines.removeSubrange(e.lines); return lines.joined(separator: "\n") }
            let last = lines[e.lines.upperBound - 1], note = scan(last).comment.map { i -> String in
                let start = last[..<i].lastIndex { $0 != " " && $0 != "\t" }.map(last.index(after:)) ?? i; return String(last[start...])
            } ?? ""
            lines.replaceSubrange(e.lines, with: ["\(name(key)) = \(literal(value))\(note)"]); return lines.joined(separator: "\n")
        }
        guard let value else { return text }
        let entry = "\(name(key)) = \(literal(value))"
        if table.isEmpty {                                                       // before the first section
            lines.insert(entry, at: all.last { $0.table.isEmpty }?.lines.upperBound ?? heads.first?.line ?? lines.count)
        } else if let h = heads.last(where: { $0.path == table }) {
            let after = all.last { $0.table == table && $0.lines.lowerBound > h.line }?.lines.upperBound ?? h.line + 1
            lines.insert(entry, at: after)
        } else {
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            lines += ["", "[" + table.map(name).joined(separator: ".") + "]", entry, ""]
        }
        return lines.joined(separator: "\n")
    }
    /// Removes a whole section and the ones below it.
    static func remove(_ text: String, _ table: [String]) -> String {
        var lines = text.components(separatedBy: "\n"); let heads = entries(lines).headers
        for (n, h) in heads.enumerated().reversed() where Array(h.path.prefix(table.count)) == table {
            lines.removeSubrange(h.line..<(n + 1 < heads.count ? heads[n + 1].line : lines.count))
        }
        return lines.joined(separator: "\n")
    }
}

/// A folder with extension.toml (what it is and what it may do) and main.lua (what it does).
struct Extension: Identifiable {
    let id: String, name: String, version: String, author: String, about: String, icon: String, permissions: [String], settings: [Setting], dir: URL
    init?(_ dir: URL) {
        guard let s = try? String(contentsOf: dir.appendingPathComponent("extension.toml"), encoding: .utf8), let t = try? Toml.parse(s) else { return nil }
        self.dir = dir; id = dir.lastPathComponent; name = t["name"] as? String ?? id; version = t["version"] as? String ?? ""; author = t["author"] as? String ?? ""
        about = t["description"] as? String ?? ""; icon = t["icon"] as? String ?? "puzzlepiece.extension"
        permissions = (t["permissions"] as? [Any] ?? []).compactMap { $0 as? String }; settings = (t["setting"] as? [Table] ?? []).map(Setting.init)
    }
    static func installed(_ id: String, _ dir: URL) -> Extension? { id.contains("/") || id.isEmpty ? nil : Extension(dir.appendingPathComponent("extensions/\(id)")) }
    static func list(_ dir: URL) -> [Extension] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap(Extension.init).sorted { $0.name < $1.name }
    }
    static func explain(_ p: String) -> String {
        ["network": "Use the internet", "commands": "Run other programs on your Mac", "files": "Read your files"][p] ?? p
    }
    var data: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("dbar/\(id)") }
    var log: URL { data.appendingPathComponent("error.log") }

    /// macOS enforces this: whatever was not asked for is refused.
    func sandbox(host: String) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        var r = ["(version 1)", "(allow default)", "(deny file-write*)", "(allow file-write* (subpath \(q(data.path))) (literal \"/dev/null\"))"]
        if !permissions.contains("files") { r += ["(deny file-read-data (subpath \(q(NSHomeDirectory()))) (subpath \"/Volumes\"))", "(allow file-read-data (subpath \(q(dir.path))) (subpath \(q(data.path))) (literal \(q(host))))"] }
        if !permissions.contains("network") { r.append("(deny network*)") }
        if !permissions.contains("commands") {
            r += ["(deny process-exec)", "(allow process-exec (literal \(q(host))))"]
            if permissions.contains("network") { r.append("(allow process-exec (literal \"/bin/sh\") (literal \"/bin/bash\") (literal \"/usr/bin/curl\"))") }
        }
        // Never: controlling other apps, or asking the system to open things on its behalf.
        r += ["(deny appleevent-send)", "(deny lsopen)"]
        return r.joined(separator: "\n")
    }
}
