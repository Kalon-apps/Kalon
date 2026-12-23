import AppKit

/// Any number of bars. `[bar]` is the main one, and each `[bars.NAME]` is one more.
///
/// The settings of one bar are a Config in which "bar" says what applies to that one. Whoever draws a bar, or a panel at it,
/// reads them as if there were no others.
extension Config {
    static let main = "main"
    /// The main one, then the others as they stand in the file.
    var bars: [Config] { names.compactMap(bar) }
    func bar(_ name: String) -> Config? { Config(self, bar: name) }
    var isMain: Bool { name == Self.main }

    var barsOn: [Config] { bars.filter { $0.flag("bar", "enabled") } }

    /// The widgets of all bars that are switched on, each once.
    var inUse: [String] {
        var seen = Set<String>()
        return barsOn.flatMap(\.widgets).filter { seen.insert($0).inserted }
    }

    /// A bar has what the main one has, except what it says itself and what only one bar can have: its widgets, and whether it is there.
    static func bar(_ own: Table, under main: Table) -> Table {
        own.merged(over: main.merging(["enabled": true, "left": [Any](), "center": [Any](), "right": [Any]()]) { $1 })
    }

    /// "all", "main", or names of screens. A part of a name is enough.
    func isOn(screen: @autoclosure () -> String, isMain: Bool) -> Bool {
        let wish = root.get(["bar", "screens"])
        return (wish as? [Any] ?? [wish ?? "all"]).compactMap { $0 as? String }.contains {
            switch $0.lowercased() {
            case "all": true
            case "main": isMain
            case "": false
            default: screen().localizedCaseInsensitiveContains($0)
            }
        }
    }
}

/// What can be wrong about the sections of bars, besides the settings in them.
enum Bars {
    /// Where its settings stand in the file.
    static func section(_ name: String) -> [String] { name == Config.main ? ["bar"] : ["bars", name] }
    /// "left-bar" becomes "Left bar".
    static func title(_ name: String) -> String {
        if name == Config.main { return "Main bar" }
        let words = name.replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression)
        return words.prefix(1).uppercased() + words.dropFirst()
    }
    /// The same in a sentence or among other things, where "Side" alone could be anything.
    static func fullTitle(_ name: String) -> String {
        let title = title(name)
        return title.lowercased().split(separator: " ").contains("bar") ? title : title + " bar"
    }
    static func problem(_ name: String, _ value: Any) -> String? {
        if name == Config.main { return "The bar “main” is the one in [bar]. Write its settings there, or choose another name" }
        guard value is Table else { return "“\(name)” in [bars] needs the name of a bar around it, as in [bars.side]" }
        return Shelf.safe(name) == nil ? "The bar “\(name)” needs a name without “/” that does not start with a dot" : nil
    }
    /// A real setting in the wrong place.
    static func hint(_ key: String, _ value: Any, in place: String) -> String? {
        if place == "bar", value is Table { return "[bar.\(key)] is written [bars.\(key)]" }
        guard place.hasPrefix("bars."), SettingsList.of("bar").contains(where: { $0.key == key }) else { return nil }
        return "“\(key)” in [\(place)] is about all bars. It belongs in [bar]"
    }
}

/// The names of screens, as they are typed and as they stand in the file.
enum Screens {
    static let words = ["all", "main"]
    /// AppKit knows them only on the main thread, where the bars and the settings app read the file. Elsewhere none counts as known.
    static var connected: [String] { Thread.isMainThread ? NSScreen.screens.map(\.localizedName) : [] }

    /// The screen meant by a part of its name that begins a word, such as "dell". nil when none is meant, or more than one.
    static func called(_ typed: String, in connected: [String] = connected) -> String? {
        let asked = typed.lowercased()
        guard asked.count > 2 else { return nil }
        let found = Set(connected.filter { (" " + $0.lowercased()).contains(" " + asked) })
        return found.count == 1 ? found.first : nil
    }
    /// What is wrong with names that leave a bar without a screen. One that is only unplugged is no mistake, a slip of the finger is.
    static func problem(_ wish: [String], connected: @autoclosure () -> [String] = connected) -> String? {
        if wish.isEmpty { return nil }  // an empty list is meant: no screen
        let names = wish.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if names.isEmpty { return "names no screen. Write “all”, or switch the bar off with enabled = false" }
        if names.contains(where: { words.contains($0.lowercased()) }) { return nil }
        let here = connected()
        if names.contains(where: { name in here.contains { $0.localizedCaseInsensitiveContains(name) } }) { return nil }
        let real = words.reversed() + here + here.flatMap { $0.split(separator: " ").map(String.init) }
        return names.lazy.compactMap { name in real.first { isSlip(name, of: $0) } }.first.map { "has an unknown name. Did you mean “\($0)”?" }
    }
    /// Almost the same letters. The number in a name tells two screens apart, so there one digit is no slip.
    private static func isSlip(_ typed: String, of name: String) -> Bool {
        let (typed, name) = (typed.lowercased(), name.lowercased())
        guard name.count > 2, typed.filter(\.isNumber) == name.filter(\.isNumber) else { return false }
        return typed.sorted() == name.sorted() || SettingsList.distance(typed, name) <= (name.count > 5 ? 2 : 1)
    }
}
