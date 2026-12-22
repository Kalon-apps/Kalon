import AppKit

enum MenuBarIconsKind: WidgetKind {
    static let name = "tray", needs: [Source] = [MenuBarIconsSource.shared]
    static func view(_ style: Style) -> Widget { MenuBarIconsWidget(style, self) }
}

/// Other apps' menu bar icons, in the bar's own colours. Clicking one opens that app's menu.
final class MenuBarIconsWidget: Widget {
    private let source = MenuBarIconsSource.shared
    private var icons: [(icon: MenuBarIcon, picture: NSImage, hint: NSString)] = []
    private var size: CGFloat { style.option("icon_size", 16.0) }
    private var cell: CGFloat { size + style.option("gap", 10.0) }

    override var hovers: Bool { false }
    override var length: CGFloat { source.allowed ? CGFloat(icons.count) * cell : cell }

    override func refresh() {
        let hidden = Set((style.option("hide", []) as [Any]).compactMap { $0 as? String })
        icons = source.icons.filter { !hidden.contains($0.bundle) && !hidden.contains($0.name) }.map { ($0, picture($0), $0.name as NSString) }
        addHints(); needsDisplay = true
    }
    /// macOS keeps no hold of a hint's text, so `icons` does.
    private func addHints() {
        removeAllToolTips()
        for (index, item) in icons.enumerated() { addToolTip(box(index), owner: item.hint, userData: nil) }
    }
    override func setFrameSize(_ size: NSSize) { let old = frame.size; super.setFrameSize(size); if size != old { addHints() } }
    /// The person's own choice, then the app's icon, then the app's first letter.
    private func picture(_ icon: MenuBarIcon) -> NSImage {
        let color = style.color("foreground")
        if let chosen = style.config.root.get(["widget", name, "icons", icon.name]) as? String, let symbol = Icons.image(chosen, size: size * 0.82, color: color, solid: true) { return symbol }
        guard let picture = icon.picture else { return Icons.letter(icon.name, size: size, color: color) }
        let fitted = Icons.fit(picture, height: size, width: size * 1.4)
        return style.option("monochrome", true) ? Icons.tinted(fitted, color) : fitted
    }
    private func box(_ index: Int) -> NSRect {
        let at = CGFloat(index) * cell
        return style.vertical ? NSRect(x: 0, y: at, width: bounds.width, height: cell) : NSRect(x: at, y: 0, width: cell, height: bounds.height)
    }
    override func draw(_: NSRect) {
        guard source.allowed else {
            if let lock = Icons.image("lock.fill", size: 12, color: style.color("foreground")) { lock.draw(upright: bounds.centered(lock.size)) }
            return
        }
        for (index, item) in icons.enumerated() { item.picture.draw(upright: box(index).centered(item.picture.size)) }
    }

    override func mouseUp(with event: NSEvent) {
        guard source.allowed else { source.ask(); return }
        let spot = convert(event.locationInWindow, from: nil), index = Int((style.vertical ? spot.y : spot.x) / cell)
        if icons.indices.contains(index) { open(index) }
    }
    override func rightMouseDown(with event: NSEvent) { mouseUp(with: event) }
    func open(app: String) { if let index = icons.firstIndex(where: { $0.icon.name == app }) { open(index) } }
    private func open(_ index: Int) { BarApp.shared.panels.openMenu(of: icons[index].icon, from: self, box: box(index)) }
}
