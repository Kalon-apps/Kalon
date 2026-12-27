import AppKit

enum MenuBarIconsKind: WidgetKind {
    static let name = "tray", needs: [Source] = [MenuBarIconsSource.shared]
    static func view(_ style: Style) -> Widget { MenuBarIconsWidget(style, self) }
}

/// Other apps' menu bar icons, in the bar's own colours or theirs. Clicking one opens that app's menu.
final class MenuBarIconsWidget: Widget {
    private let source = MenuBarIconsSource.shared
    private struct Item {
        let icon: MenuBarIcon, picture: NSImage, hint: NSString, spoken: String
        init(icon: MenuBarIcon, picture: NSImage, badge: AppBadge?) {
            (self.icon, self.picture) = (icon, picture)
            let status = icon.hasStatus ? icon.statusFrom.map { "as seen at \($0.formatted(date: .omitted, time: .shortened))" } : nil
            hint = [icon.hint, badge?.spoken, status].compactMap { $0 }.joined(separator: ", ") as NSString
            spoken = [icon.name, badge?.spoken].compactMap { $0 }.joined(separator: ", ")
        }
    }
    private var items: [Item] = []
    /// Something moved while the pointer was here. It shows when the pointer has gone.
    private var waits = false
    private var painted: [String: (of: NSImage, fresh: Bool, done: NSImage)] = [:]
    /// Opens the menu of one. Tests only write it down.
    lazy var opens: (MenuBarIcon, NSView, NSRect) -> Void = { BarApp.shared.panels.openMenu(of: $0, from: $1, box: $2) }
    private var size: CGFloat { style.option("icon_size", 16.0) }
    private var gap: CGFloat { style.option("gap", 10.0) }

    override var hovers: Bool { false }
    override var length: CGFloat { source.allowed ? items.map(length).reduce(0, +) : size + gap }
    private func length(_ item: Item) -> CGFloat { (style.vertical ? item.picture.size.height : max(size, item.picture.size.width)) + gap }

    override func refresh() {
        let hidden = Set((style.option("hide", []) as [Any]).compactMap { $0 as? String })
        let new = source.icons.filter { !$0.isHidden(by: hidden) }.map { icon in
            let badge = icon.index == 0 ? source.badges[icon.pid] : nil
            return Item(icon: icon, picture: badge.map { badged(picture(icon), $0) } ?? picture(icon), badge: badge)
        }
        // The pointer comes to click on what lies there. News that would put another icon under it waits, or the click opens the wrong app.
        waits = pointed && !items.isEmpty && (new.map(\.icon.id) != items.map(\.icon.id) || new.map(length) != items.map(length))
        if waits { return }
        items = new
        addHints()
        needsDisplay = true
    }
    var hints: [String] { items.map { $0.hint as String } }
    override func pointedChanged() { if !pointed, waits { source.changed() } }
    /// macOS keeps no hold of a hint's text, so `items` does.
    private func addHints() {
        removeAllToolTips()
        for (index, item) in items.enumerated() { addToolTip(box(index), owner: item.hint, userData: nil) }
    }
    override func setFrameSize(_ size: NSSize) {
        let old = frame.size
        super.setFrameSize(size)
        if size != old { addHints() }
    }

    /// The person's own choice, then the app's icon or words, then the app's first letter.
    private func picture(_ icon: MenuBarIcon) -> NSImage {
        let color = style.color("foreground")
        if let chosen = style.config.root.get(["widget", name, "icons", icon.name]) as? String,
            let symbol = Icons.image(chosen, size: size * 0.82, color: color, solid: true)
        {
            return symbol
        }
        guard let picture = icon.picture else {
            return icon.words.map { Icons.words($0, font: style.config.font(name), color: color) } ?? Icons.letter(icon.name, size: size, color: color)
        }
        // Painting takes longer than looking whether it is the same picture as before.
        let fresh = icon.statusFrom != nil || !icon.hasStatus
        if let last = painted[icon.id], last.of === picture, last.fresh == fresh { return last.done }
        let done = IconColors(style.config).paint(Icons.fit(picture, height: size, width: size * 2.6), ink: color, fresh: fresh)
        painted[icon.id] = (picture, fresh, done)
        return done
    }
    /// The number at the upper right of the icon, as in the Dock. The icon gives way a little around it, so it stays readable.
    private func badged(_ icon: NSImage, _ badge: AppBadge) -> NSImage {
        Icons.badged(icon, badge.text, size: size, ground: style.paint("primary"), ink: style.paint("on_primary"))
    }
    private func box(_ index: Int) -> NSRect {
        let at = items.prefix(index).map(length).reduce(0, +)
        let long = length(items[index])
        return style.vertical ? NSRect(x: 0, y: at, width: bounds.width, height: long) : NSRect(x: at, y: 0, width: long, height: bounds.height)
    }
    override func draw(_: NSRect) {
        guard source.allowed else {
            if let lock = Icons.image("lock.fill", size: 12, color: style.color("foreground")) { lock.draw(upright: bounds.centered(lock.size)) }
            return
        }
        for (index, item) in items.enumerated() { item.picture.draw(upright: box(index).centered(item.picture.size)) }
    }

    override var parts: [(name: String, box: NSRect, press: () -> Void)] {
        source.allowed ? items.indices.map { index in (items[index].spoken, box(index), { [weak self] in self?.open(index) }) } : []
    }
    override func accessibilityLabel() -> String? { source.allowed ? "Menu bar icons" : "Menu bar icons, need your permission" }
    override func accessibilityPerformPress() -> Bool {
        if !source.allowed { source.ask() }
        return true
    }
    override func clicked(at spot: NSPoint) {
        guard source.allowed else {
            source.ask()
            return
        }
        if let index = items.indices.first(where: { box($0).contains(spot) }) { open(index) }
    }
    override func rightMouseDown(with event: NSEvent) { clicked(at: convert(event.locationInWindow, from: nil)) }
    /// false when that app has no icon here.
    func open(app: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.icon.name == app }) else { return false }
        open(index)
        return true
    }
    private func open(_ index: Int) { if let icon = items[index].icon.now(among: source.icons) { opens(icon, self, box(index)) } }
}
