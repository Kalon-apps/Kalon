import AppKit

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
