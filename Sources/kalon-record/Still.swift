import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// One picture as it was on the screen, and how many of its dots make one point there.
struct Still {
    let image: CGImage
    var scale: CGFloat = 1

    init(_ image: CGImage, scale: CGFloat = 1) { (self.image, self.scale) = (image, scale) }
    /// One picture of a film.
    init?(_ dots: CVPixelBuffer) {
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(dots, options: nil, imageOut: &image)
        guard let image else { return nil }
        self.init(image)
    }

    /// Every dot and its colors as they are. It says how large it was on the screen, so it opens and pastes at that size.
    func png() -> Data? {
        let data = NSMutableData()
        guard let page = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        let dots = 72 * scale
        CGImageDestinationAddImage(page, image, [kCGImagePropertyDPIWidth: dots, kCGImagePropertyDPIHeight: dots] as CFDictionary)
        return CGImageDestinationFinalize(page) ? data as Data : nil
    }

    /// Writes a copy at most this wide, for the panel. When there is none, one of an earlier picture does not stay in its place.
    static func thumb(of picture: Still?, to path: String?, width: Int = 560) {
        guard let path else { return }
        do {
            guard let data = picture?.narrowed(to: width)?.png() else { throw Problem("There is no small picture.") }
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch { try? FileManager.default.removeItem(atPath: path) }
    }
    private func narrowed(to width: Int) -> Still? {
        guard image.width > width else { return Still(image) }
        let height = max(1, Int((Double(image.height * width) / Double(image.width)).rounded()))
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        guard
            let page = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        page.interpolationQuality = .high
        page.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return page.makeImage().map { Still($0) }
    }
}
