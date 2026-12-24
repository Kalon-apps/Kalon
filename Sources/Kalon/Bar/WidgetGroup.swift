import AppKit

/// Widgets that sit together in one shared box, with their own spacing inside. A widget on its own is a group of one.
final class WidgetGroup: NSView {
    let name: String?, widgets: [Widget]
    private let look: Look, box = CALayer(), boxHeight: CGFloat, fold: String
    private var open = false, turn: Timer?, rules: [CALayer] = []

    init(_ name: String?, _ names: [String], _ look: Look) {
        let config = look.config
        self.name = name
        self.look = look
        fold = config.box(name, "fold") as? String ?? "never"
        boxHeight = number(config.box(name, "height")) ?? look.thickness - config.num("style", "inset") * 2
        widgets = names.map { WidgetKinds.find(config.type($0)).view(Style(name: $0, look: look)) }
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(box)
        box.zPosition = -1
        box.isHidden = name == nil && names.count == 1  // that widget draws its own box
        box.backgroundColor = look.theme.color(text("background"), (value("background_opacity") ?? 1) * config.through).cgColor
        box.cornerRadius = min(value("radius") ?? 0, boxHeight / 2)
        box.maskedCorners = Theme.corners(text("corners"), flipped: true)
        let edge = look.theme.color(text("border"))
        if edge.alphaComponent > 0 {
            box.borderColor = edge.cgColor
            box.borderWidth = value("border_width") ?? 1
        }
        alphaValue = name.flatMap { number(config.root.get(["group", $0, "opacity"])) } ?? 1
        for widget in widgets {
            addSubview(widget)
            widget.refresh()
        }
        if fold != "never" { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    private func value(_ key: String) -> CGFloat? { number(look.config.box(name, key)) }
    private func text(_ key: String) -> String { look.config.box(name, key) as? String ?? "none" }
    private func edge(_ key: String, _ side: String) -> CGFloat { Config.edge({ look.config.box(name, $0) }, key, side) }

    // MARK: folding
    override func mouseEntered(with event: NSEvent) { unfold(true, after: value("fold_delay") ?? 0.1) }
    override func mouseExited(with event: NSEvent) { unfold(false, after: 0.3) }
    private func unfold(_ on: Bool, after delay: Double) {
        guard fold != "never" else { return }
        turn?.invalidate()
        turn = .scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self, open != on else { return }
            open = on
            (window?.contentView as? Bar)?.place(animated: true)
        }
    }
    /// The widgets on show now: all of them, or only one while the group is folded.
    private var visible: [Widget] {
        if name != nil, look.config.box(name, "enabled") as? Bool == false { return [] }
        let shown = widgets.filter { $0.style.option("enabled", true) && $0.length > 0 && !$0.crowded }
        if fold == "never" || open { return shown }
        let first = fold == "last" ? shown.last : shown.first
        return shown.filter { $0 === first || $0.stays }
    }

    // MARK: layout
    /// The room this group takes, with the space around it. 0 when nothing shows.
    var size: CGFloat {
        let inner = plan().length
        return inner == 0 ? 0 : before + inner + after
    }
    var before: CGFloat { name == nil ? 0 : edge("margin", "before") }
    private var after: CGFloat { name == nil ? 0 : edge("margin", "after") }

    /// Where each visible widget starts, and the whole length.
    func plan() -> (starts: [(widget: Widget, at: CGFloat)], length: CGFloat) {
        let gap = name == nil ? nil : look.config.box(name, "gap")
        var at = edge("padding", "start")
        var starts: [(Widget, CGFloat)] = []
        for (index, widget) in visible.enumerated() {
            if index > 0 { at += Config.space(gap, index - 1) }
            at += widget.style.edge("margin", "before")
            starts.append((widget, at))
            at += widget.length + widget.style.edge("margin", "after")
        }
        return (starts, starts.isEmpty ? 0 : at + edge("padding", "end"))
    }
    func arrange(animated: Bool) {
        let plan = plan()
        let spare = (look.thickness - boxHeight) / 2
        let long = look.along(0, plan.length)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Double(look.config.num("bar", "animation")))
        box.frame = look.vertical ? long.insetBy(dx: spare, dy: 0) : long.insetBy(dx: 0, dy: spare)
        drawRules(plan.starts)
        CATransaction.commit()
        let shown = Set(plan.starts.map { ObjectIdentifier($0.widget) })
        for widget in widgets { widget.isHidden = !shown.contains(ObjectIdentifier(widget)) }
        for (widget, at) in plan.starts { widget.move(to: look.along(at, widget.length), animated: animated) }
    }
    var boxSize: CGSize { box.bounds.size }
    /// The box takes its new length from the one it had. A new one comes in softly.
    func grow(from old: CGSize?, _ seconds: Double) {
        guard let old else {
            box.add(Bar.move("opacity", from: 0, seconds), forKey: "arrive")
            return
        }
        guard old != box.bounds.size else { return }
        let spot = CGPoint(x: box.position.x + (old.width - box.bounds.width) / 2, y: box.position.y + (old.height - box.bounds.height) / 2)
        box.add(Bar.move("bounds.size", from: old, seconds), forKey: "size")
        box.add(Bar.move("position", from: spot, seconds), forKey: "place")
    }
    /// Thin lines between the widgets.
    private func drawRules(_ starts: [(widget: Widget, at: CGFloat)]) {
        let color = look.theme.color(text("separator"))
        let wanted = color.alphaComponent > 0 ? max(0, starts.count - 1) : 0
        while rules.count > wanted { rules.removeLast().removeFromSuperlayer() }
        while rules.count < wanted {
            let rule = CALayer()
            rule.backgroundColor = color.cgColor
            layer?.addSublayer(rule)
            rules.append(rule)
        }
        for (rule, pair) in zip(rules, zip(starts, starts.dropFirst())) {
            let at = (pair.0.at + pair.0.widget.length + pair.1.at) / 2
            let long = boxHeight * 0.5
            let side = (look.thickness - long) / 2
            rule.frame = look.vertical ? NSRect(x: side, y: at - 0.5, width: long, height: 1) : NSRect(x: at - 0.5, y: side, width: 1, height: long)
        }
    }
}

extension Look {
    /// A piece of the bar, from `at` and `length` long, whichever way the bar runs.
    func along(_ at: CGFloat, _ length: CGFloat) -> NSRect {
        vertical ? NSRect(x: 0, y: at, width: thickness, height: length) : NSRect(x: at, y: 0, width: length, height: thickness)
    }
}
extension NSView {
    /// Something that was not on show yet appears in its place instead of flying in from the corner.
    func move(to new: NSRect, animated: Bool) {
        guard frame != new else { return }
        (animated && frame.width > 0 && frame.height > 0 ? animator() : self).frame = new
    }
}
