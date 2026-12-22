import AppKit
import ApplicationServices

struct TrayItem: Identifiable { let id: String, name: String, bundle: String, element: AXUIElement; var glyph: NSImage? }

struct MenuEntry: Identifiable {
    let id = UUID(), title: String, enabled: Bool, checked: Bool, separator: Bool, hasChildren: Bool, element: AXUIElement
}

enum AX {
    static func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    static func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
    static func x(_ e: AXUIElement) -> CGFloat {
        var p = CGPoint.zero, s = CGSize.zero
        if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
        if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        return p.x + s.width / 2
    }
    /// The entries of a tray item or of a submenu, read without opening it.
    static func menu(_ e: AXUIElement) -> [MenuEntry] {
        children(e).flatMap(children).map { i in
            let raw = attr(i, "AXTitle") as? String ?? attr(i, "AXDescription") as? String ?? ""
            let title = raw.split(separator: "\n").first.map(String.init) ?? ""
            return MenuEntry(title: title, enabled: attr(i, "AXEnabled") as? Bool ?? false, checked: !(attr(i, "AXMenuItemMarkChar") as? String ?? "").isEmpty,
                             separator: title.isEmpty, hasChildren: !children(i).isEmpty, element: i)
        }
    }
    static func press(_ e: AXUIElement) { DispatchQueue.global(qos: .userInitiated).async { AXUIElementPerformAction(e, "AXPress" as CFString) } }
}

/// The menu bar icons of other running apps, re-read when an app starts or quits.
final class TraySource: Source {
    static let shared = TraySource()
    private var tokens: [Any] = [], glyphs: [String: NSImage] = [:]
    private let queue = DispatchQueue(label: "tray", qos: .utility)
    var allowed: Bool { AXIsProcessTrusted() }

    func start() {
        guard tokens.isEmpty else { return }
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                self?.read(); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.read() }   // many apps add their icon late
            })
        }
        read()
    }
    func stop() { tokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }; tokens = []; Store.shared.tray = [] }
    func ask() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    func read() {
        guard allowed else { Store.shared.changed(.tray); return }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier != nil && $0.bundleIdentifier != "com.apple.controlcenter" && $0.processIdentifier != getpid() }
        queue.async { [weak self] in
            var found: [(CGFloat, TrayItem)] = []
            for a in apps {
                let e = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(e, 0.25)
                guard let bar = AX.attr(e, "AXExtrasMenuBar") else { continue }
                for (n, k) in AX.children(bar as! AXUIElement).enumerated() {
                    let id = "\(a.bundleIdentifier!)#\(n)"
                    found.append((AX.x(k), TrayItem(id: id, name: a.localizedName ?? "", bundle: a.bundleIdentifier!, element: k, glyph: TrayArt.find(a, title: AX.attr(k, "AXTitle") as? String))))
                }
            }
            let sorted = found.sorted { $0.0 < $1.0 }.map(\.1)
            DispatchQueue.main.async {
                guard let self, !self.tokens.isEmpty else { return }
                Store.shared.tray = sorted.map { var i = $0; i.glyph = i.glyph ?? self.glyphs[$0.id]; return i }
                Store.shared.changed(.tray)
            }
        }
    }

    /// Some apps carry no icon we can read. Copy theirs from the macOS menu bar, but only once it has stopped moving.
    func capture() {
        let items = Store.shared.tray.filter { $0.glyph == nil }
        guard !items.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        queue.async { [weak self] in
            func visible() -> [Int: CGRect] {
                var out: [Int: CGRect] = [:]
                for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [Table] ?? [] where w["kCGWindowLayer"] as? Int == 25 {
                    if let b = w["kCGWindowBounds"] as? [String: Double], let id = w["kCGWindowNumber"] as? Int, b["Width"]! < 200, b["Y"]! == 0 { out[id] = CGRect(x: b["X"]!, y: 0, width: b["Width"]!, height: b["Height"]!) }
                }
                return out
            }
            let first = visible(); guard !first.isEmpty else { return }
            Thread.sleep(forTimeInterval: 0.25); guard visible() == first else { return }
            var got: [String: NSImage] = [:]
            for i in items {
                let x = AX.x(i.element)
                guard let (id, r) = first.first(where: { abs($0.value.midX - x) < 3 }), let cg = Self.image(UInt32(id)) else { continue }
                got[i.id] = Self.trimmed(cg, scale: CGFloat(cg.width) / r.width)
            }
            DispatchQueue.main.async {
                guard let self, !got.isEmpty else { return }
                self.glyphs.merge(got) { $1 }
                Store.shared.tray = Store.shared.tray.map { var i = $0; i.glyph = i.glyph ?? self.glyphs[$0.id]; return i }
                Store.shared.changed(.tray)
            }
        }
    }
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
    private static func image(_ window: UInt32) -> CGImage? {
        guard let f = dlsym(library, "SLSHWCaptureWindowList"), let c = dlsym(library, "SLSMainConnectionID") else { return nil }
        var id = window
        let connection = unsafeBitCast(c, to: (@convention(c) () -> Int32).self)()
        return (unsafeBitCast(f, to: (@convention(c) (Int32, UnsafePointer<UInt32>, Int32, UInt32) -> Unmanaged<CFArray>?).self)(connection, &id, 1, 1 << 11 | 1 << 8)?
            .takeRetainedValue() as? [CGImage])?.first
    }
}

/// Finds the menu bar icon an app carries inside itself, so nothing has to be copied from the screen.
enum TrayArt {
    private static var cache: [String: NSImage?] = [:]
    private static let wanted = "menu[ _-]?bar|status[ _-]?(bar|item|icon|template)|statustemplate|(^|[_-])tray"
    private static let unwanted = "dev|off|error|attention|warning|dim|dot|update|record|transcrib|dark|light|onboard|alert|disconnect|pause|badge"

    /// Runs on the tray queue only.
    static func find(_ app: NSRunningApplication, title: String?) -> NSImage? {
        if let t = title, !t.isEmpty, let i = NSImage(systemSymbolName: t, accessibilityDescription: nil) { return i }   // the icon is a system symbol
        guard let id = app.bundleIdentifier, let url = app.bundleURL else { return nil }
        if let hit = cache[id] { return hit }
        let art = search(url); cache[id] = art; return art
    }
    private static func matches(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Plain, short names win over variants such as "…Off" or "…Dark".
    private static func rank(_ n: String) -> Int { n.count + (matches(n, unwanted) ? 100 : 0) + (matches(n, "[0-9]") ? 5 : 0) }

    private static func search(_ app: URL) -> NSImage? {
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
}
