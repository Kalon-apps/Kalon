import CoreGraphics

/// A small picture's pixels, to look at and change.
final class Pixels {
    let width: Int, height: Int
    private let context: CGContext, data: UnsafeMutablePointer<UInt8>

    init?(_ picture: CGImage) {
        width = picture.width
        height = picture.height
        guard width > 0, height > 0, width * height < 4_000_000,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data
        else { return nil }
        self.context = context
        self.data = data.assumingMemoryBound(to: UInt8.self)
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    func alpha(_ x: Int, _ y: Int) -> UInt8 { data[(y * width + x) * 4 + 3] }
    func alpha(_ at: Int) -> UInt8 { data[at * 4 + 3] }
    var image: CGImage? { context.makeImage() }
    /// Whether it is more than black, white or grey. What is almost see-through is too weak to tell.
    func isColored(_ at: Int) -> Bool {
        let alpha = Int(data[at * 4 + 3])
        guard alpha > 60 else { return false }
        let parts = [data[at * 4], data[at * 4 + 1], data[at * 4 + 2]].map(Int.init)
        return (parts.max()! - parts.min()!) * 255 / alpha > 44
    }
    /// Takes these away, and the soft edge around them as well.
    func clear(_ pixels: [Int], andFaintBeside: Bool) {
        func empty(_ at: Int) { for part in 0..<4 { data[at * 4 + part] = 0 } }
        for at in pixels {
            empty(at)
            for beside in [at - 1, at + 1, at - width, at + width] where andFaintBeside && beside >= 0 && beside < width * height && alpha(beside) < 160 { empty(beside) }
        }
    }
    /// Everything in one colour, as strong as it was.
    func tint(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        for at in stride(from: 0, to: width * height * 4, by: 4) {
            let strength = CGFloat(data[at + 3]) * alpha
            (data[at], data[at + 1], data[at + 2], data[at + 3]) = (UInt8(red * strength), UInt8(green * strength), UInt8(blue * strength), UInt8(strength))
        }
    }
    func put(_ pixels: [Int], from other: Pixels) { for at in pixels { for part in 0..<4 { data[at * 4 + part] = other.data[at * 4 + part] } } }

    /// How bright this pixel is, from 0 to 1, whatever its opacity.
    private func light(_ at: Int) -> Double {
        let alpha = Double(data[at + 3])
        guard alpha > 0 else { return 0 }
        return (Double(data[at]) * 0.21 + Double(data[at + 1]) * 0.72 + Double(data[at + 2]) * 0.07) / alpha
    }

    /// Gives a picture that was copied from something almost transparent its full strength back. One weaker than `least` stays as it is.
    func strengthened(from least: Int = 8) -> CGImage? {
        let top = Int(stride(from: 3, to: width * height * 4, by: 4).map { data[$0] }.max() ?? 0)
        guard top > least, top < 250 else { return context.makeImage() }
        for at in 0..<width * height * 4 { data[at] = UInt8(min(255, Int(data[at]) * 255 / top)) }
        return context.makeImage()
    }

    /// Everything in one colour. Where a solid part has two clearly different brightnesses, the rarer one becomes a hole.
    /// Each part counts by itself, so a dark mark beside a bright badge stays.
    func shape() -> CGImage? {
        for part in parts() {
            let solid = part.filter { data[$0 + 3] > 160 }.map(light)
            let sorted = solid.sorted()
            let low = sorted.isEmpty ? 0 : sorted[sorted.count / 50]
            let high = sorted.isEmpty ? 0 : sorted[sorted.count - 1 - sorted.count / 50]
            let spread = high - low
            // White on yellow differs little, but has nothing in between. A soft shadow has.
            let between = solid.count { $0 > low + spread * 0.3 && $0 < high - spread * 0.3 }
            guard spread > 0.3 || (spread > 0.12 && between * 6 < solid.count) else { continue }
            let body = solid.reduce(0, +) / Double(max(1, solid.count)) > (low + high) / 2 ? high : low
            for at in part { data[at + 3] = UInt8(Double(data[at + 3]) * max(0, min(1, 1.15 - abs(light(at) - body) / spread * 1.3))) }
        }
        for at in stride(from: 0, to: width * height * 4, by: 4) { (data[at], data[at + 1], data[at + 2]) = (0, 0, 0) }
        return context.makeImage()
    }
    /// The pixels of everything that hangs together.
    private func parts() -> [[Int]] {
        var seen = [Bool](repeating: false, count: width * height)
        var parts: [[Int]] = []
        for start in seen.indices where !seen[start] && data[start * 4 + 3] > 24 {
            var part = [start]
            var next = 0
            seen[start] = true
            while next < part.count {
                let (x, y) = (part[next] % width, part[next] / width)
                next += 1
                for (x, y) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where x >= 0 && y >= 0 && x < width && y < height {
                    let at = y * width + x
                    if !seen[at], data[at * 4 + 3] > 24 {
                        seen[at] = true
                        part.append(at)
                    }
                }
            }
            parts.append(part.map { $0 * 4 })
        }
        return parts
    }
    /// Black, white or grey, all of it.
    var isColourless: Bool { !(0..<width * height).contains(where: isColored) }
}
