import AppKit

/// Kalon's own icon, and the small mark in one colour. The icon is read from the app where it is shown, and goes with that page.
enum OwnPicture {
    /// The name of the mark where symbols have names.
    static let word = "kalon"
    static var folder = Bundle.main.resourceURL!
    static var app: NSImage? { NSImage(contentsOf: folder.appendingPathComponent("AppIcon.icns")) }

    /// The icon as the page of an e-ink screen would show it, for a place this many points wide.
    static func printed(_ points: CGFloat) -> NSImage? {
        let side = Int(points * 2)
        guard let app,
            let page = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32), let bytes = page.bitmapData
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: page)
        app.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        let inks = (0...255).map { EInk.ink(bright: Double($0) / 255) }
        for at in stride(from: 0, to: side * side * 4, by: 4) where bytes[at + 3] > 0 {
            let alpha = Double(bytes[at + 3])  // the colours are stored times this
            let bright = (0.299 * Double(bytes[at]) + 0.587 * Double(bytes[at + 1]) + 0.114 * Double(bytes[at + 2])) / alpha
            let ink = inks[min(255, Int(bright * 255))]
            for part in 0..<3 { bytes[at + part] = UInt8(ink[part] * alpha) }
        }
        let picture = NSImage(size: NSSize(width: points, height: points))
        picture.addRepresentation(page)
        return picture
    }

    private static var marks: [String: NSImage] = [:]
    /// Of Kalon or another of the family. It takes the colour of what stands beside it.
    static func mark(_ name: String) -> NSImage? {
        if let mark = marks[name] { return mark }
        let mark = NSImage(contentsOf: folder.appendingPathComponent("marks/\(name).pdf"))
        mark?.isTemplate = true
        marks[name] = mark
        return mark
    }
    /// What Kalon says itself carries its icon, as with every other app.
    static func path(of app: String) -> String? { app == "Kalon" ? Bundle.main.bundlePath : nil }
}
