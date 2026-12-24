import Foundation

/// Any colours as a printed page: ink on paper, or paper on ink on the dark side. Where a colour carries a meaning, such as
/// a line that was removed, it becomes one of a few quiet printing inks, because grey alone would hide the difference.
enum EInk {
    private static let inks = [
        "red": ("#8c2f28", "#e09a8c"), "green": ("#3b5e25", "#a9c48a"), "yellow": ("#74500f", "#dcc080"), "blue": ("#2c4c78", "#9db6d8"),
        "magenta": ("#6a3c68", "#cfa6cc"), "cyan": ("#255a5c", "#93c2c0"),
    ]
    private static let nearest = ["orange": "yellow", "pink": "magenta", "purple": "magenta", "teal": "cyan", "error": "red"]

    static func side(_ roles: [String: String], dark: Bool) -> [String: String] {
        var page = roles.mapValues(ink)
        let surface = page["surface"] ?? (dark ? "#1a1a1f" : "#f0ebdb")
        let text = page["on_surface"] ?? (dark ? "#f0ebdb" : "#1a1a1f")
        func put(_ role: String, _ hex: String) { if page[role] != nil { page[role] = hex } }
        for name in Palette.named + ["error"] {
            guard let pair = inks[nearest[name] ?? name] else { continue }
            let own = dark ? pair.1 : pair.0
            for role in [name, "terminal_normal_" + name, "terminal_bright_" + name] { put(role, own) }
            put("on_" + name, surface)
            put(name + "_container", Palette.mix(surface, own, 0.22))
            put("on_\(name)_container", text)
        }
        put("terminal_bright_black", dark ? "#b3afa4" : "#4d4b47")
        return page
    }
    /// How bright the eye finds a colour, on a curve like that of an e-ink screen, between charcoal and cream.
    static func ink(_ hex: String) -> String {
        guard let c = Theme.hex(hex) else { return hex }
        let page = ink(bright: 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent)
        return "#" + page.map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }
    /// Red, green and blue, each from 0 to 1.
    static func ink(bright: Double) -> [Double] {
        let curved = smooth(0.08, 0.92, pow(bright, 1.2))
        let lifted = min(1, curved + smooth(0.3, 0.5, curved) * (1 - smooth(0.5, 0.7, curved)) * 0.1)
        return zip([0.10, 0.10, 0.12], [0.94, 0.92, 0.86]).map { $0 + ($1 - $0) * lifted }
    }
    private static func smooth(_ from: Double, _ to: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
}
