import Foundation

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
