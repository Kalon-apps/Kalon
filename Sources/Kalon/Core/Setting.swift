import Foundation

/// One setting: what it is called, what it accepts, where it may be used. Read from Resources/settings.toml or an extension's own file.
struct Setting: Identifiable {
    let key: String, places: [String], without: [String], name: String, help: String, words: String, type: String, options: [String]
    /// The group it stands in.
    var section: String
    /// The most the file may hold, where more makes no sense. nil when it may go past the slider.
    let most: Double?
    let min: Double, max: Double, step: Double, hidden: Bool
    /// It waits behind "more", at the end of its group.
    var advanced: Bool
    /// Whether the short menu of a widget in the bar may have it.
    let inMenu: Bool
    /// The setting it depends on, and after it the values of that one with which it counts. Without values, anything but "none".
    let needs: [String]
    /// The number that decides instead of it, once that is not 0 and counts itself.
    let yields: String
    /// The only kinds of widgets that make use of it, when it says so, and those that make none.
    let only: [String], idle: [String]
    /// Its list takes the names of installed extensions as well.
    let extensions: Bool
    /// What it is when nobody sets it.
    var fallback: Any?
    var id: String { places.joined() + key }
    init(_ t: Table) {
        key = t["key"] as? String ?? ""
        places = (t["in"] as? [Any] ?? []).compactMap { $0 as? String }
        func list(_ key: String) -> [String] { (t[key] as? [Any] ?? []).compactMap { $0 as? String } }
        without = list("not")
        needs = list("needs")
        yields = t["yields"] as? String ?? ""
        only = list("only")
        idle = list("idle")
        name = t["name"] as? String ?? key
        help = t["help"] as? String ?? ""
        words = t["words"] as? String ?? ""
        type = t["type"] as? String ?? "text"
        section = t["section"] as? String ?? ""
        options = (t["options"] as? [Any] ?? []).compactMap { $0 as? String }
        min = t["min"] as? Double ?? 0
        max = t["max"] as? Double ?? 100
        most = t["most"] as? Double
        step = t["step"] as? Double ?? 1
        fallback = t["default"]
        extensions = t["extensions"] as? Bool ?? false
        hidden = t["hidden"] as? Bool ?? false
        advanced = t["advanced"] as? Bool ?? false
        inMenu = !hidden && !advanced && t["menu"] as? Bool ?? true
    }
}

enum SettingsList {
    static var file = Bundle.main.url(forResource: "settings", withExtension: "toml")
    static let all: [Setting] = {
        guard let u = file, let s = try? String(contentsOf: u, encoding: .utf8) else { return [] }
        do { return (try Toml.parse(s)["setting"] as? [Table] ?? []).map(Setting.init) } catch {
            NSLog("Kalon: settings list: \(error)")
            return []
        }
    }()
    static func of(_ place: String) -> [Setting] { all.filter { $0.places.contains(place) } }
    /// The buttons of the control center that are Kalon's own.
    static let buttons = Set(of("control").first { $0.key == "shortcuts" }?.options ?? [])
    /// How the bar looks and how it behaves are on different pages.
    static let look = of("bar").filter { !behaviours.contains($0.section) }
    static let behaviour = of("bar").filter { behaviours.contains($0.section) }
    /// The same for a bar beside the main one. What is about the whole program is left out.
    static let looksOfOne = of("bars").filter { !behaviours.contains($0.section) }
    static let behaviourOfOne = of("bars").filter { behaviours.contains($0.section) }
    private static let behaviours: Set = ["How it behaves", "With the rest of your Mac"]
    /// Shared widget settings, without those this kind of widget describes in its own way or has no use for.
    static func shared(with type: String) -> [Setting] {
        let own = Set(of("widget." + type).map(\.key))
        return of("widget").filter { !own.contains($0.key) && !$0.without.contains(type) }
    }

    /// The starting value of everything. Shared settings start in [style]; the rest where they belong.
    static let defaults: Table = {
        var t = Table()
        for s in all {
            if let v = s.fallback {
                for p in s.places.contains("style") ? ["style"] : s.places where p.contains(".") || sections.contains(p) {
                    t.set(p.components(separatedBy: ".") + [s.key], v)
                }
            }
        }
        return t
    }()

    /// A long list that says nothing about what matters, such as that of an extension, still starts short.
    static func calm(_ list: [Setting]) -> [Setting] {
        guard list.count > 8, list.allSatisfy({ !$0.advanced && $0.section.isEmpty }) else { return list }
        return list.enumerated().map { place, setting in
            var setting = setting
            setting.advanced = place >= 6
            return setting
        }
    }

    static let states = ["focused", "occupied", "empty"]

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        var row = Array(0...b.count)
        for i in 0..<a.count {
            var last = row[0]
            row[0] = i + 1
            for j in 0..<b.count {
                let c = Swift.min(row[j] + 1, row[j + 1] + 1, last + (a[i] == b[j] ? 0 : 1))
                last = row[j + 1]
                row[j + 1] = c
            }
        }
        return row[b.count]
    }

    /// The whole list as a commented file, for people who prefer the text file.
    static func reference() -> String {
        var out =
            "# Every setting, for reference. Written by build.sh from the settings list; the bar does not read it.\n# Most specific wins: a widget's state > the widget > its group > [style] > the look file.\n"
        let titles =
            [
                ("bar", "[bar]"), ("bars", "[bars.NAME]   # one more bar, as many as you like. What it does not say it takes from [bar], except its widgets"),
                ("style", "[style]   # all of these also work in [group.NAME] and [widget.NAME]"), ("group", "[group.NAME]"),
                ("widget", "[widget.NAME]"),
            ]
            + [
                "workspaces", "clock", "music", "volume", "brightness", "wifi", "tray", "battery", "bluetooth", "privacy", "modes", "notifications", "shelf",
                "spacer",
                "text", "script",
            ].map { ("widget.\($0)", $0 == "script" ? "[widget.YOUR_OWN]" : "[widget.\($0)]") }
            + [
                ("state", "[widget.workspaces.focused]   # also .occupied and .empty"), ("panel", "[panel]"), ("control", "[control]"),
                ("calendar", "[calendar]"), ("weather", "[weather]"), ("notifications", "[notifications]"), ("popups", "[popups]"), ("shelf", "[shelf]"), ("picker", "[picker]"),
                ("theme", "[theme]"),
                ("wallpaper", "[wallpaper]"), ("zoom", "[zoom]"), ("launcher", "[launcher]"),
            ]
        for (place, title) in titles {
            out += "\n\(title)\n"
            for s in of(place) where s.name != s.key || ["bar", "bars"].contains(place) {
                if ["group", "widget", "state"].contains(place), s.places.contains("style") { continue }
                let sample: Any =
                    s.fallback
                    ?? (["number", "spacing"].contains(s.type)
                        ? s.min
                        : s.type == "switch" ? false : ["list", "layout", "arrange", "numbers"].contains(s.type) ? [Any]() as Any : (s.options.first ?? "") as Any)
                let line = "\(s.key) = \(TomlEdit.literal(sample))"
                let notes = [s.name == s.key ? "" : s.name, s.options.isEmpty ? "" : s.options.joined(separator: ", ") + (s.extensions ? ", and the names of your extensions" : ""), s.help].filter { !$0.isEmpty }.joined(
                    separator: ". ")
                out += line.padding(toLength: Swift.max(34, line.count + 2), withPad: " ", startingAt: 0) + "# \(notes)\n"
            }
        }
        return out
    }
}
