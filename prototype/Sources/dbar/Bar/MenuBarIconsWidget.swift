import AppKit

/// Other apps' menu bar icons.
final class TrayWidget: Widget {
    private var items: [TrayItem] = []
    private var picture: CGFloat { look.config.own(name, "icon_size") as? Double ?? 16 }
    private var cell: CGFloat { picture + (look.config.own(name, "gap") as? Double ?? 10) }
    override var hovers: Bool { false }
    override var length: CGFloat { TraySource.shared.allowed ? CGFloat(items.count) * cell : cell }
    override func refresh() {
        let hidden = look.config.own(name, "hide") as? [Any] ?? []
        items = Store.shared.tray.filter { i in !hidden.contains { ($0 as? String).map { i.bundle == $0 || i.name == $0 } ?? false } }
        removeAllToolTips(); for (n, i) in items.enumerated() { addToolTip(rect(n), owner: i.name as NSString, userData: nil) }
        needsDisplay = true
    }
    func rect(_ n: Int) -> NSRect { look.vertical ? NSRect(x: 0, y: CGFloat(n) * cell, width: bounds.width, height: cell) : NSRect(x: CGFloat(n) * cell, y: 0, width: cell, height: bounds.height) }
    override func draw(_: NSRect) {
        func put(_ i: NSImage, _ r: NSRect) {
            i.draw(in: NSRect(x: r.midX - i.size.width / 2, y: r.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if !TraySource.shared.allowed { Icons.image("lock.fill", size: 12, color: color("foreground")).map { put($0, bounds) }; return }
        let mono = look.config.own(name, "monochrome") as? Bool ?? true
        for (n, i) in items.enumerated() {
            let chosen = look.config.root.get(["widget", name, "icons", i.name]) as? String
            if let s = chosen, let g = Icons.image(s, size: picture * 0.82, color: color("foreground"), solid: true) { put(g, rect(n)); continue }
            if let g = i.glyph { let f = Icons.fit(g, height: picture, width: picture * 1.4); put(mono ? Icons.tinted(f, color("foreground")) : f, rect(n)) }
            else { put(Icons.letter(i.name, size: picture, color: color("foreground")), rect(n)) }
        }
    }
    override func mouseUp(with e: NSEvent) {
        guard TraySource.shared.allowed else { TraySource.shared.ask(); return }
        let p = convert(e.locationInWindow, from: nil), n = Int((look.vertical ? p.y : p.x) / cell)
        if items.indices.contains(n) { AppDelegate.shared.panels.tray(items[n], from: self, rect: rect(n)) }
    }
    override func rightMouseDown(with e: NSEvent) { mouseUp(with: e) }
    func open(_ name: String) { if let n = items.firstIndex(where: { $0.name == name }) { AppDelegate.shared.panels.tray(items[n], from: self, rect: rect(n)) } }
}
