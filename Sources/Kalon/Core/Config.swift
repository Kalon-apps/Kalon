import AppKit

func number(_ v: Any?) -> CGFloat? { (v as? Double).map { CGFloat($0) } }

/// Settings = built-in defaults, then the chosen look file, then the user's file on top.
struct Config {
    private(set) var root: Table
    let dir: URL
    /// What applies when the user's file says nothing: the look over the defaults.
    let base: Table, user: Table
    /// Mistakes in the user's file. The settings they are in are left out of `user`.
    let problems: [String]
    /// The bar that "bar" is about here, and the names of all, the main one first. More in Bars.swift.
    private(set) var name = Config.main
    let names: [String]
    private let mainBar: Table
    /// Widgets that are in no bar and show in this one for now.
    private var guests: (bar: String, widgets: [String])?

    init(file: SettingsFile) throws { self.init(user: try Toml(file.read()), dir: file.url.deletingLastPathComponent()) }
    init(user file: Toml, dir: URL) { self.init(user: file.root, dir: dir, order: file.names(in: "bars")) }
    /// `order` is that of the bars in the file, which a table does not know.
    init(user given: Table, dir: URL, order: [String] = []) {
        self.dir = dir
        (user, problems) = SettingsList.check(given, in: dir)
        base = Config.look(user.get(["bar", "look"]) as? String ?? "flat", dir).merged(over: SettingsList.defaults)
        root = IconColors.understood(user.merged(over: base), user)
        mainBar = root["bar"] as? Table ?? [:]
        let others = Set((user["bars"] as? Table ?? [:]).keys)
        names = [Config.main] + order.filter(others.contains) + others.subtracting(order).sorted()
        findGroups()
    }
    /// The same settings, as another bar has them.
    init?(_ all: Config, bar name: String) {
        guard all.names.contains(name) else { return nil }
        self = all
        self.name = name
        root["bar"] = name == Config.main ? mainBar : Config.bar(user.get(["bars", name]) as? Table ?? [:], under: mainBar)
        findGroups()
    }
    private mutating func findGroups() {
        (groupOf, alone) = ([:], [])
        for side in ["left", "center", "right"] {
            for group in groups(side) {
                if let name = group.name {
                    for widget in group.widgets { groupOf[widget] = name }
                } else if group.widgets.count == 1 {
                    alone.insert(group.widgets[0])
                }
            }
        }
    }

    static func lookFile(_ name: String, _ dir: URL) -> URL { dir.appendingPathComponent("looks/\(Shelf.safe(name) ?? "flat").toml") }
    var lookFile: URL { Self.lookFile(str("bar", "look"), dir) }
    static func look(_ name: String, _ dir: URL) -> Table {
        guard let text = try? SettingsFile(lookFile(name, dir)).read(), let table = try? Toml.parse(text) else { return [:] }
        return SettingsList.appearance(table, in: dir)
    }
    func list(_ t: String, _ k: String) -> [String] { (root.get([t, k]) as? [Any] ?? []).compactMap { $0 as? String } }
    func num(_ t: String, _ k: String) -> CGFloat { CGFloat(root.get([t, k]) as? Double ?? 0) }
    func str(_ t: String, _ k: String) -> String { root.get([t, k]) as? String ?? "" }
    func flag(_ t: String, _ k: String) -> Bool { root.get([t, k]) as? Bool ?? false }

    /// The most specific setting wins: a widget's state, the widget, its group, then the shared [style].
    /// Box settings (background, border, height...) of a group describe the group's own box, so they do not pass down.
    static let boxOnly: Set = [
        "background", "background_opacity", "corners", "enabled", "fold", "border", "border_width", "height", "padding", "padding_start", "padding_end",
        "margin", "margin_before", "margin_after", "gap", "separator", "radius", "opacity",
    ]
    static let notShared: Set = ["background", "border"]
    /// Widgets that stand on their own. They draw their own box, so every box setting works on each one.
    private(set) var alone: Set<String> = []
    func style(_ w: String, _ k: String, _ state: String? = nil) -> Any? {
        if let s = state {
            if let v = root.get(["widget", w, s, k]) { return v }
            if Self.notShared.contains(k) { return nil }
            if k == "background_opacity" { return 1.0 }
        }
        if let v = root.get(["widget", w, k]), !(v is Table) { return v }
        if let g = groupOf[w], !Self.boxOnly.contains(k), let v = root.get(["group", g, k]) { return v }
        return Self.notShared.contains(k) && !alone.contains(w) ? nil : root.get(["style", k])
    }
    /// In a look without a bar background, the boxes are the bar, so the bar's opacity reaches them.
    var through: CGFloat { ["none", ""].contains(str("bar", "background")) ? num("bar", "background_opacity") : 1 }
    /// A group's own box. Groups without a name use [style].
    func box(_ g: String?, _ k: String) -> Any? {
        g.flatMap { root.get(["group", $0, k]) } ?? (Self.boxOnly.subtracting(["padding"]).contains(k) ? root.get(["style", k]) : nil)
    }
    /// One number, or a list with a number for each space. A short list repeats its last number.
    static func space(_ v: Any?, _ i: Int) -> CGFloat {
        if let d = v as? Double { return CGFloat(d) }
        guard let l = v as? [Any], !l.isEmpty else { return 0 }
        return CGFloat(l[min(i, l.count - 1)] as? Double ?? 0)
    }
    /// "margin" sets both sides; "margin_before" and "margin_after" set one.
    static func edge(_ get: (String) -> Any?, _ k: String, _ side: String) -> CGFloat { CGFloat(get("\(k)_\(side)") as? Double ?? get(k) as? Double ?? 0) }
    /// The app whose music is shown, by its identifier, or "any".
    var player: String {
        let name = own("music", "player") as? String ?? "spotify"
        return name == "spotify" ? MusicSource.spotify : name
    }
    var watchesScreen: Bool { inUse.contains { type($0) == "privacy" && own($0, "screen") as? Bool == true } }
    func own(_ w: String, _ k: String) -> Any? { root.get(["widget", w, k]) }
    /// The palettes or wallpapers that come first, by the name of their file.
    func favorites(_ table: String) -> [String] { (root.get([table, "favorites"]) as? [Any] ?? []).compactMap { $0 as? String } }
    /// The same list with this one added, or taken out when it is there already.
    func favorites(_ table: String, turning name: String) -> [String] {
        let now = favorites(table)
        return now.contains(name) ? now.filter { $0 != name } : now + [name]
    }
    func snum(_ w: String, _ k: String, _ s: String? = nil) -> CGFloat { CGFloat(style(w, k, s) as? Double ?? 0) }
    func sstr(_ w: String, _ k: String, _ s: String? = nil) -> String { style(w, k, s) as? String ?? "" }

    /// A widget is built in, or custom if it has its own settings or something has been pushed to it.
    func type(_ w: String) -> String {
        if let t = own(w, "type") as? String { return t }
        if WidgetKinds.builtIn.contains(w) { return w }
        if Extension.installed(w, dir) != nil { return "extension" }
        return root.get(["widget", w]) != nil || FeedSource.shared.feeds[w] != nil ? "script" : w
    }

    /// Every file that decides what the bar shows, besides the settings themselves.
    var files: [URL] {
        let used = Set(inUse.filter { type($0) == "extension" } + inControl.map(\.id)).sorted().map { dir.appendingPathComponent("extensions/\($0)") }
        return [Theme.file(self), lookFile] + used.flatMap { [$0.appendingPathComponent("extension.toml"), $0.appendingPathComponent("main.lua")] }
    }

    /// Each entry is a widget, the name of a [group.x], or a list of widgets in brackets (a group without a name).
    func groups(_ side: String) -> [(name: String?, widgets: [String])] {
        guard let guests, guests.bar == name else { return ownGroups(side) }
        // Beside the control center, where they come from. Never in its group, which may be folded.
        func hasControl(_ group: (name: String?, widgets: [String])) -> Bool { group.widgets.contains("control") }
        let place = ["left", "center", "right"].first { ownGroups($0).contains(where: hasControl) } ?? "right"
        var groups = ownGroups(side)
        if side == place {
            let new = guests.widgets.map { (name: String?.none, widgets: [$0]) }
            groups.insert(contentsOf: new, at: groups.firstIndex(where: hasControl).map { $0 + 1 } ?? groups.count)
        }
        return groups
    }
    /// The same settings, with these widgets in the bar for now: the first with a control center, or the first there is.
    func hosting(_ guests: [String]) -> Config {
        guard !guests.isEmpty, let bar = barsOn.first(where: { $0.widgets.contains("control") }) ?? barsOn.first else { return self }
        var new = self
        new.guests = (bar.name, guests)
        new.findGroups()
        return new
    }
    private func ownGroups(_ side: String) -> [(name: String?, widgets: [String])] {
        (root.get(["bar", side]) as? [Any] ?? []).map {
            if let l = $0 as? [Any] { return (nil, l.compactMap { $0 as? String }) }
            let n = $0 as? String ?? ""
            if let l = root.get(["group", n, "widgets"]) as? [Any] { return (n, l.compactMap { $0 as? String }) }
            return (nil, [n])
        }
    }
    /// The extensions with a button in the control center, in its order. A button of Kalon's own comes before an extension of the same name.
    var inControl: [Extension] { list("control", "shortcuts").filter { !SettingsList.buttons.contains($0) }.compactMap { Extension.installed($0, dir) } }

    /// Those of this bar.
    var widgets: [String] { ["left", "center", "right"].flatMap { groups($0).flatMap(\.widgets) } }
    private(set) var groupOf: [String: String] = [:]

    func font(_ w: String, scale: CGFloat = 1, state: String? = nil, prefix: String = "") -> NSFont {
        func pick(_ k: String) -> Any? { (prefix.isEmpty ? nil : style(w, prefix + k, state)) ?? style(w, k, state) }
        let size = CGFloat(pick("size") as? Double ?? 13) * scale
        let weights: [String: NSFont.Weight] = ["light": .light, "regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold]
        let weight = weights[pick("weight") as? String ?? ""] ?? .medium
        return Self.font(pick("font") as? String ?? "system", size, weight)
    }
    /// A font by the name of its family, or one of macOS's own: "system", "mono" or "rounded".
    static func font(_ family: String, _ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let usual = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        switch family {
        case "system": return usual
        case "mono": return .monospacedSystemFont(ofSize: size, weight: weight)
        case "rounded": return usual.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? usual
        default:
            let wish = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]])
            return NSFont(descriptor: wish, size: size) ?? usual
        }
    }

    static func seconds(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        guard let s = v as? String, let n = Double(s.dropLast()) else { return 0 }
        return n * (s.hasSuffix("h") ? 3600 : s.hasSuffix("m") ? 60 : 1)
    }
}
