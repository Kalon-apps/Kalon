import AppKit

/// Pictures for other apps' menu bar icons.
///
/// Reading an app's own drawings loads macOS's whole image machinery and keeps it in memory. So a helper, which is Kalon
/// started with `draw-icons`, looks inside the apps once, saves small pictures and ends. The bar only ever opens those.
enum MenuBarArt {
    static var folder: URL { elsewhere ?? HomeFolder.cache.appendingPathComponent("menu-bar-icons") }
    /// Where a test puts its own.
    static var elsewhere: URL?
    static var names: URL { folder.appendingPathComponent("seen.json") }
    private static let height = 48  // pixels: sharp up to 24 points
    private static func file(_ bundle: String) -> URL { folder.appendingPathComponent(bundle.replacingOccurrences(of: "/", with: "_") + ".png") }

    /// A copy of the real icon if there ever was one, or else the drawing found inside the app.
    static func picture(of icon: MenuBarIcon) -> NSImage? { saved(copy(icon)) ?? (icon.index == 0 ? saved(file(icon.bundle)) : nil) }
    static func picture(id: String, bundle: String) -> NSImage? { saved(file("\(id).copy")) ?? saved(file(bundle)) }
    /// When each of its saved pictures was made.
    static func dates(of icon: MenuBarIcon) -> [String] { [copy(icon), file(icon.bundle)].map { "\(date($0, .contentModificationDateKey)?.timeIntervalSince1970 ?? 0)" } }
    static func copyDate(_ icon: MenuBarIcon) -> Date? { date(copy(icon), .contentModificationDateKey) }
    /// Whether there is a copy from after the app's last update.
    static func copied(_ icon: MenuBarIcon) -> Bool { isGood(date(copy(icon), .contentModificationDateKey), for: icon.updated) }
    static func isGood(_ copied: Date?, for updated: Date?) -> Bool { copied.map { $0 >= updated ?? .distantPast } ?? false }
    static func forget(_ icon: MenuBarIcon) { remove(copy(icon)) }
    static func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }
    /// When this app came onto this Mac. The date inside an app is from when it was made.
    static func updated(_ app: URL) -> Date? { date(app.appendingPathComponent("Contents/Info.plist"), .attributeModificationDateKey) }
    static func date(_ url: URL, _ kind: URLResourceKey = .contentModificationDateKey) -> Date? {
        (try? url.resourceValues(forKeys: [kind]))?.allValues[kind] as? Date
    }
    static func copy(_ icon: MenuBarIcon) -> URL { file("\(icon.id).copy") }
    static func image(_ url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return NSBitmapImageRep(data: data)?.cgImage
    }
    private static func saved(_ url: URL) -> NSImage? {
        guard let picture = image(url) else { return nil }
        return NSImage(cgImage: picture, size: NSSize(width: picture.width / 2, height: picture.height / 2))
    }

    // MARK: one copy for each status
    static func copy(_ icon: MenuBarIcon, for word: String) -> URL { file("\(icon.id).word-\(word)") }
    static func word(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent.components(separatedBy: ".word-").last ?? "" }
    /// The oldest first.
    static func words(of icon: MenuBarIcon) -> [URL] {
        let start = copy(icon, for: "").deletingPathExtension().lastPathComponent
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(start) }.sorted { date($0) ?? .distantPast < date($1) ?? .distantPast }
    }
    static func save(_ icon: MenuBarIcon, for word: String) { try? Data(contentsOf: copy(icon)).write(to: copy(icon, for: word), options: .atomic) }
    static func use(_ icon: MenuBarIcon, for word: String) -> Bool {
        (try? Data(contentsOf: copy(icon, for: word)).write(to: copy(icon), options: .atomic)) != nil
    }
    /// Apps without a saved picture, or updated since it was saved. An empty file means: looked, found nothing.
    static func missing(_ icons: [MenuBarIcon], among apps: [MenuBarApp]) -> [URL] {
        let wanted = Set(icons.filter { $0.picture == nil }.map(\.bundle))
        return apps.compactMap { app in
            guard wanted.contains(app.bundle), let url = app.url() else { return nil }
            return isGood(date(file(app.bundle), .contentModificationDateKey), for: updated(url)) ? nil : url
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
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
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
        var found: [(name: String, load: () -> NSImage?)] = catalog(resources.appendingPathComponent("Assets.car")).filter { matches($0, wanted) }.map { n in
            (n, { Bundle(url: app)?.image(forResource: n) })
        }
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
            let made = raw.perform(NSSelectorFromString("initWithURL:error:"), with: car, with: nil)?.takeUnretainedValue() as? NSObject
        else { return [] }
        return made.perform(NSSelectorFromString("allImageNames"))?.takeUnretainedValue() as? [String] ?? []
    }

    // MARK: copying from the screen
    struct Window: Equatable { let number: Int, name: String, frame: CGRect }
    /// The windows of the macOS menu bar icons on show now.
    static func windows() -> [Window] {
        windows(CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [Table] ?? [], on: CGDisplayBounds(CGMainDisplayID()))
    }
    /// Another screen shows the same icons again, perhaps at another size.
    static func windows(_ all: [Table], on screen: CGRect) -> [Window] {
        all.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 25, let number = window[kCGWindowNumber as String] as? Int,
                let box = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: box), frame.minY == screen.minY, frame.width > 0, frame.width < 400,
                screen.minX <= frame.midX, frame.midX < screen.maxX
            else { return nil }
            return Window(number: number, name: window[kCGWindowName as String] as? String ?? "", frame: frame)
        }
    }
    /// Also while it slides in or out.
    static var barIsOnScreen: Bool {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [Table] ?? []).contains {
            $0[kCGWindowLayer as String] as? Int == 24 && $0[kCGWindowName as String] as? String == "Menubar"
        }
    }
    /// macOS names many of these windows after the app. The others are found by where they are.
    static func window(of icon: MenuBarIcon, middle: CGFloat, among windows: [Window], alone: Bool) -> Window? {
        if alone, let named = windows.first(where: { $0.name == icon.bundle }) { return named }
        return windows.filter { abs($0.frame.midX - middle) < 4 }.min { abs($0.frame.midX - middle) < abs($1.frame.midX - middle) }
    }
    /// Saves the icon's picture. `false` when there is nothing in it or nothing new.
    static func keep(_ picture: CGImage, for icon: MenuBarIcon) -> Bool {
        guard let picture = trimmed(picture),
            let data = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])
        else { return false }
        guard (try? Data(contentsOf: copy(icon))) != data else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: copy(icon), options: .atomic)) != nil
    }
    /// Cuts away the empty space around a copied icon.
    static func trimmed(_ picture: CGImage) -> CGImage? {
        guard let pixels = Pixels(picture) else { return nil }
        var box: (left: Int, right: Int, top: Int, bottom: Int)?
        for y in 0..<pixels.height {
            for x in 0..<pixels.width where pixels.alpha(x, y) > 24 {
                box = box.map { (min($0.left, x), max($0.right, x), min($0.top, y), max($0.bottom, y)) } ?? (x, x, y, y)
            }
        }
        return box.flatMap { picture.cropping(to: CGRect(x: $0.left, y: $0.top, width: $0.right - $0.left + 1, height: $0.bottom - $0.top + 1)) }
    }
    private typealias Capture = @convention(c) (Int32, UnsafePointer<UInt32>, Int32, UInt32) -> Unmanaged<CFArray>?
    private static let library = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let me = PrivateCall.function(library, "SLSMainConnectionID", as: (@convention(c) () -> Int32).self)?() ?? 0
    private static let captureList = PrivateCall.function(library, "SLSHWCaptureWindowList", as: Capture.self)
    /// All of them at once, which is as quick as one: macOS gives a single picture with every window at its place.
    static func capture(_ windows: [Window]) -> [(window: Window, picture: CGImage)] {
        guard !windows.isEmpty else { return [] }
        let numbers = windows.map { UInt32($0.number) }
        let unclippedAtFullSize: UInt32 = 1 << 11 | 1 << 8
        guard let all = (captureList?(me, numbers, Int32(numbers.count), unclippedAtFullSize)?.takeRetainedValue() as? [CGImage])?.first else { return [] }
        return cut(all, windows)
    }
    static func cut(_ all: CGImage, _ windows: [Window]) -> [(window: Window, picture: CGImage)] {
        let all = Pixels(all)?.strengthened() ?? all
        let whole = windows.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        let scale = CGFloat(all.width) / whole.width
        return windows.compactMap { window in
            let box = window.frame.offsetBy(dx: -whole.minX, dy: -whole.minY)
            let piece = all.cropping(to: CGRect(x: box.minX * scale, y: box.minY * scale, width: box.width * scale, height: box.height * scale))
            // macOS draws an ordinary icon at 85%. One that is much weaker says "off" and should keep saying so.
            return piece.map { (window, Pixels($0)?.strengthened(from: 180) ?? $0) }
        }
    }
}
