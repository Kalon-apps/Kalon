import AppKit

enum WorkspacesKind: WidgetKind {
    static let name = "workspaces", needs: [Source] = [WorkspaceSource.shared], clicks = ["scroll_up": "workspace.prev", "scroll_down": "workspace.next"]
    static func view(_ style: Style) -> Widget { WorkspacesWidget(style, self) }
}

/// Numbers or dots, with a highlight that slides to the current workspace. Each state (focused, occupied, empty) can have its own look.
final class WorkspacesWidget: Widget {
    /// Set when the bar is too short for everything: empty workspaces give way.
    var compact = false { didSet { if compact != oldValue { refresh() } } }
    override var hovers: Bool { false }
    override var length: CGFloat { total }
    override var scrollStep: CGFloat { 30 }

    private let highlight = CALayer(), labels = Labels()
    private var shown: [Workspace] = [], cells: [NSRect] = [], total: CGFloat = 0, placed = false
    private var dots: Bool { style.option("style", "numbers") == "dots" }

    override init(_ style: Style, _ kind: WidgetKind.Type) {
        super.init(style, kind)
        layer?.addSublayer(highlight)
        labels.wantsLayer = true
        labels.autoresizingMask = [.width, .height]
        labels.paint = { [weak self] in self?.paint() }
        addSubview(labels)
        highlight.backgroundColor = style.look.theme.color(style.text("background", "focused"), style.number("background_opacity", "focused")).cgColor
        let edge = style.color("border", "focused")
        if edge.alphaComponent > 0 {
            highlight.borderColor = edge.cgColor
            highlight.borderWidth = style.number("border_width", "focused")
        }
    }
    required init?(coder: NSCoder) { nil }

    override func refresh() {
        let hidesEmpty = compact || style.option("hide_empty", false)
        let gap: Any? = style.option("gap")
        shown = WorkspaceSource.shared.list.filter { !hidesEmpty || $0.windows > 0 || $0.focused }
        var at = style.edge("padding_outer", "start")
        cells = []
        for (index, workspace) in shown.enumerated() {
            if index > 0 { at += Config.space(gap, index - 1) }
            let high = own("height", workspace.state)
            let wide = own("width", workspace.state)
            let across = (style.look.thickness - high) / 2
            cells.append(style.vertical ? NSRect(x: across, y: at, width: high, height: wide) : NSRect(x: at, y: across, width: wide, height: high))
            at += wide
        }
        total = shown.isEmpty ? 0 : at + style.edge("padding_outer", "end")
        labels.needsDisplay = true
        slide(animated: placed)
    }
    private func own(_ key: String, _ state: String) -> CGFloat { number(style.config.style(name, key, state)) ?? style.height }

    override func layout() {
        super.layout()
        labels.frame = bounds
        slide(animated: false)
    }

    /// The box or dot drawn for one workspace.
    private func shape(_ cell: NSRect, _ state: String) -> (box: NSRect, radius: CGFloat) {
        guard dots else { return (cell, min(style.number("radius", state), min(cell.width, cell.height) / 2)) }
        let size = min(cell.width, cell.height) * (state == "focused" ? 0.36 : state == "occupied" ? 0.3 : 0.2)
        let long = state == "focused" ? (style.vertical ? cell.height : cell.width) * 0.76 : size
        return (cell.centered(style.vertical ? NSSize(width: size, height: long) : NSSize(width: long, height: size)), size / 2)
    }
    private func slide(animated: Bool) {
        guard let index = shown.firstIndex(where: \.focused), cells.indices.contains(index) else {
            highlight.isHidden = true
            return
        }
        CATransaction.begin()
        defer {
            CATransaction.commit()
            placed = true
        }
        CATransaction.setDisableActions(!(animated && style.option("sliding", true)))
        CATransaction.setAnimationDuration(Double(style.config.num("bar", "animation")))
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        let (box, radius) = shape(cells[index], "focused")
        highlight.isHidden = false
        highlight.cornerRadius = radius
        highlight.frame = box
    }

    private func paint() {
        paintSeparators()
        let names: [Any] = style.option("labels", [])
        let labelled = style.option("label_on", "all")
        for (workspace, cell) in zip(shown, cells) {
            let state = workspace.state
            if !workspace.focused { paintBox(cell, state) }
            if dots || labelled == "none" || (labelled == "in use" && state == "empty") { continue }
            let label = names.indices.contains(workspace.number - 1) ? names[workspace.number - 1] as? String ?? workspace.name : workspace.name
            let text = NSAttributedString(
                string: label, attributes: [.font: style.config.font(name, state: state), .foregroundColor: style.color("foreground", state)])
            let spot = cell.centered(text.size()).origin
            let offset = style.number("offset")
            text.draw(at: NSPoint(x: spot.x + (style.vertical ? offset : 0), y: spot.y + (style.vertical ? 0 : offset)))
        }
    }
    private func paintBox(_ cell: NSRect, _ state: String) {
        let (box, radius) = shape(cell, state)
        if dots {
            style.color("foreground", state).setFill()
            NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
            return
        }
        let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        let edge = style.color("border", state)
        style.look.theme.color(style.text("background", state), style.number("background_opacity", state)).setFill()
        path.fill()
        if edge.alphaComponent > 0 {
            edge.setStroke()
            path.lineWidth = style.number("border_width", state)
            path.stroke()
        }
    }
    private func paintSeparators() {
        let color = style.paint(style.option("separator", "none"))
        guard color.alphaComponent > 0 else { return }
        color.setFill()
        for (before, after) in zip(cells, cells.dropFirst()) {
            let long = style.height * 0.45
            (style.vertical
                ? NSRect(x: before.midX - long / 2, y: (before.maxY + after.minY) / 2 - 0.5, width: long, height: 1)
                : NSRect(x: (before.maxX + after.minX) / 2 - 0.5, y: before.midY - long / 2, width: 1, height: long)).fill()
        }
    }

    override var spoken: String { shown.first(where: \.focused)?.name ?? "" }
    override var parts: [(name: String, box: NSRect, press: () -> Void)] {
        zip(shown, cells).map { workspace, cell in
            ("Workspace \(workspace.name), \(workspace.state)", cell, { [weak self] in self?.perform("workspace.\(workspace.number)") })
        }
    }
    override func mouseUp(with event: NSEvent) {
        let spot = convert(event.locationInWindow, from: nil)
        func distance(_ cell: NSRect) -> CGFloat { style.vertical ? abs(cell.midY - spot.y) : abs(cell.midX - spot.x) }
        if let nearest = zip(shown, cells).min(by: { distance($0.1) < distance($1.1) }) { perform("workspace.\(nearest.0.number)") }
    }

    /// Drawn above the highlight.
    private final class Labels: NSView {
        var paint: () -> Void = {}
        override var isFlipped: Bool { true }
        override func draw(_: NSRect) { paint() }
        override func hitTest(_: NSPoint) -> NSView? { nil }
    }
}

extension Workspace { fileprivate var state: String { focused ? "focused" : windows > 0 ? "occupied" : "empty" } }

extension NSRect {
    func centered(_ size: NSSize) -> NSRect { NSRect(x: midX - size.width / 2, y: midY - size.height / 2, width: size.width, height: size.height) }
}
