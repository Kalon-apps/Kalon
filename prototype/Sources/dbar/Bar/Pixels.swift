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
    /// How bright this pixel is, from 0 to 1, whatever its opacity.
    private func light(_ at: Int) -> Double {
        let alpha = Double(data[at + 3])
        guard alpha > 0 else { return 0 }
        return (Double(data[at]) * 0.21 + Double(data[at + 1]) * 0.72 + Double(data[at + 2]) * 0.07) / alpha
    }

    /// Everything in one colour. When the solid parts have two clearly different brightnesses, the rarer one becomes a hole.
    func shape() -> CGImage? {
        let solid = stride(from: 0, to: width * height * 4, by: 4).filter { data[$0 + 3] > 160 }.map(light)
        let sorted = solid.sorted()
        let low = sorted.isEmpty ? 0 : sorted[sorted.count / 50]
        let high = sorted.isEmpty ? 0 : sorted[sorted.count - 1 - sorted.count / 50]
        let spread = high - low
        let body = solid.reduce(0, +) / Double(max(1, solid.count)) > (low + high) / 2 ? high : low
        for at in stride(from: 0, to: width * height * 4, by: 4) {
            let own = Double(data[at + 3])
            let kept = spread > 0.3 ? own * max(0, min(1, 1.15 - abs(light(at) - body) / spread * 1.3)) : own
            data[at] = 0
            data[at + 1] = 0
            data[at + 2] = 0
            data[at + 3] = UInt8(kept)
        }
        return context.makeImage()
    }
    /// Black, white or grey: such an icon takes the colour of the bar it is in.
    var isColourless: Bool {
        for at in stride(from: 0, to: width * height * 4, by: 4) where data[at + 3] > 60 {
            let parts = [data[at], data[at + 1], data[at + 2]]
            if Int(parts.max()!) - Int(parts.min()!) > 28 { return false }
        }
        return true
    }
}
