import Foundation

extension Setting {
    /// What is wrong with this value, or nil. A wrong value is left out, so the bar uses the usual one instead of breaking.
    /// `folder` is where the extensions are.
    func problem(_ value: Any, in folder: URL? = nil) -> String? {
        switch type {
        case "switch": return value is Bool ? nil : "needs true or false"
        case "number": return Self.fits(value, limit) ? nil : value is Double ? outside : "needs a number without quotes"
        case "spacing":
            let all = value as? [Any] ?? [value]
            return all.allSatisfy { Self.fits($0, limit) } ? nil : all.allSatisfy { $0 is Double } ? outside : "needs a number, or a list of numbers"
        case "choice", "style": return (value as? String).map(options.contains) == true ? nil : "can be " + options.map { "“\($0)”" }.joined(separator: ", ")
        case "screens":
            let names = value as? [Any] ?? [value]
            guard names.allSatisfy({ $0 is String }) else { return "needs “all”, “main” or the names of screens" }
            return Screens.problem(names.compactMap { $0 as? String })
        case "color":
            return (value as? String).map(Theme.isColor) == true ? nil : "needs a colour such as \"primary\", \"primary/0.5\", \"#ff8800\" or \"none\""
        case "duration":
            return value is Double || (value as? String)?.range(of: #"^\d+(\.\d+)?[smh]?$"#, options: .regularExpression) != nil
                ? nil : "needs a time such as \"10s\", \"5m\" or \"1h\""
        case "list": return (value as? [Any])?.allSatisfy { $0 is String } == true ? nil : "needs a list of names"
        case "numbers":
            let all = (value as? [Any] ?? []).map { $0 as? Double }
            return !all.isEmpty && all.allSatisfy { $0.map((min...(most ?? max)).contains) ?? false }
                ? nil : "needs a list of numbers between \(TomlEdit.literal(min)) and \(TomlEdit.literal(most ?? max)), such as [2, 3]"
        case "shortcut":
            return (value as? String).map { $0.isEmpty || Keys.split($0) != nil } == true
                ? nil : "needs keys such as \"ctrl+cmd+z\", or \"\" for none"
        case "arrange":
            guard let names = value as? [Any] else { return "needs a list of names" }
            return names.first { !isKnown($0, in: folder) }.map {
                "has no “\($0)”. It can hold " + options.joined(separator: ", ") + (extensions ? " and the names of your extensions" : "")
            }
        case "layout":
            return (value as? [Any])?.allSatisfy { $0 is String || ($0 as? [Any])?.allSatisfy { $0 is String } == true || $0 is Table } == true
                ? nil : "needs a list of widget names"
        case "shown": return value is [Any] ? nil : "needs a list of names"
        case "icons": return (value as? Table)?.values.allSatisfy { $0 is String } == true ? nil : "needs names with an icon each"
        case "action":
            return (value as? String).map { !Actions.looksMisspelt($0) } == true
                ? nil : "is not something Kalon can do. Commands of your own need a path or a space, such as \"open -a Notes\""
        default: return value is String ? nil : "needs text in quotes"
        }
    }
    private func isKnown(_ name: Any, in folder: URL?) -> Bool {
        guard let name = name as? String else { return false }
        return options.contains(name) || extensions && folder.flatMap { Extension.installed(name, $0) } != nil
    }
    /// What is left of a list without the names nobody knows. One wrong name is no reason to lose the others. nil when nothing is left.
    func rest(of value: Any, in folder: URL) -> [Any]? {
        guard type == "arrange", let known = (value as? [Any])?.filter({ isKnown($0, in: folder) }), !known.isEmpty else { return nil }
        return known
    }
    /// How a text stands in its field. Only a format may hold line breaks, written as \\n; in a command those two signs mean something else.
    func shown(_ text: String) -> String { type == "format" ? text.replacingOccurrences(of: "\n", with: "\\n") : text }
    func typed(_ text: String) -> String { type == "format" ? text.replacingOccurrences(of: "\\n", with: "\n") : text }

    /// "5, 2x" as a list of numbers, each once and in order. What is too small to count is left out, and nothing is larger than allowed.
    func numbers(_ text: String) -> [Double]? {
        let all = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: " x×"))) }
        let good = Set(all.filter { $0 >= min }.map { Swift.min($0, most ?? max) }).sorted()
        return good.isEmpty ? nil : good
    }

    /// The sliders stay in the sensible range. The file may go well past it, but not so far that nothing can be drawn.
    private var limit: ClosedRange<Double> {
        let least = Swift.min(min, 0) * 4
        return least...Swift.max(least, most ?? Swift.max(max * 4, 1))  // an extension may name a `most` below it
    }
    private var outside: String { "must be between \(TomlEdit.literal(limit.lowerBound)) and \(TomlEdit.literal(limit.upperBound))" }
    private static func fits(_ value: Any, _ limit: ClosedRange<Double>) -> Bool { (value as? Double).map { $0.isFinite && limit.contains($0) } ?? false }

    /// A look may change how things look, and nothing else: no commands, no clicks, nothing about what is in the bar.
    var isAppearance: Bool {
        !hidden && ["number", "spacing", "switch", "choice", "style", "color", "font"].contains(type)
            && !["screens", "fullscreen", "auto_hide", "start_at_login"].contains(key)
    }
}

extension SettingsList {
    static let sections = ["bar", "style", "panel", "control", "calendar", "weather", "notifications", "popups", "shelf", "picker", "theme", "wallpaper", "zoom", "launcher"]

    /// Everything the bar understands, and what is wrong with the rest, the closest real name included.
    static func check(_ user: Table, in folder: URL) -> (good: Table, problems: [String]) {
        var problems: [String] = []
        /// `also` are names of sections inside this one.
        func clean(_ table: Any?, _ known: [Setting], _ place: String, also: [String] = []) -> Table {
            guard let table = table as? Table else {
                problems.append("[\(place)] is a section, not a setting")
                return [:]
            }
            let names = Dictionary(known.map { ($0.key, $0) }) { first, _ in first }
            return table.reduce(into: Table()) { good, item in
                if also.contains(item.key) { return }
                guard let setting = names[item.key] else {
                    if let hint = Bars.hint(item.key, item.value, in: place) {
                        problems.append(hint)
                        return
                    }
                    let near = (names.keys + also).min { (distance(item.key, $0), $0) < (distance(item.key, $1), $1) }
                    problems.append(
                        "“\(item.key)” in [\(place)] is not a setting" + (near.flatMap { distance(item.key, $0) <= 3 ? ". Did you mean “\($0)”?" : nil } ?? ""))
                    return
                }
                if let wrong = setting.problem(item.value, in: folder) {
                    problems.append("“\(item.key)” in [\(place)] \(wrong)")
                    good[item.key] = setting.rest(of: item.value, in: folder)
                } else {
                    good[item.key] = item.value
                }
            }
        }
        /// The sections that have a name of their own each.
        func parts(_ kind: String, _ value: Any) -> Table {
            (value as? Table ?? [:]).reduce(into: Table()) { all, part in
                switch kind {
                case "group":
                    if WidgetKinds.builtIn.contains(part.key) || Extension.installed(part.key, folder) != nil {
                        problems.append("The group “\(part.key)” has the same name as a widget. Rename the group")
                    }
                    all[part.key] = clean(part.value, of(kind), "group.\(part.key)")
                case "widget": all[part.key] = self.widget(part.key, part.value, folder, clean)
                default:
                    if let wrong = Bars.problem(part.key, part.value) { problems.append(wrong) } else { all[part.key] = clean(part.value, of(kind), "bars.\(part.key)") }
                }
            }
        }
        var good = Table()
        for (name, value) in user {
            switch name {
            case _ where sections.contains(name): good[name] = clean(value, of(name), name)
            case "bars", "group", "widget":
                guard value is Table else {
                    problems.append("“\(name)” is made of sections with a name each, such as [\(name).\(["bars": "side", "group": "system"][name] ?? "clock")]")
                    continue
                }
                good[name] = parts(name, value)
            default:
                let near = (sections + ["bars", "group", "widget"]).min { distance(name, $0) < distance(name, $1) }
                problems.append("[\(name)] is not a section" + (near.flatMap { distance(name, $0) < 3 ? ". Did you mean “\($0)”?" : nil } ?? ""))
            }
        }
        return (good, problems.sorted())
    }
    private static func widget(_ name: String, _ value: Any, _ folder: URL, _ clean: (Any?, [Setting], String, [String]) -> Table) -> Table {
        let given = (value as? Table)?["type"] as? String
        let type = given ?? (WidgetKinds.builtIn.contains(name) ? name : "script")
        let own = given == nil && type == "script" ? Extension.installed(name, folder)?.settings : nil
        let inner = type == "workspaces" ? states : []
        var good = clean(value, (own ?? []) + of("widget." + type) + of("widget"), "widget.\(name)", inner)
        for state in inner { if let table = (value as? Table)?[state] { good[state] = clean(table, of("state"), "widget.\(name).\(state)", []) } }
        return good
    }

    /// The part of a look file that a look is allowed to set.
    static func appearance(_ look: Table, in folder: URL) -> Table {
        func keep(_ table: Table, _ known: [Setting]) -> Table {
            let names = Set(known.filter(\.isAppearance).map(\.key))
            return table.filter { names.contains($0.key) }
        }
        let look = check(look, in: folder).good
        var out = Table()
        for name in ["bar", "style", "panel"] { out[name] = keep(look[name] as? Table ?? [:], of(name)) }
        out["group"] = (look["group"] as? Table ?? [:]).mapValues { keep($0 as? Table ?? [:], of("group")) }
        out["widget"] = Dictionary(
            uniqueKeysWithValues: (look["widget"] as? Table ?? [:]).filter { WidgetKinds.builtIn.contains($0.key) }.map { name, value in
                let value = value as? Table ?? [:]
                var kept = keep(value, of("widget." + name) + of("widget"))
                for state in states { if let table = value[state] as? Table { kept[state] = keep(table, of("state")) } }
                return (name, kept as Any)
            })
        return out
    }
}
