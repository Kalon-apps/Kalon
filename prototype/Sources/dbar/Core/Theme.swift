import AppKit

/// The settings and colours that panels and the settings app are drawn with.
enum Skin {
    private(set) static var config: Config!, theme: Theme!
    static func use(_ new: Config) { config = new; theme = Theme(config: new) }
}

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
        return s == "wallpaper" || s.isEmpty ? URL(fileURLWithPath: (c.str("theme", "colors") as NSString).expandingTildeInPath) : c.dir.appendingPathComponent("palettes/\(Shelf.safe(s) ?? "none").json")
    }

    /// Which corners a "corners" setting rounds. y runs downwards in flipped views and upwards in others.
    static func corners(_ v: String, flipped: Bool) -> CACornerMask {
        let tl: CACornerMask = flipped ? .layerMinXMinYCorner : .layerMinXMaxYCorner, tr: CACornerMask = flipped ? .layerMaxXMinYCorner : .layerMaxXMaxYCorner
        let bl: CACornerMask = flipped ? .layerMinXMaxYCorner : .layerMinXMinYCorner, br: CACornerMask = flipped ? .layerMaxXMaxYCorner : .layerMaxXMinYCorner
        return ["top": [tl, tr], "bottom": [bl, br], "left": [tl, bl], "right": [tr, br]][v] ?? [tl, tr, bl, br]
    }
    func color(_ spec: String, _ opacity: CGFloat) -> NSColor { let c = color(spec); return c.withAlphaComponent(c.alphaComponent * opacity) }
    /// An unknown colour is pink, so a mistake is seen.
    func color(_ spec: String) -> NSColor {
        let parts = spec.split(separator: "/", omittingEmptySubsequences: false).map(String.init), name = parts[0]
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
