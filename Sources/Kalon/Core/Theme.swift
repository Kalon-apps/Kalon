import AppKit

/// The settings and colours that panels and the settings app are drawn with.
enum Skin {
    private(set) static var config: Config!, theme: Theme!
    /// Goes up when a colour is another one, for whatever draws itself again only when it must.
    private(set) static var version = 0
    static func use(_ new: Config) {
        config = new
        let last = theme
        theme = Theme(config: new)
        if last?.roles != theme.roles || last?.dark != theme.dark { version += 1 }
    }
    /// Other colours for a moment, until the settings are read again.
    static func wear(_ other: Theme) {
        theme = other
        version += 1
    }
}

/// Colours by role name ("primary"), role with opacity ("primary/0.2"), "#hex" or "none".
struct Theme {
    var roles: [String: NSColor] = [:]
    let dark: Bool

    /// `worn`: the given colours are for the bar itself, and not only to be looked at.
    init(config: Config, file: URL? = nil, data given: Data? = nil, dark side: Bool? = nil, worn: Bool = false) {
        dark = side ?? Theme.isDark(config)
        let fallback =
            dark
            ? [
                "surface": "#16161a", "surface_container": "#202026", "surface_container_high": "#2a2a31", "on_surface": "#ececf1",
                "on_surface_variant": "#a9a9b5", "outline_variant": "#34343c", "primary": "#b9c3ff", "on_primary": "#1c2350", "error": "#ffb4ab",
            ]
            : [
                "surface": "#f7f6f3", "surface_container": "#eceae5", "surface_container_high": "#e2e0da", "on_surface": "#1b1b1f",
                "on_surface_variant": "#5c5c66", "outline_variant": "#d5d3cd", "primary": "#4a56a6", "on_primary": "#ffffff", "error": "#ba1a1a",
            ]
        var all = Palette.complete(fallback, dark: dark)
        if let data = given ?? (try? Data(contentsOf: file ?? Theme.file(config))),
            let side = Palette.read(data)?[dark ? "dark" : "light"] as? [String: String]
        {
            all.merge(side) { $1 }
        }
        // Colours that are only looked at are shown the way they are.
        if worn || (given == nil && file == nil), config.flag("theme", "eink") { all = EInk.side(all, dark: dark) }
        roles = all.compactMapValues(Theme.hex)
    }
    /// False with a side of its own, which macOS does not change.
    static func followsMac(_ config: Config) -> Bool { !["light", "dark"].contains(config.str("theme", "mode")) }
    static func isDark(_ config: Config) -> Bool {
        let mode = config.str("theme", "mode")
        return mode == "dark" || (mode != "light" && UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
    }
    /// The colours of the wallpaper, or a palette from the palettes folder.
    static func file(_ c: Config) -> URL {
        let s = c.str("theme", "source")
        if s == "wallpaper" || s.isEmpty { return wallpaperFile(c) }
        return c.dir.appendingPathComponent("palettes/\(Shelf.safe(s) ?? "none").json")
    }

    /// Written by Kalon, unless something else writes one.
    static func wallpaperFile(_ c: Config) -> URL {
        let given = c.str("theme", "colors")
        return given.isEmpty ? WallpaperColors.file : HomeFolder.full(given)
    }

    /// Which corners a "corners" setting rounds. y runs downwards in flipped views and upwards in others.
    static func corners(_ v: String, flipped: Bool) -> CACornerMask {
        let tl: CACornerMask = flipped ? .layerMinXMinYCorner : .layerMinXMaxYCorner
        let tr: CACornerMask = flipped ? .layerMaxXMinYCorner : .layerMaxXMaxYCorner
        let bl: CACornerMask = flipped ? .layerMinXMaxYCorner : .layerMinXMinYCorner
        let br: CACornerMask = flipped ? .layerMaxXMaxYCorner : .layerMaxXMinYCorner
        return ["top": [tl, tr], "bottom": [bl, br], "left": [tl, bl], "right": [tr, br]][v] ?? [tl, tr, bl, br]
    }
    /// Whether the bar or a panel gets the shadow the person asked for. macOS draws it behind the whole window,
    /// so under a surface that is hardly there it would show as grey dirt with a hard rim.
    func shadow(_ place: String, _ config: Config) -> Bool {
        let filled = color(config.str(place, "background"), config.num(place, "background_opacity")).alphaComponent
        return config.flag(place, "shadow") && (filled == 0 || filled >= 0.5 || config.flag(place, "blur"))
    }
    func color(_ spec: String, _ opacity: CGFloat) -> NSColor {
        let c = color(spec)
        return c.withAlphaComponent(c.alphaComponent * opacity)
    }
    /// An unknown colour is pink, so a mistake is seen.
    func color(_ spec: String) -> NSColor {
        let parts = spec.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let name = parts[0]
        if name == "none" || spec.isEmpty { return .clear }
        let base = roles[name] ?? Theme.hex(name) ?? .systemPink
        guard parts.count > 1, let opacity = Double(parts[1]), opacity.isFinite else { return base }
        return base.withAlphaComponent(base.alphaComponent * min(1, max(0, opacity)))
    }
    /// #rgb, #rrggbb or #rrggbbaa.
    static func hex(_ text: String) -> NSColor? {
        guard text.hasPrefix("#") else { return nil }
        var digits = String(text.dropFirst())
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        if digits.count == 6 { digits += "ff" }
        guard digits.count == 8, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
        func part(_ shift: UInt32) -> CGFloat { CGFloat(value >> shift & 255) / 255 }
        return NSColor(srgbRed: part(24), green: part(16), blue: part(8), alpha: part(0))
    }
    /// A role name, a hex colour or "none", with or without an opacity behind a slash.
    static func isColor(_ text: String) -> Bool {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2, parts.count == 1 || Double(parts[1]).map({ (0...1).contains($0) }) == true else { return false }
        return text.isEmpty || hex(parts[0]) != nil || parts[0].range(of: "^[a-z][a-z0-9_]*$", options: .regularExpression) != nil
    }
}
