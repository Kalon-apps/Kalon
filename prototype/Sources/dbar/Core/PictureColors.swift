import AppKit

/// Finds the colours a picture is made of, the way Noctalia's "vibrant" does (MIT, see store/themes/NOCTALIA-LICENSE.txt).
///
/// All pixels are sorted into twenty groups of alike colours. The winner is the group that is strong in colour, neither nearly black nor nearly white, and large;
/// size counts for less than strength, so a green wood with a white sky gives green and not a pale gray.
struct PictureColors {
    var hue: Double, chroma: Double
    /// The hue of the strongest other colour, if one is clearly different.
    var second: Double?
    /// The colour that covers the most, as it is on average.
    var common: Lab?

    init(hue: Double, chroma: Double, second: Double? = nil, common: Lab? = nil) {
        (self.hue, self.chroma, self.second, self.common) = (hue, chroma, second, common)
    }

    init?(_ picture: URL) {
        guard let pixels = PictureColors.pixels(picture) else { return nil }
        self.init(pixels)
    }

    init(_ pixels: [Lab]) {
        let coloured = pixels.filter { $0.chroma > 0.015 }
        let groups = coloured.count * 100 < pixels.count ? [] : PictureColors.groups(coloured).sorted { $0.score > $1.score }
        guard let best = groups.first else {
            self.init(hue: 260, chroma: 0.005)
            return
        }
        func near(_ group: Group, _ hue: Double) -> Bool { abs((group.color.hue - hue + 540).truncatingRemainder(dividingBy: 360) - 180) < 60 }
        let other = groups.first { !near($0, best.color.hue) && $0.size * 100 >= pixels.count && $0.color.chroma > 0.03 }
        let families = groups.map { group in groups.filter { abs(($0.color.hue - group.color.hue + 540).truncatingRemainder(dividingBy: 360) - 180) < 25 } }
        let largest = families.max { $0.reduce(0) { $0 + $1.size } < $1.reduce(0) { $0 + $1.size } } ?? []
        self.init(hue: best.color.hue, chroma: best.color.chroma, second: other?.color.hue, common: PictureColors.average(largest))
    }

    // MARK: groups of alike colours
    private struct Group {
        var color: Lab
        var size: Int
        var score: Double {
            let tone = color.tone
            let pale = tone < 20 ? (20 - tone) * 2 : tone < 40 ? (40 - tone) * 0.5 : tone > 80 ? (tone - 80) * 1.5 : tone > 60 ? (tone - 60) * 0.3 : 0
            return (color.chroma * 370 - pale) * pow(Double(size), 0.3)  // 370 brings the strength to the scale the other numbers were made for
        }
    }
    private static func average(_ groups: [Group]) -> Lab? {
        let size = Double(groups.reduce(0) { $0 + $1.size })
        guard size > 0 else { return nil }
        func mean(_ part: (Lab) -> Double) -> Double { groups.reduce(0) { $0 + part($1.color) * Double($1.size) } / size }
        return Lab(light: mean(\.light), a: mean(\.a), b: mean(\.b))
    }
    /// The first groups are taken evenly from dark to light, so the same picture always gives the same colours.
    private static func groups(_ pixels: [Lab], _ wanted: Int = 20) -> [Group] {
        let sorted = pixels.sorted { $0.light < $1.light }
        let count = min(wanted, sorted.count)
        var groups = (0..<count).map { Group(color: sorted[$0 * sorted.count / count], size: 0) }
        for _ in 0..<10 {
            var sums = [(light: Double, a: Double, b: Double, size: Int)](repeating: (0, 0, 0, 0), count: count)
            for pixel in sorted {
                var nearest = 0
                var least = Double.infinity
                for (index, group) in groups.enumerated() {
                    let (l, a, b) = (pixel.light - group.color.light, pixel.a - group.color.a, pixel.b - group.color.b)
                    let distance = l * l + a * a + b * b
                    if distance < least { (nearest, least) = (index, distance) }
                }
                sums[nearest].light += pixel.light
                sums[nearest].a += pixel.a
                sums[nearest].b += pixel.b
                sums[nearest].size += 1
            }
            for (index, sum) in sums.enumerated() {
                groups[index].size = sum.size
                let size = Double(sum.size)
                if sum.size > 0 { groups[index].color = Lab(light: sum.light / size, a: sum.a / size, b: sum.b / size) }
            }
        }
        return groups.filter { $0.size > 0 }
    }

    // MARK: the picture
    private static func pixels(_ picture: URL) -> [Lab]? {
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary)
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
}
