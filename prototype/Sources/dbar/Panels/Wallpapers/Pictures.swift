import AppKit
import IOSurface

/// Reads wallpapers as large as they are needed and no larger.
///
/// What is shown is an `IOSurface`. Core Animation shows its memory as it is; of a `CGImage` it keeps a copy, so each picture would be there twice.
enum Pictures {
    /// More colours than sRGB, so a strong red looks the same here and on the desktop.
    private static let space = CGColorSpace(name: CGColorSpace.displayP3)!

    /// Just large enough to fill this many pixels. nil when it is not a picture.
    static func read(_ url: URL, filling size: CGSize) -> CGImage? {
        let once = [kCGImageSourceShouldCache: false] as CFDictionary  // the large one is not needed a second time
        guard let source = CGImageSourceCreateWithURL(url as CFURL, once),
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let wide = facts[kCGImagePropertyPixelWidth] as? Double, let high = facts[kCGImagePropertyPixelHeight] as? Double, wide > 0, high > 0
        else { return nil }
        let turned = (facts[kCGImagePropertyOrientation] as? Int ?? 1) > 4  // the camera was held upright
        let own = turned ? CGSize(width: high, height: wide) : CGSize(width: wide, height: high)
        let scale = min(1, max(size.width / own.width, size.height / own.height))
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(8192, (max(own.width, own.height) * scale).rounded(.up)),
            ] as CFDictionary)
    }
    /// The middle of the picture, filling this many pixels. With a shape, whose middle is at zero, only what is inside it is left.
    static func surface(_ image: CGImage, _ size: CGSize, cut: CGPath? = nil) -> IOSurface? {
        let own = CGSize(width: image.width, height: image.height)
        let scale = max(size.width / own.width, size.height / own.height)
        return draw(size) { context in
            if let cut {
                context.addPath(cut)
                context.clip()
            }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: -own.width * scale / 2, y: -own.height * scale / 2, width: own.width * scale, height: own.height * scale))
        }
    }
    /// Zero is in the middle.
    static func draw(_ size: CGSize, _ draw: (CGContext) -> Void) -> IOSurface? {
        let (width, height) = (max(1, Int(size.width.rounded())), max(1, Int(size.height.rounded())))
        guard
            let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA])
        else { return nil }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        guard
            let context = CGContext(
                data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        if let colors = space.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, colors) }
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        draw(context)
        return surface
    }

    // MARK: copies on the disk
    /// Large enough for the largest tile of any look, and read in a few milliseconds where the picture itself may take half a second.
    static let copySize = CGSize(width: 1440, height: 900)
    static var folder: URL { HomeFolder.cache.appendingPathComponent("wallpaper-tiles") }

    /// The copy of this picture, which is made when there is none yet.
    static func copy(of url: URL, in folder: URL) -> URL? {
        let kept = Thumbs.kept(url, in: folder)
        if FileManager.default.fileExists(atPath: kept.path) { return kept }
        guard let image = read(url, filling: copySize) else { return nil }
        return Thumbs.keep(image, as: kept) ? kept : nil
    }
}
