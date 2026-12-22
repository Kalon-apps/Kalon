import AppKit

/// 1…10 with a highlight that slides to the current workspace. Each state (focused, occupied, empty) can have its own look.
final class WorkspacesWidget: Widget {
    private final class Numbers: NSView {
        var paint: () -> Void = {}
        override var isFlipped: Bool { true }
        override func draw(_: NSRect) { paint() }
        override func hitTest(_: NSPoint) -> NSView? { nil }
    }
    private let pill = CALayer(), numbers = Numbers()
    private var shown: [Workspace] = [], cells: [NSRect] = [], total: CGFloat = 0, placed = false
    override var hovers: Bool { false }
    /// Set when the bar is too short for everything: empty workspaces give way.
    var compact = false { didSet { if compact != oldValue { refresh() } } }
    private var c: Config { look.config }
    private var style: String { c.own(name, "style") as? String ?? "numbers" }
    override var length: CGFloat { total }
    private func state(_ w: Workspace) -> String { w.focused ? "focused" : w.windows > 0 ? "occupied" : "empty" }

    override init(_ name: String, _ look: Look) {
        super.init(name, look)
        layer?.addSublayer(pill); addSubview(numbers); numbers.autoresizingMask = [.width, .height]
        numbers.wantsLayer = true; numbers.paint = { [weak self] in self?.paint() }
        pill.backgroundColor = look.theme.color(c.sstr(name, "background", "focused"), c.snum(name, "background_opacity", "focused")).cgColor
        let edge = color("border", "focused"); if edge.alphaComponent > 0 { pill.borderColor = edge.cgColor; pill.borderWidth = c.snum(name, "border_width", "focused") }
    }
    required init?(coder: NSCoder) { nil }

    override func refresh() {
        let hide = compact || c.own(name, "hide_empty") as? Bool ?? false
        shown = Store.shared.workspaces.filter { !hide || $0.windows > 0 || $0.focused }
        var at = edge("padding_outer", "start"); cells = []
        for (i, w) in shown.enumerated() {
            let s = state(w), high = number(c.style(name, "height", s)) ?? height, wide = number(c.style(name, "width", s)) ?? height
            if i > 0 { at += Config.space(c.own(name, "gap"), i - 1) }
            let across = (look.thickness - high) / 2
            cells.append(look.vertical ? NSRect(x: across, y: at, width: high, height: wide) : NSRect(x: at, y: across, width: wide, height: high)); at += wide
        }
        total = shown.isEmpty ? 0 : at + edge("padding_outer", "end")
        numbers.needsDisplay = true; move(animated: placed)
    }
    override func layout() { super.layout(); numbers.frame = bounds; move(animated: false) }
    private func shape(_ r: NSRect, _ s: String) -> (NSRect, CGFloat) {
        if style == "dots" {
            let d = min(r.width, r.height) * (s == "focused" ? 0.36 : s == "occupied" ? 0.3 : 0.2), long = s == "focused" ? (look.vertical ? r.height : r.width) * 0.76 : d
            return (look.vertical ? NSRect(x: r.midX - d / 2, y: r.midY - long / 2, width: d, height: long) : NSRect(x: r.midX - long / 2, y: r.midY - d / 2, width: long, height: d), d / 2)
        }
        return (r, min(c.snum(name, "radius", s), min(r.width, r.height) / 2))
    }
    private func move(animated: Bool) {
        guard let i = shown.firstIndex(where: \.focused), cells.indices.contains(i) else { pill.isHidden = true; return }
        let animated = animated && c.own(name, "sliding") as? Bool ?? true
        CATransaction.begin(); CATransaction.setDisableActions(!animated); CATransaction.setAnimationDuration(Double(c.num("bar", "animation")))
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        let (r, radius) = shape(cells[i], "focused")
        pill.isHidden = false; pill.cornerRadius = radius; pill.frame = r; CATransaction.commit(); placed = true
    }
    private func paint() {
        let labels = c.own(name, "labels") as? [Any] ?? [], on = c.own(name, "label_on") as? String ?? "all", rule = look.theme.color(c.own(name, "separator") as? String ?? "none")
        if rule.alphaComponent > 0 { rule.setFill(); for i in cells.indices.dropFirst() { let a = cells[i - 1], b = cells[i], long = height * 0.45; (look.vertical ? NSRect(x: a.midX - long / 2, y: (a.maxY + b.minY) / 2 - 0.5, width: long, height: 1) : NSRect(x: (a.maxX + b.minX) / 2 - 0.5, y: a.midY - long / 2, width: 1, height: long)).fill() } }
        for (i, w) in shown.enumerated() where cells.indices.contains(i) {
            let s = state(w), (r, radius) = shape(cells[i], s)
            if style == "dots" { if !w.focused { color("foreground", s).setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }; continue }
            if !w.focused {
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
                look.theme.color(c.sstr(name, "background", s), c.snum(name, "background_opacity", s)).setFill(); path.fill()
                let edge = color("border", s); if edge.alphaComponent > 0 { edge.setStroke(); path.lineWidth = c.snum(name, "border_width", s); path.stroke() }
            }
            if on == "none" || on == "in use" && s == "empty" { continue }
            let label = labels.indices.contains(w.number - 1) ? labels[w.number - 1] as? String ?? w.name : w.name
            let t = NSAttributedString(string: label, attributes: [.font: c.font(name, state: s), .foregroundColor: color("foreground", s)]), z = t.size()
            t.draw(at: NSPoint(x: r.midX - z.width / 2 + (look.vertical ? offset : 0), y: r.midY - z.height / 2 + (look.vertical ? 0 : offset)))
        }
    }
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), at = look.vertical ? p.y : p.x
        let near = cells.enumerated().min { abs((look.vertical ? $0.1.midY : $0.1.midX) - at) < abs((look.vertical ? $1.1.midY : $1.1.midX) - at) }
        if let i = near?.offset { fire("workspace.\(shown[i].number)") }
    }
}
