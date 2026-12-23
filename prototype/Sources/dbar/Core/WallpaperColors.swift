import AppKit

/// Makes a whole palette, light and dark, out of a picture.
///
/// One strong colour is chosen from the picture, and the next one that is clearly different. Every role is then that colour at a fixed brightness, so text can always
/// be read on what is behind it, whatever the picture looks like.
enum WallpaperColors {
    /// The ways to mix colours out of what was found.
    enum Style: String, CaseIterable { case soft, muted, vivid, faithful, duet, playful, bold, rainbow, opposite, gray }
    /// What was found in a picture. `second` is the hue of its other strong colour, if there is one.
    struct Source { var hue: Double, chroma: Double, second: Double? }
    /// How far a role turns away from the picture's hue, and how colourful it is.
    private struct Mix {
        typealias Part = (turn: Double, chroma: Double)
        let primary: Part, secondary: Part, tertiary: Part, surfaces: Double
        init(_ source: Source, _ style: Style) {
            let own = source.chroma
            switch style {
            case .gray: self.init((0, 0), (0, 0), (0, 0), 0)
            case _ where own < 0.02: self.init((0, own), (0, own), (60, own), 0.003)  // a picture without colour stays without
            case .soft: self.init((0, 0.10), (0, 0.04), (60, 0.065), 0.009)
            case .muted: self.init((0, 0.045), (0, 0.025), (60, 0.03), 0.005)
            case .vivid: self.init((0, 0.21), (0, 0.08), (60, 0.13), 0.014)
            case .faithful: self.init((0, own), (0, own * 0.4), (60, own * 0.7), min(0.012, own * 0.1))
            case .duet: self.init((0, 0.12), (0, 0.05), ((source.second ?? source.hue + 60) - source.hue, 0.12), 0.009)
            case .playful: self.init((-50, 0.13), (-50, 0.06), (0, 0.10), 0.011)
            case .bold: self.init((240, 0.13), (15, 0.06), (45, 0.10), 0.012)
            case .rainbow: self.init((0, 0.15), (0, 0.05), (60, 0.09), 0)
            case .opposite: self.init((180, 0.12), (0, 0.06), (120, 0.09), 0.009)
            }
        }
        private init(_ primary: Part, _ secondary: Part, _ tertiary: Part, _ surfaces: Double) {
            (self.primary, self.secondary, self.tertiary, self.surfaces) = (primary, secondary, tertiary, surfaces)
        }
    }
    static var file: URL { HomeFolder.cache.appendingPathComponent("wallpaper-colors.json") }

    static func palette(of picture: URL, _ style: Style) -> Data? {
        source(of: picture).flatMap { palette($0, style) }
    }
    static func source(of picture: URL) -> Source? { pixels(picture).map(strongest) }
    static func palette(_ source: Source, _ style: Style) -> Data? {
        let all = ["dark": side(source, style, dark: true), "light": side(source, style, dark: false)]
        return JSON.data(all, [.prettyPrinted, .sortedKeys])
    }

    // MARK: the picture
    private static func pixels(_ picture: URL) -> [Lab]? {
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 112] as CFDictionary)
        else { return nil }
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 0, to: bytes.count, by: 4).filter { bytes[$0 + 3] > 200 }.map {
            Lab(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255)
        }
    }
    /// The colour that covers much of the picture and is colourful too. A picture without colour gives almost none.
    static func strongest(_ pixels: [Lab]) -> Source {
        var amount = [Double](repeating: 0, count: 36)
        var a = amount
        var b = amount
        for pixel in pixels where pixel.chroma > 0.02 && (0.15...0.97).contains(pixel.light) {
            let bin = Int(pixel.hue / 10) % 36
            amount[bin] += 1
            a[bin] += pixel.a
            b[bin] += pixel.b
        }
        func near(_ values: [Double], _ bin: Int) -> Double { values[(bin + 35) % 36] + values[bin] + values[(bin + 1) % 36] }
        let ranked = (0..<36).map { bin -> (bin: Int, score: Double, chroma: Double) in
            let count = near(amount, bin)
            guard count > 0 else { return (bin, 0, 0) }
            let chroma = hypot(near(a, bin), near(b, bin)) / count
            let share = count / Double(max(1, pixels.count))
            return (bin, share < 0.01 ? 0 : share * 0.7 + min(chroma, 0.16) * 2.4, chroma)
        }
        func hue(_ bin: Int) -> Double {
            let hue = atan2(near(b, bin), near(a, bin)) * 180 / .pi
            return hue < 0 ? hue + 360 : hue
        }
        guard let best = ranked.max(by: { $0.score < $1.score }), best.score > 0 else { return Source(hue: 260, chroma: 0.005, second: nil) }
        let others = ranked.filter { $0.score > 0 && (6...30).contains(abs($0.bin - best.bin)) }  // at least 60 degrees away, either way round
        return Source(hue: hue(best.bin), chroma: best.chroma, second: others.max { $0.score < $1.score }.map { hue($0.bin) })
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

    static func side(_ source: Source, _ style: Style, dark: Bool) -> [String: String] {
        let mix = Mix(source, style)
        var all: [String: String] = [:]
        let hue = source.hue
        func pick(_ tones: (String, Int, Int)) -> Double { Double(dark ? tones.1 : tones.2) }
        for (name, hue, chroma) in [
            ("primary", hue + mix.primary.turn, mix.primary.chroma), ("secondary", hue + mix.secondary.turn, mix.secondary.chroma),
            ("tertiary", hue + mix.tertiary.turn, mix.tertiary.chroma), ("error", 27, 0.19),
        ] {
            for tones in accents where name != "error" || !tones.0.contains("fixed") {
                all[tones.0.isEmpty ? name : tones.0.contains("*") ? tones.0.replacingOccurrences(of: "*", with: name) : tones.0 + name] = Lab.hex(
                    tone: pick(tones), chroma: chroma, hue: hue)
            }
        }
        for tones in surfaces { all[tones.0] = Lab.hex(tone: pick(tones), chroma: mix.surfaces, hue: hue) }
        for tones in lines { all[tones.0] = Lab.hex(tone: pick(tones), chroma: mix.surfaces * 1.8, hue: hue) }
        all["inverse_primary"] = Lab.hex(tone: dark ? 40 : 80, chroma: mix.primary.chroma, hue: hue + mix.primary.turn)
        for (name, own) in terminal {  // red stays red, but leans towards the picture
            let away = (hue - own + 540).truncatingRemainder(dividingBy: 360) - 180
            let turned = own + max(-12, min(12, away * 0.4))
            let chroma = style == .gray ? 0.05 : style == .vivid ? 0.16 : 0.115
            all["terminal_normal_" + name] = Lab.hex(tone: dark ? 74 : 42, chroma: chroma, hue: turned)
            all["terminal_bright_" + name] = Lab.hex(tone: dark ? 83 : 34, chroma: chroma, hue: turned)
        }
        // The same ones for code and changes. The last four stay as they are, so that they can always be told apart.
        for (name, hue) in [("orange", 55.0), ("pink", 0), ("purple", 295), ("teal", 180)] {
            all[name] = Lab.hex(tone: dark ? 74 : 42, chroma: style == .gray ? 0.05 : 0.13, hue: hue)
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
