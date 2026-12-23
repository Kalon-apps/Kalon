import AppKit

/// Makes a whole palette, light and dark, out of a picture.
///
/// One strong colour is chosen from the picture, and the next one that is clearly different. Every role is then that colour at a fixed brightness, so text can always
/// be read on what is behind it, whatever the picture looks like.
enum WallpaperColors {
    /// The ways to mix colours out of what was found.
    enum Style: String, CaseIterable { case vivid, soft, muted, faithful, duet, playful, bold, opposite, material, rainbow, gray }
    /// How far a role turns away from the picture's hue, and how colourful it is.
    private struct Mix {
        typealias Part = (turn: Double, chroma: Double)
        let primary: Part, secondary: Part, tertiary: Part
        /// How colourful the backgrounds are, and how far they move away from white or black for it, which hold no colour.
        let surfaces: Double, depth: Double
        init(_ source: PictureColors, _ style: Style) {
            let own = source.chroma
            switch style {
            case .gray: self.init((0, 0), (0, 0), (0, 0), 0, 0)
            case _ where own < 0.02: self.init((0, own), (0, own), (60, own), 0.003, 0)  // a picture without colour stays without
            case .vivid: self.init((0, 0.24), (0, 0.12), (60, 0.17), min(0.10, own * 0.7), 9)
            case .soft: self.init((0, 0.12), (0, 0.06), (60, 0.08), min(0.045, own * 0.4), 5)
            case .muted: self.init((0, 0.06), (0, 0.035), (60, 0.045), min(0.022, own * 0.2), 3)
            case .faithful: self.init((0, own), (0, own * 0.5), (60, own * 0.7), min(0.065, own * 0.5), 6)
            case .duet: self.init((0, 0.15), (0, 0.06), ((source.second ?? source.hue + 60) - source.hue, 0.15), min(0.050, own * 0.4), 5)
            case .playful: self.init((-50, 0.16), (-50, 0.08), (0, 0.13), min(0.060, own * 0.5), 6)
            case .bold: self.init((240, 0.16), (15, 0.09), (45, 0.13), min(0.075, own * 0.6), 7)
            case .opposite: self.init((180, 0.15), (0, 0.08), (120, 0.12), min(0.050, own * 0.4), 5)
            case .material: self.init((0, 0.10), (0, 0.04), (60, 0.065), 0.009, 0)  // what matugen makes of a picture
            case .rainbow: self.init((0, 0.17), (0, 0.06), (60, 0.11), 0, 0)
            }
        }
        private init(_ primary: Part, _ secondary: Part, _ tertiary: Part, _ surfaces: Double, _ depth: Double) {
            (self.primary, self.secondary, self.tertiary, self.surfaces, self.depth) = (primary, secondary, tertiary, surfaces, depth)
        }
    }
    static var file: URL { HomeFolder.cache.appendingPathComponent("wallpaper-colors.json") }

    static func palette(of picture: URL, _ style: Style) -> Data? {
        PictureColors(picture).flatMap { palette($0, style) }
    }
    static func palette(_ source: PictureColors, _ style: Style) -> Data? {
        let all = ["dark": side(source, style, dark: true), "light": side(source, style, dark: false)]
        return JSON.data(all, [.prettyPrinted, .sortedKeys])
    }

    // MARK: the roles
    /// Brightness of each role from 0 (black) to 100 (white): dark side, light side.
    private static let accents = [
        ("", 80, 40), ("on_", 20, 100), ("*_container", 30, 90), ("on_*_container", 90, 10), ("*_fixed", 90, 90), ("*_fixed_dim", 80, 80),
        ("on_*_fixed", 10, 10), ("on_*_fixed_variant", 30, 30),
    ]
    private static let surfaces = [
        ("surface", 6, 98), ("background", 6, 98), ("surface_dim", 6, 87), ("surface_bright", 24, 98), ("surface_container_lowest", 4, 100),
        ("surface_container_low", 10, 96), ("surface_container", 12, 94), ("surface_container_high", 17, 92), ("surface_container_highest", 22, 90),
        ("on_surface", 90, 10), ("on_background", 90, 10), ("inverse_surface", 90, 20), ("inverse_on_surface", 20, 95),
    ]
    private static let lines = [("surface_variant", 30, 90), ("on_surface_variant", 80, 30), ("outline", 60, 50), ("outline_variant", 30, 80)]
    private static let terminal = [("red", 25.0), ("green", 145), ("yellow", 90), ("blue", 255), ("magenta", 330), ("cyan", 200)]

    static func side(_ source: PictureColors, _ style: Style, dark: Bool) -> [String: String] {
        var source = source
        if style == .faithful, let common = source.common { (source.hue, source.chroma) = (common.hue, common.chroma) }
        let mix = Mix(source, style)
        var all: [String: String] = [:]
        let hue = source.hue
        func pick(_ tones: (String, Int, Int)) -> Double { Double(dark ? tones.1 : tones.2) }
        // On a deeper background everything that is read moves away from it as well.
        let ink = dark ? 74 + mix.depth * 0.4 : 42 - mix.depth * 0.5
        for (name, hue, chroma) in [
            ("primary", hue + mix.primary.turn, mix.primary.chroma), ("secondary", hue + mix.secondary.turn, mix.secondary.chroma),
            ("tertiary", hue + mix.tertiary.turn, mix.tertiary.chroma), ("error", 27, 0.19),
        ] {
            for tones in accents where name != "error" || !tones.0.contains("fixed") {
                all[tones.0.isEmpty ? name : tones.0.contains("*") ? tones.0.replacingOccurrences(of: "*", with: name) : tones.0 + name] = Lab.hex(
                    tone: pick(tones) - (tones.0.isEmpty && !dark ? mix.depth * 0.5 : 0), chroma: chroma, hue: hue)
            }
        }
        for tones in surfaces {
            let read = tones.0.contains("on_") || tones.0.hasPrefix("inverse")
            all[tones.0] = Lab.hex(
                tone: read ? min(95, pick(tones) + (dark && tones.0.hasPrefix("on_") ? mix.depth * 0.4 : 0)) : pick(tones) + (dark ? mix.depth : -mix.depth),
                chroma: read ? min(mix.surfaces, 0.03) : mix.surfaces, hue: hue)
        }
        for tones in lines {
            let read = tones.0.hasPrefix("on_")
            all[tones.0] = Lab.hex(
                tone: read || dark ? pick(tones) : pick(tones) - mix.depth, chroma: read ? min(mix.surfaces * 1.8, 0.06) : mix.surfaces * 1.6, hue: hue)
        }
        all["inverse_primary"] = Lab.hex(tone: dark ? 40 : 80, chroma: mix.primary.chroma, hue: hue + mix.primary.turn)
        for (name, own) in terminal {  // red stays red, but leans towards the picture
            let away = (hue - own + 540).truncatingRemainder(dividingBy: 360) - 180
            let turned = own + max(-12, min(12, away * 0.4))
            let chroma = style == .gray ? 0.05 : style == .vivid ? 0.16 : 0.115
            all["terminal_normal_" + name] = Lab.hex(tone: ink, chroma: chroma, hue: turned)
            all["terminal_bright_" + name] = Lab.hex(tone: ink + (dark ? 9 : -8), chroma: chroma, hue: turned)
        }
        // The same ones for code and changes. The last four stay as they are, so that they can always be told apart.
        for (name, hue) in [("orange", 55.0), ("pink", 0), ("purple", 295), ("teal", 180)] {
            all[name] = Lab.hex(tone: ink, chroma: style == .gray ? 0.05 : 0.13, hue: hue)
        }
        for name in Palette.named {
            let color = all[name] ?? all["terminal_normal_" + name]!
            all[name] = color
            all["on_" + name] = dark ? Lab.hex(tone: 12, chroma: 0.02, hue: hue) : "#ffffff"
            all[name + "_container"] = Palette.mix(all["surface"]!, color, dark ? 0.32 : 0.22)
            all["on_\(name)_container"] = Palette.mix(all["on_surface"]!, color, 0.15)
        }
        return Palette.complete(all, dark: dark)
    }
}

/// A colour as the eye sees it: how light, how colourful and which hue (Björn Ottosson's OKLab).
struct Lab {
    var light: Double, a: Double, b: Double
    var chroma: Double { hypot(a, b) }
    var hue: Double {
        let angle = atan2(b, a) * 180 / .pi
        return angle < 0 ? angle + 360 : angle
    }

    init(light: Double, a: Double, b: Double) { (self.light, self.a, self.b) = (light, a, b) }
    init(light: Double, chroma: Double, hue: Double) {
        self.light = light
        a = chroma * cos(hue * .pi / 180)
        b = chroma * sin(hue * .pi / 180)
    }
    init(red: Double, green: Double, blue: Double) {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(red)
        let g = linear(green)
        let u = linear(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * u)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * u)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * u)
        light = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    }
    /// Red, green and blue as amounts of light. Outside 0 to 1 means no screen can show it.
    var linear: [Double] {
        let l = pow(light + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(light - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(light - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
        ]
    }
    /// Brightness from 0 (black) to 100 (white), as text on it would feel it.
    var tone: Double {
        let rgb = linear
        let light = max(0, 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2])
        return light > 0.008856 ? 116 * cbrt(light) - 16 : 903.3 * light
    }
    private var shows: Bool { linear.allSatisfy { (-0.0005...1.0005).contains($0) } }
    /// The most colourful version of this hue, up to `chroma`, that has exactly this brightness.
    static func hex(tone: Double, chroma: Double, hue: Double) -> String {
        let wanted = tone > 8 ? pow((tone + 16) / 116, 3) : tone / 903.3
        func at(_ chroma: Double) -> Lab {
            var low = 0.0
            var high = 1.0
            for _ in 0..<22 {
                let half = (low + high) / 2
                let rgb = Lab(light: half, chroma: chroma, hue: hue).linear
                if 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2] < wanted { low = half } else { high = half }
            }
            return Lab(light: (low + high) / 2, chroma: chroma, hue: hue)
        }
        var best = at(chroma)
        if !best.shows {
            var low = 0.0
            var high = chroma
            for _ in 0..<14 {
                let half = (low + high) / 2
                if at(half).shows { low = half } else { high = half }
            }
            best = at(low)
        }
        return "#"
            + best.linear.map {
                let v = min(1, max(0, $0))
                let c = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
                return String(format: "%02x", Int((c * 255).rounded()))
            }.joined()
    }
}
