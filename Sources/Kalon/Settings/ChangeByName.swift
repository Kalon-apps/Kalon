import Foundation

/// Changes a setting from words, for the launcher and for scripts: `set bar.gap 12` or `change "clock text size 14"`.
extension SettingsModel {
    /// "bar.gap", "widget.clock.size"
    static func address(_ s: Setting, _ t: Target) -> String { (t.path + [s.key]).joined(separator: ".") }

    /// What to tell the person, or nil when the Settings app has to show it instead.
    func set(_ address: String, to typed: String) -> String? {
        guard let spot = everywhere.first(where: { spot in spot.settings.contains { Self.address($0, spot.target) == address } }),
            let setting = spot.settings.first(where: { Self.address($0, spot.target) == address })
        else { return "There is no setting “\(address)”." }
        return set(setting, spot.target, spot.place, to: typed)
    }
    private func set(_ s: Setting, _ t: Target, _ place: String, to typed: String) -> String? {
        let name = "\(place) · \(s.name)"
        let now = own(t, s.key) ?? inherited(t, s)
        switch s.value(typed, now: now) {
        case .unclear(let why): return "\(name): \(why)."
        case .cannot: return nil
        case .usual: set(t, s.key, nil)
        case .new(let value): set(t, s.key, value)
        }
        if let note { return note }
        func say(_ value: Any?) -> String {
            guard let value else { return "not set" }
            return (value as? Bool).map { $0 ? "on" : "off" } ?? (value as? String) ?? TomlEdit.literal(value)
        }
        let (before, after) = (say(now), say(own(t, s.key) ?? inherited(t, s)))
        return before == after ? "\(name) is \(after) already." : "\(name): \(before) → \(after)"
    }

    /// "top gap 20": the longest beginning that is the name of a setting, and the rest is what it becomes.
    /// nil when several fit equally well, or when nothing does: then the search in Settings is the better answer.
    func change(_ words: String) -> String? {
        let parts = words.replacingOccurrences(of: ":", with: " ").split(whereSeparator: \.isWhitespace).map(String.init).filter {
            !["to", "=", "kalon"].contains($0.lowercased())
        }
        guard !parts.isEmpty else { return nil }
        if let done = oneBar(parts.map { $0.lowercased() }) { return done }
        if parts.count > 1, let done = whole(Self.words(parts[0])[...], parts.dropFirst().joined(separator: " ")) { return done }
        for loose in [false, true] {
            for count in stride(from: parts.count, to: 0, by: -1) {
                let value = parts[count...].joined(separator: " ")
                if value.isEmpty, let last = parts.last, last.contains(where: \.isNumber) { continue }  // that is a value
                let asked = parts[..<count].flatMap { Self.words($0) }
                switch best(asked, value, loose) {
                case .one(let hit) where !value.isEmpty || hit.setting.type == "switch": return set(hit.setting, hit.target, hit.place, to: value)
                case .one(let hit):  // the value may be a word of the name too, such as "light or dark dark"
                    guard count > 1, ["choice", "style", "color"].contains(hit.setting.type), hit.setting.accepts(parts[count - 1], now: nil) else { return nil }
                    return set(hit.setting, hit.target, hit.place, to: parts[count - 1])
                case .many: return nil
                case .none: continue
                }
            }
        }
        return nil
    }
    private enum Best {
        case none, many
        case one(Hit)
    }
    private func best(_ asked: [String], _ value: String, _ loose: Bool) -> Best {
        guard !asked.isEmpty else { return .none }
        var seen = Set<String>()
        let fits = hits(asked, loose: loose).filter { hit in
            if hit.target.isLauncher { return false }  // the launcher has a list of its own settings
            return (value.isEmpty || hit.setting.accepts(value, now: own(hit.target, hit.setting.key) ?? inherited(hit.target, hit.setting))) && seen.insert(Self.address(hit.setting, hit.target)).inserted
        }
        guard let top = fits.map(\.score).max() else { return .none }
        var best = fits.filter { $0.score == top }
        if best.count > 1 {
            best = best.filter { hit in
                let place = Self.words(hit.place)
                let bare = asked.filter { !place.contains($0) }  // "side bar gap" is the gap
                return [Self.words(hit.setting.name), Self.words(hit.setting.key)].contains { $0 == asked || $0 == bare }
            }
        }
        if best.count > 1 { best = best.filter { $0.target == .bar } }
        return best.count == 1 ? .one(best[0]) : .many
    }
    /// The two things about one of several bars that are no row in Settings: "side bar edge left" and "side bar off".
    private func oneBar(_ words: [String]) -> String? {
        guard hasSeveralBars else { return nil }
        for name in config.names {
            for title in [Bars.fullTitle(name), Bars.title(name), name] {
                let called = title.lowercased().split(separator: " ").map(String.init)
                guard words.starts(with: called) else { continue }
                let rest = words.dropFirst(called.count).filter { !["edge", "position", "at"].contains($0) }
                if let word = rest.last, BarPlaces.edges.contains(word), rest.dropLast().allSatisfy({ $0 == "screen" }) {
                    set(.bar(called: name), "position", word)
                    return note ?? "\(Bars.fullTitle(name)): at the \(word)."
                }
                if rest.count == 1, let word = rest.first, ["on", "off", "show", "hide"].contains(word) {
                    switchBar(name, on: ["on", "show"].contains(word))
                    return note ?? "\(Bars.fullTitle(name)): \(["on", "show"].contains(word) ? "on" : "off")."
                }
            }
        }
        return nil
    }
    /// The few things that change the bar as a whole: "edge left", "look islands", "colours nord", "bar work".
    private func whole(_ first: ArraySlice<String>, _ value: String) -> String? {
        func pick(_ names: [String]) -> String? {
            let asked = value.lowercased().replacingOccurrences(of: " ", with: "-")
            guard !asked.isEmpty else { return nil }
            func plain(_ name: String) -> String { name.lowercased().replacingOccurrences(of: " ", with: "-") }
            let near = names.filter { plain($0).hasPrefix(asked) }
            return names.first { plain($0) == asked } ?? (near.count == 1 ? near[0] : nil)
        }
        switch first.first {
        case "edge", "position", "screen", "screens":  // "screen edge left" as well
            let words = value.lowercased().split(separator: " ").map(String.init).filter { $0 != "edge" }
            guard words.count == 1, let edge = BarPlaces.edges.first(where: { $0 == words[0] || words[0].count > 2 && $0.hasPrefix(words[0]) }) else { return nil }
            set(.bar, "position", edge)
            return note ?? "The bar is at the \(edge)."
        case "look":
            guard let look = pick(names("looks", "toml")) else { return nil }
            Shelf.take("looks/\(look).toml", into: dir)
            set(.bar, "look", look)  // the person's own changes stay: there is no Undo here
            return note ?? "Look: \(look)."
        case "colours", "colour", "palette", "palettes":
            guard let palette = pick(["wallpaper"] + names("palettes", "json")) else { return nil }
            use(palette: palette)
            return note ?? "Colours: \(palette)."
        case "bar", "saved":
            guard let name = pick(bars.names) else { return nil }
            bars { try $0.use(name) }
            return note ?? "Bar: \(name)."
        default: return nil
        }
    }

    /// One command for the launcher for each setting, by the name of its file. The name holds the search words,
    /// because the launcher looks there too.
    func commands(program: String, icon: String) -> [String: String] {
        var all: [String: String] = [:]
        for spot in everywhere where !spot.named && !spot.open.hasPrefix("launcher") && !spot.open.hasPrefix("extensions.launcher") {
            if case .widget(let name) = spot.target, !config.inUse.contains(name) { continue }
            for s in spot.settings where !s.hidden && s.name != s.key {
                let address = Self.address(s, spot.target)
                let words = Self.words(address) + Self.words(s.words).filter { !Self.words(address + " " + s.name).contains($0) }
                let file = LauncherCommands.file("kalon-set-", words)
                var simple = true
                if case .cannot = s.value("x", now: nil) { simple = false }
                let place = [.bar].contains(spot.target) ? "" : spot.place + ": "
                all[file] = LauncherCommands.command(
                    name: "Kalon: " + place + s.name,
                    about: (["Change this setting of the Kalon status bar."] + [s.help].filter { !$0.isEmpty }).joined(separator: " "),
                    symbol: "slider.horizontal.3", app: icon, output: simple ? "notify" : "silent", hint: simple && s.type != "switch" ? s.hint : nil,
                    run: "return ("
                        + LauncherCommands.exec([LauncherCommands.quoted(program), "\"set\"", LauncherCommands.quoted(address), LauncherCommands.typed]) + ")")
            }
        }
        return all
    }
}

extension Setting {
    enum Typed {
        case new(Any)
        /// Back to what it is when nobody sets it.
        case usual
        case unclear(String)
        /// Lists and pictures need more than a line of text.
        case cannot
    }
    func accepts(_ typed: String, now: Any?) -> Bool {
        switch value(typed, now: now) {
        case .new, .usual: true
        default: false
        }
    }
    /// What may be typed, in a few words.
    var hint: String {
        func number(_ value: Double) -> String { TomlEdit.literal(value) }
        switch type {
        case "number", "spacing": return "\(number(min)) to \(number(max)), or +\(number(step))"
        case "choice", "style": return options.joined(separator: ", ")
        case "color": return "primary, surface/0.5, #ff8800 or none"
        case "duration": return "10s, 5m or 1h"
        case "list": return "names with a comma between them"
        case "screens": return "all, main, or names of screens"
        default: return name
        }
    }
    func value(_ typed: String, now: Any?) -> Typed {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let word = text.lowercased()
        if ["reset", "default", "usual"].contains(word) { return .usual }
        if text.isEmpty, type != "switch" { return .unclear(hint) }
        var value: Any = self.typed(text)
        switch type {
        case "switch":
            if ["on", "yes", "true", "show"].contains(word) {
                value = true
            } else if ["off", "no", "false", "hide"].contains(word) {
                value = false
            } else if ["", "toggle"].contains(word) {
                value = !(now as? Bool ?? false)
            } else {
                return .unclear("on or off")
            }
        case "number", "spacing":
            let numbers = word.split { $0 == " " || $0 == "," }.map(String.init).map(number)
            guard let first = numbers.first.flatMap({ $0 }), !numbers.contains(where: { $0 == nil }), type == "spacing" || numbers.count == 1 else {
                return .unclear(hint)
            }
            if numbers.count == 1, let now = now as? Double, word.hasPrefix("+") || (word.hasPrefix("-") && min >= 0) {
                value = Swift.min(Swift.max(((now + first) * 1000).rounded() / 1000, min), max)
            } else {
                value = numbers.count == 1 ? first : numbers.compactMap { $0 }
            }
        case "choice", "style":
            let near = options.filter { $0 == word } + options.filter { $0.hasPrefix(word) } + options.filter { $0.contains(word) }
            guard let one = near.first, one == word || Set(options.filter { $0.hasPrefix(word) }).count < 2 else { return .unclear(hint) }
            value = one
        case "color": value = text.hasPrefix("#") ? text : word.replacingOccurrences(of: " ", with: "_")
        case "screens":
            // Only screens that are there or stand in the file. Any other words would leave the bar nowhere.
            let known = (now as? [Any] ?? [now ?? ""]).compactMap { $0 as? String }
            let names = text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { name in
                (Screens.words + known).first { $0.lowercased() == name.lowercased() } ?? Screens.called(name)
            }
            guard let first = names.first, !names.contains(nil) else { return .unclear(hint) }
            value = names.count == 1 ? first! : names.compactMap { $0 }
        case "list": value = text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        case "text", "folder", "font", "format", "duration", "symbol", "action": break
        default: return .cannot
        }
        return problem(value).map { .unclear($0) } ?? .new(value)
    }
    /// "50%" of something that goes from 0 to 1 is 0.5.
    private func number(_ text: String) -> Double? {
        let share = text.hasSuffix("%")
        let bare = share ? String(text.dropLast()) : text.hasSuffix("px") ? String(text.dropLast(2)) : text
        return Double(bare).flatMap { $0.isFinite ? (share && max <= 1 ? $0 / 100 : $0) : nil }
    }
}
