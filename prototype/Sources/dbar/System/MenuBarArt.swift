import AppKit

/// Pictures for other apps' menu bar icons.
///
/// Reading an app's own drawings loads macOS's whole image machinery and keeps it in memory. So a helper, which is dbar
/// started with `draw-icons`, looks inside the apps once, saves small pictures and ends. The bar only ever opens those.
enum MenuBarArt {
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("dev.dbar/menu-bar-icons")
    private static let height = 48                                               // pixels: sharp up to 24 points
    private static func file(_ bundle: String) -> URL { folder.appendingPathComponent(bundle.replacingOccurrences(of: "/", with: "_") + ".png") }

    static func saved(_ bundle: String) -> NSImage? {
        guard let data = try? Data(contentsOf: file(bundle)), !data.isEmpty, let bitmap = NSBitmapImageRep(data: data), let picture = bitmap.cgImage else { return nil }
        return NSImage(cgImage: picture, size: NSSize(width: picture.width / 2, height: picture.height / 2))
    }
    /// Apps without a saved picture, or updated since it was saved. An empty file means: looked, found nothing.
    static func missing(_ icons: [MenuBarIcon], among apps: [NSRunningApplication]) -> [URL] {
        let wanted = Set(icons.filter { $0.picture == nil }.map(\.bundle))
        func date(_ url: URL) -> Date? { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }
        return apps.compactMap { app in
            guard let id = app.bundleIdentifier, wanted.contains(id), let url = app.bundleURL else { return nil }
            guard let drawn = date(file(id)), let changed = date(url.appendingPathComponent("Contents/Info.plist")) else { return url }
            return drawn < changed ? url : nil
        }
    }
    static func draw(_ apps: [URL], done: @escaping () -> Void) {
        run(Bundle.main.executablePath!, ["draw-icons"] + apps.map(\.path)) { _ in done() }
    }
    /// The helper's whole job.
    static func drawAll(_ apps: [String]) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for path in apps {
            guard let id = Bundle(path: path)?.bundleIdentifier else { continue }
            try? (search(URL(fileURLWithPath: path)).flatMap(png) ?? Data()).write(to: file(id), options: .atomic)
        }
    }
    private static func png(_ image: NSImage) -> Data? {
        guard image.size.height > 0 else { return nil }
        let width = min(4 * height, max(1, Int(image.size.width / image.size.height * CGFloat(height))))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap); NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        return bitmap.representation(using: .png, properties: [:])
    }

    // MARK: looking inside an app
    private static let wanted = "menu[ _-]?bar|status[ _-]?(bar|item|icon|template)|statustemplate|(^|[_-])tray"
    private static let unwanted = "dev|off|error|attention|warning|dim|dot|update|record|transcrib|dark|light|onboard|alert|disconnect|pause|badge"

    private static func matches(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Plain, short names win over variants such as "…Off" or "…Dark".
    private static func rank(_ n: String) -> Int { n.count + (matches(n, unwanted) ? 100 : 0) + (matches(n, "[0-9]") ? 5 : 0) }

    static func search(_ app: URL) -> NSImage? {
        let resources = app.appendingPathComponent("Contents/Resources")
        var found: [(name: String, load: () -> NSImage?)] = catalog(resources.appendingPathComponent("Assets.car")).filter { matches($0, wanted) }.map { n in (n, { Bundle(url: app)?.image(forResource: n) }) }
        if let walk = FileManager.default.enumerator(at: resources, includingPropertiesForKeys: nil) {
            for case let f as URL in walk where walk.level <= 5 && ["png", "pdf", "svg", "tiff"].contains(f.pathExtension) {
                let n = f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "@2x", with: "")
                if matches(n, wanted) { found.append((n, { NSImage(contentsOf: f) })) }
            }
        }
        for c in found.sorted(by: { rank($0.name) < rank($1.name) }) { if let i = c.load(), i.size.width > 0 { return i } }
        return nil
    }
    private static func catalog(_ car: URL) -> [String] {
        guard FileManager.default.fileExists(atPath: car.path), dlopen("/System/Library/PrivateFrameworks/CoreUI.framework/CoreUI", RTLD_NOW) != nil,
              let c = NSClassFromString("CUICatalog") as? NSObject.Type,
              let raw = c.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject,
              let made = raw.perform(NSSelectorFromString("initWithURL:error:"), with: car, with: nil)?.takeUnretainedValue() as? NSObject else { return [] }
        return made.perform(NSSelectorFromString("allImageNames"))?.takeUnretainedValue() as? [String] ?? []
    }

    // MARK: copying from the screen
    /// The windows of the macOS menu bar icons on show now, by window number.
    static func windows() -> [Int: CGRect] {
        var found: [Int: CGRect] = [:]
        for window in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [Table] ?? [] where window[kCGWindowLayer as String] as? Int == 25 {
            guard let id = window[kCGWindowNumber as String] as? Int, let box = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box),
                  frame.minY == 0, frame.width < 200 else { continue }
            found[id] = frame
        }
        return found
    }
    static func copy(_ window: Int, width: CGFloat) -> NSImage? { capture(UInt32(window)).flatMap { trimmed($0, scale: CGFloat($0.width) / width) } }
    /// Cuts away the empty space around a copied icon.
    private static func trimmed(_ cg: CGImage, scale: CGFloat) -> NSImage? {
        let w = cg.width, h = cg.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = c.data!.assumingMemoryBound(to: UInt8.self); var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h { for x in 0..<w where p[(y * w + x) * 4 + 3] > 24 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0, let cut = cg.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)) else { return nil }
        return NSImage(cgImage: cut, size: NSSize(width: CGFloat(cut.width) / scale, height: CGFloat(cut.height) / scale))
    }
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static func capture(_ window: UInt32) -> CGImage? {
        guard let f = dlsym(library, "SLSHWCaptureWindowList"), let c = dlsym(library, "SLSMainConnectionID") else { return nil }
        var id = window
        let connection = unsafeBitCast(c, to: (@convention(c) () -> Int32).self)()
        return (unsafeBitCast(f, to: (@convention(c) (Int32, UnsafePointer<UInt32>, Int32, UInt32) -> Unmanaged<CFArray>?).self)(connection, &id, 1, 1 << 11 | 1 << 8)?
            .takeRetainedValue() as? [CGImage])?.first
    }
}
