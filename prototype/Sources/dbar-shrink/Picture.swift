import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture becomes a JPEG, or stays a PNG when parts of it are see-through. Where it was taken and other notes inside are left out.
struct Picture {
    private let source: CGImageSource, file: URL

    /// nil when it is not a picture.
    init?(_ file: URL) {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        (self.source, self.file) = (source, file)
    }

    func shrink(to limit: Int) throws -> URL {
        guard CGImageSourceGetCount(source) == 1 || CGImageSourceGetType(source) as String? != UTType.gif.identifier else {
            throw Problem("Moving pictures cannot be made smaller yet.")
        }
        guard let whole = image(nil) else { throw Problem("It could not be read.") }
        let clear = isClear(whole)
        let new = try newFile(for: file, clear ? "png" : "jpg")
        // Fewer details first, fewer dots only when that is not enough.
        for share in [1, 0.75, 0.5, 0.35, 0.25, 0.15, 0.1] {
            guard let picture = share == 1 ? whole : image(Int(Double(max(whole.width, whole.height)) * share)) else { continue }
            for quality in clear ? [1] : [0.85, 0.7, 0.5] {
                if let data = data(picture, clear ? .png : .jpeg, quality), data.count <= limit {
                    try data.write(to: new, options: .withoutOverwriting)
                    return new
                }
            }
        }
        throw Problem("It cannot be made that small.")
    }

    /// The right way up, at most this many dots long.
    private func image(_ most: Int?) -> CGImage? {
        var options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true]
        if let most { options[kCGImageSourceThumbnailMaxPixelSize] = most }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
    /// Many pictures could have clear parts and have none, such as every screenshot. A small copy is enough to see it.
    private func isClear(_ picture: CGImage) -> Bool {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo) else { return false }
        let side = 64
        var dots = [UInt8](repeating: 0, count: side * side)
        guard
            let page = CGContext(
                data: &dots, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        else { return true }
        page.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        return dots.contains { $0 < 250 }
    }
    private func data(_ picture: CGImage, _ kind: UTType, _ quality: Double) -> Data? {
        let data = NSMutableData()
        guard let page = CGImageDestinationCreateWithData(data, kind.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(page, picture, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(page) ? data as Data : nil
    }
}
