import AppKit

enum ModesKind: WidgetKind {
    static let name = "modes"
    /// Night Shift alone takes most of a megabyte, so only what is wanted is watched.
    static func needs(_ name: String, _ config: Config) -> [Source] {
        chosen(name, config).reduce(into: []) { all, mode in if !all.contains(where: { $0 === mode.source }) { all.append(mode.source) } }
    }
    static func chosen(_ name: String, _ config: Config) -> [Mode] {
        (config.own(name, "show") as? [Any] ?? []).compactMap { ($0 as? String).flatMap(Mode.find) }
    }
    static func view(_ style: Style) -> Widget { ModesWidget(style, self) }
}

/// A small icon for each thing that is switched on, so none is forgotten. A click turns that one off.
final class ModesWidget: Widget {
    private var shown: [(mode: Mode, picture: NSImage)] = []
    private var gap: CGFloat { style.option("gap", 8.0) }

    override var hovers: Bool { false }
    override var length: CGFloat {
        shown.isEmpty ? 0 : shown.map(long).reduce(style.edge("padding", "start") + style.edge("padding", "end") - gap, +).rounded(.up)
    }
    private func long(_ one: (mode: Mode, picture: NSImage)) -> CGFloat { (style.vertical ? one.picture.size.height : one.picture.size.width) + gap }

    override func refresh() {
        shown = ModesKind.chosen(name, style.config).filter { $0.on() }.compactMap { mode in
            Icons.image(mode.icon, size: style.number("icon_size"), color: style.color("foreground"), solid: true).map { (mode, $0) }
        }
        addHints()
        needsDisplay = true
    }
    private var hints: [NSString] = []  // macOS keeps no hold of a hint's text
    private func addHints() {
        removeAllToolTips()
        hints = shown.map { "\($0.mode.title) is on. Click to turn it off." as NSString }
        for (index, hint) in hints.enumerated() { addToolTip(box(index), owner: hint, userData: nil) }
    }
    override func setFrameSize(_ size: NSSize) {
        let old = frame.size
        super.setFrameSize(size)
        if size != old { addHints() }
    }

    /// Half of the gap on both sides belongs to an icon, so the whole row can be pressed.
    private func box(_ index: Int) -> NSRect {
        let at = shown.prefix(index).map(long).reduce(style.edge("padding", "start") - gap / 2, +)
        let long = long(shown[index])
        return style.vertical ? NSRect(x: 0, y: at, width: bounds.width, height: long) : NSRect(x: at, y: 0, width: long, height: bounds.height)
    }
    override func draw(_: NSRect) { for (index, one) in shown.enumerated() { one.picture.draw(upright: box(index).centered(one.picture.size)) } }

    override var parts: [(name: String, box: NSRect, press: () -> Void)] {
        shown.indices.map { index in
            let mode = shown[index].mode
            return (mode.title, box(index), { [weak self] in self?.perform(mode.action) })
        }
    }
    override func clicked(at spot: NSPoint) { parts.first { $0.box.contains(spot) }?.press() }
}
