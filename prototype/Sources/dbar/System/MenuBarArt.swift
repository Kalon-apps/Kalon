import AppKit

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
