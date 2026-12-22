import AppKit

func number(_ v: Any?) -> CGFloat? { (v as? Double).map { CGFloat($0) } }

/// Settings = built-in defaults, then the chosen look file, then the user's file on top.
struct Config {
    var root: Table
    let dir: URL

    /// What applies when the user's file says nothing: the look over the defaults.
    let base: Table, user: Table

    init(file: URL) throws {
        self.init(user: FileManager.default.fileExists(atPath: file.path) ? try Toml.parse(String(contentsOf: file, encoding: .utf8)) : Table(), dir: file.deletingLastPathComponent())
    }
    init(user: Table, dir: URL) {
        self.dir = dir; self.user = user
        base = Config.look(user.get(["bar", "look"]) as? String ?? "flat", dir).merged(over: SettingsList.defaults)
        root = user.merged(over: base)
        for side in ["left", "center", "right"] { for g in groups(side) { if g.name == nil, g.widgets.count == 1 { alone.insert(g.widgets[0]) }; if let n = g.name { for w in g.widgets { groupOf[w] = n } } } }
    }

    static func look(_ name: String, _ dir: URL) -> Table {
        (try? String(contentsOf: dir.appendingPathComponent("looks/\(name).toml"), encoding: .utf8)).flatMap { try? Toml.parse($0) } ?? Table()
    }
    func num(_ t: String, _ k: String) -> CGFloat { CGFloat(root.get([t, k]) as? Double ?? 0) }
    func str(_ t: String, _ k: String) -> String { root.get([t, k]) as? String ?? "" }
    func flag(_ t: String, _ k: String) -> Bool { root.get([t, k]) as? Bool ?? false }

    /// The most specific setting wins: a widget's state, the widget, its group, then the shared [style].
    /// Box settings (background, border, height...) of a group describe the group's own box, so they do not pass down.
    static let boxOnly: Set = ["background", "background_opacity", "corners", "enabled", "fold", "border", "border_width", "height", "padding", "padding_start", "padding_end", "margin", "margin_before", "margin_after", "gap", "separator", "radius", "opacity"]
    static let notShared: Set = ["background", "border"]
    /// Widgets that stand on their own. They draw their own box, so every box setting works on each one.
    private(set) var alone: Set<String> = []
    func style(_ w: String, _ k: String, _ state: String? = nil) -> Any? {
        if let s = state { if let v = root.get(["widget", w, s, k]) { return v }; if Self.notShared.contains(k) { return nil }; if k == "background_opacity" { return 1.0 } }
        if let v = root.get(["widget", w, k]), !(v is Table) { return v }
        if let g = groupOf[w], !Self.boxOnly.contains(k), let v = root.get(["group", g, k]) { return v }
        return Self.notShared.contains(k) && !alone.contains(w) ? nil : root.get(["style", k])
    }
    /// In a look without a bar background, the boxes are the bar, so the bar's opacity reaches them.
    var through: CGFloat { ["none", ""].contains(str("bar", "background")) ? num("bar", "background_opacity") : 1 }
    /// A group's own box. Groups without a name use [style].
    func box(_ g: String?, _ k: String) -> Any? { g.flatMap { root.get(["group", $0, k]) } ?? (Self.boxOnly.subtracting(["padding"]).contains(k) ? root.get(["style", k]) : nil) }
    /// One number, or a list with a number for each space. A short list repeats its last number.
    static func space(_ v: Any?, _ i: Int) -> CGFloat {
        if let d = v as? Double { return CGFloat(d) }
        guard let l = v as? [Any], !l.isEmpty else { return 0 }
        return CGFloat(l[min(i, l.count - 1)] as? Double ?? 0)
    }
    /// "margin" sets both sides; "margin_before" and "margin_after" set one.
    static func edge(_ get: (String) -> Any?, _ k: String, _ side: String) -> CGFloat { CGFloat(get("\(k)_\(side)") as? Double ?? get(k) as? Double ?? 0) }
    func own(_ w: String, _ k: String) -> Any? { root.get(["widget", w, k]) }
    func snum(_ w: String, _ k: String, _ s: String? = nil) -> CGFloat { CGFloat(style(w, k, s) as? Double ?? 0) }
    func sstr(_ w: String, _ k: String, _ s: String? = nil) -> String { style(w, k, s) as? String ?? "" }

    static let builtin: Set = ["workspaces", "music", "battery", "wifi", "bluetooth", "volume", "brightness", "app", "clock", "tray", "control", "privacy", "spacer", "text", "error"]
    /// A widget is built in, or custom if it has its own settings or something has been pushed to it.
    func type(_ w: String) -> String {
        if let t = own(w, "type") as? String { return t }
        if Self.builtin.contains(w) { return w }
        if Extension.installed(w, dir) != nil { return "extension" }
        return root.get(["widget", w]) != nil || Store.shared.scripts[w] != nil ? "script" : w
    }

    /// Each entry is a widget, the name of a [group.x], or a list of widgets in brackets (a group without a name).
    func groups(_ side: String) -> [(name: String?, widgets: [String])] {
        (root.get(["bar", side]) as? [Any] ?? []).map {
            if let l = $0 as? [Any] { return (nil, l.compactMap { $0 as? String }) }
            let n = $0 as? String ?? ""
            if let l = root.get(["group", n, "widgets"]) as? [Any] { return (n, l.compactMap { $0 as? String }) }
            return (nil, [n])
        }
    }
    var widgets: [String] { ["left", "center", "right"].flatMap { groups($0).flatMap(\.widgets) } }
    private(set) var groupOf: [String: String] = [:]

    func font(_ w: String, scale: CGFloat = 1, state: String? = nil, prefix: String = "") -> NSFont {
        func pick(_ k: String) -> Any? { (prefix.isEmpty ? nil : style(w, prefix + k, state)) ?? style(w, k, state) }
        let size = CGFloat(pick("size") as? Double ?? 13) * scale
        let weights: [String: NSFont.Weight] = ["light": .light, "regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold]
        let weight = weights[pick("weight") as? String ?? ""] ?? .medium
        let family = pick("font") as? String ?? "system"
        if family == "system" { return .monospacedDigitSystemFont(ofSize: size, weight: weight) }
        if family == "mono" { return .monospacedSystemFont(ofSize: size, weight: weight) }
        if family == "rounded", let d = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded) {
            return NSFont(descriptor: d, size: size)!
        }
        let d = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]])
        return NSFont(descriptor: d, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    static func seconds(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        guard let s = v as? String, let n = Double(s.dropLast()) else { return 0 }
        return n * (s.hasSuffix("h") ? 3600 : s.hasSuffix("m") ? 60 : 1)
    }
}

/// The settings and colours that everything on screen is drawn with, in the bar and in the settings app.
enum Skin { static var config: Config!, theme: Theme! }

/// Colours by role name ("primary"), role with opacity ("primary/0.2"), "#hex" or "none".
struct Theme {
    var roles: [String: NSColor] = [:]
    let dark: Bool

    init(config: Config, file: URL? = nil, data given: Data? = nil) {
        let mode = config.str("theme", "mode")
        dark = mode == "dark" || (mode != "light" && UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
        let fallback = dark
            ? ["surface": "#16161a", "surface_container": "#202026", "surface_container_high": "#2a2a31", "on_surface": "#ececf1", "on_surface_variant": "#a9a9b5", "outline_variant": "#34343c", "primary": "#b9c3ff", "on_primary": "#1c2350", "error": "#ffb4ab"]
            : ["surface": "#f7f6f3", "surface_container": "#eceae5", "surface_container_high": "#e2e0da", "on_surface": "#1b1b1f", "on_surface_variant": "#5c5c66", "outline_variant": "#d5d3cd", "primary": "#4a56a6", "on_primary": "#ffffff", "error": "#ba1a1a"]
        for (k, v) in fallback { roles[k] = Theme.hex(v) }
        guard let data = given ?? (try? Data(contentsOf: file ?? Theme.file(config))),
              let json = try? JSONSerialization.jsonObject(with: data) as? Table else { return }
        let key = dark ? "dark" : "light"
        if let flat = json[key] as? [String: Any] {                     // { "dark": { role: "#hex" } }
            for (k, v) in flat { if let h = v as? String, let c = Theme.hex(h) { roles[k] = c } }
        } else if let colors = json["colors"] as? [String: Any] {       // matugen's own --json output
            for (k, v) in colors {
                let m = (v as? Table)?[key]
                if let h = m as? String ?? (m as? Table)?["color"] as? String, let c = Theme.hex(h) { roles[k] = c }
            }
        }
    }
    /// The wallpaper's colour file, or a palette from the palettes folder.
    static func file(_ c: Config) -> URL {
        let s = c.str("theme", "source")
        return s == "wallpaper" || s.isEmpty ? URL(fileURLWithPath: (c.str("theme", "colors") as NSString).expandingTildeInPath) : c.dir.appendingPathComponent("palettes/\(s).json")
    }

    /// Which corners a "corners" setting rounds. y runs downwards in flipped views and upwards in others.
    static func corners(_ v: String, flipped: Bool) -> CACornerMask {
        let tl: CACornerMask = flipped ? .layerMinXMinYCorner : .layerMinXMaxYCorner, tr: CACornerMask = flipped ? .layerMaxXMinYCorner : .layerMaxXMaxYCorner
        let bl: CACornerMask = flipped ? .layerMinXMaxYCorner : .layerMinXMinYCorner, br: CACornerMask = flipped ? .layerMaxXMaxYCorner : .layerMaxXMinYCorner
        return ["top": [tl, tr], "bottom": [bl, br], "left": [tl, bl], "right": [tr, br]][v] ?? [tl, tr, bl, br]
    }
    func color(_ spec: String, _ opacity: CGFloat) -> NSColor { let c = color(spec); return c.withAlphaComponent(c.alphaComponent * opacity) }
    func color(_ spec: String) -> NSColor {
        if spec == "none" || spec.isEmpty { return .clear }
        let parts = spec.split(separator: "/")
        let base = roles[String(parts[0])] ?? Theme.hex(String(parts[0])) ?? .systemPink
        return parts.count > 1 ? base.withAlphaComponent(CGFloat(Double(parts[1]) ?? 1)) : base
    }
    static func hex(_ s: String) -> NSColor? {
        guard s.hasPrefix("#"), let v = UInt32(s.dropFirst().prefix(6), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
