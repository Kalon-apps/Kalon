import Foundation

/// Puts colours into a text such as `background = {{ colors.surface.default.hex }}`. The words are the ones Noctalia uses,
/// so its templates work here: a role, then dark, light or default (the one in use), then how the colour is written.
struct Template {
    let dark: [String: String], light: [String: String], isDark: Bool
    struct Problem: LocalizedError {
        let what: String
        var errorDescription: String? { what }
    }

    init(dark: [String: String], light: [String: String], isDark: Bool) { (self.dark, self.light, self.isDark) = (dark, light, isDark) }
    /// nil when it is not a palette.
    init?(_ palette: Data, isDark: Bool) {
        guard let sides = Palette.read(palette), let dark = sides["dark"] as? [String: String], let light = sides["light"] as? [String: String] else {
            return nil
        }
        self.init(dark: dark, light: light, isDark: isDark)
    }
    /// The colours that are in use now.
    init?(_ config: Config) {
        guard let data = try? Data(contentsOf: Theme.file(config)), let plain = Template(data, isDark: Theme.isDark(config)) else { return nil }
        let eink = config.flag("theme", "eink")
        self.init(
            dark: eink ? EInk.side(plain.dark, dark: true) : plain.dark, light: eink ? EInk.side(plain.light, dark: false) : plain.light, isDark: plain.isDark)
    }

    /// The same colours, with this side as the one in use.
    func side(_ name: String) -> Template { Template(dark: dark, light: light, isDark: name == "dark") }

    func fill(_ text: String) throws -> String {
        if text.contains("<*") { throw Problem(what: "This template uses blocks (<* … *>), which Kalon does not know.") }
        return try text.replacing(#/\{\{\s*([^{}\n]+?)\s*\}\}/#) { try value(String($0.1)) }
    }
    private func value(_ expression: String) throws -> String {
        let steps = expression.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let path = steps[0].components(separatedBy: ".")
        if path == ["mode"] { return isDark ? "dark" : "light" }
        if path == ["Mode"] { return isDark ? "Dark" : "Light" }
        if path == ["name"] { return ThemeName.title }
        if path == ["name_file"] { return ThemeName.file }
        guard path.count == 4, path[0] == "colors", let side = ["dark": dark, "light": light, "default": isDark ? dark : light][path[2]],
            let hex = side[path[1]] ?? side["terminal_normal_" + path[1]], var color = Ink(hex)
        else { throw Problem(what: "“\(expression)” is not a colour.") }
        for step in steps.dropFirst() {
            let words = step.replacingOccurrences(of: ", \"hsl\"", with: "").replacingOccurrences(of: ":", with: " ").split(separator: " ")
            guard words.count == 2, let amount = Double(words[1]), color.change(String(words[0]), amount) else {
                throw Problem(what: "Kalon does not know “\(step)”.")
            }
        }
        guard let written = color.written(path[3]) else { throw Problem(what: "Kalon does not know the format “\(path[3])”.") }
        return written
    }

    private struct Ink {
        var red: Double, green: Double, blue: Double, alpha = 1.0
        init?(_ hex: String) {
            guard let c = Theme.hex(hex) else { return nil }
            red = c.redComponent
            green = c.greenComponent
            blue = c.blueComponent
        }

        /// Hue in degrees, the others from 0 to 1.
        private var hsl: (hue: Double, saturation: Double, lightness: Double) {
            let high = max(red, green, blue)
            let low = min(red, green, blue)
            let light = (high + low) / 2
            let span = high - low
            guard span > 0 else { return (0, 0, light) }
            let hue = high == red ? (green - blue) / span + (green < blue ? 6 : 0) : high == green ? (blue - red) / span + 2 : (red - green) / span + 4
            return (hue * 60, span / (1 - abs(2 * light - 1)), light)
        }
        private mutating func set(_ hue: Double, _ saturation: Double, _ lightness: Double) {
            let s = min(1, max(0, saturation))
            let l = min(1, max(0, lightness))
            let a = s * min(l, 1 - l)
            func part(_ n: Double) -> Double {
                let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
                return l - a * max(-1, min(k - 3, 9 - k, 1))
            }
            red = part(0)
            green = part(8)
            blue = part(4)
        }
        mutating func change(_ name: String, _ amount: Double) -> Bool {
            let (h, s, l) = hsl
            let share = amount / 100
            switch name {
            case "set_alpha": alpha = min(1, max(0, amount))
            case "lighten": set(h, s, l + share)
            case "darken": set(h, s, l - share)
            case "set_lightness": set(h, s, share)
            case "saturate": set(h, s + share, l)
            case "desaturate": set(h, s - share, l)
            case "set_saturation": set(h, share, l)
            case "rotate_hue": set((h + amount).truncatingRemainder(dividingBy: 360) + (h + amount < 0 ? 360 : 0), s, l)
            case "auto_lightness": set(h, s, l < 0.5 ? l + share : l - share)
            default: return false
            }
            return true
        }
        func written(_ format: String) -> String? {
            let (r, g, b) = (Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
            let (h, s, l) = hsl
            let hue = Int(h.rounded())
            let saturation = Int((s * 100).rounded())
            let lightness = Int((l * 100).rounded())
            let see = String(format: "%g", alpha)
            switch format {
            case "hex": return "#" + String(format: "%02x%02x%02x", r, g, b)
            case "hex_stripped": return String(format: "%02x%02x%02x", r, g, b)
            case "floats": return [red, green, blue].map { String(format: "%.3f", $0) }.joined(separator: " ")
            case "rgb": return "rgb(\(r), \(g), \(b))"
            case "rgb_csv": return "\(r),\(g),\(b)"
            case "rgba": return "rgba(\(r), \(g), \(b), \(see))"
            case "hsl": return "hsl(\(hue), \(saturation)%, \(lightness)%)"
            case "hsla": return "hsla(\(hue), \(saturation)%, \(lightness)%, \(see))"
            case "red": return "\(r)"
            case "green": return "\(g)"
            case "blue": return "\(b)"
            case "alpha": return see
            case "hue": return "\(hue)"
            case "saturation": return "\(saturation)"
            case "lightness": return "\(lightness)"
            default: return nil
            }
        }
    }
}
