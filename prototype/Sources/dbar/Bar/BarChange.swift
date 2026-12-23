import AppKit

/// What lets a changed bar go on from the one before it: everything slides from where it was, what is new comes in softly,
/// and what is gone fades. The layers are moved, not the views, so a click already counts where things are going.
extension Bar {
    struct Spots { var widgets: [String: CGPoint] = [:], boxes: [String: (at: CGPoint, size: CGSize)] = [:] }

    /// Where everything is seen this moment, also in the middle of a movement.
    var spots: Spots {
        var all = Spots()
        for group in groups where !group.isHidden {
            let way = way(group)
            if let name = group.name { all.boxes[name] = (home(group) + way, group.boxSize) }
            for widget in group.widgets where !widget.isHidden { all.widgets[widget.name] = home(widget) + way + self.way(widget) }
        }
        return all
    }
    func goOn(from old: Bar, _ before: Spots) {
        let seconds = Double(look.config.num("bar", "animation"))
        guard seconds > 0, !Motion.still else { return }
        for group in groups where !group.isHidden {
            var carried = CGPoint.zero
            if let name = group.name {
                if let last = before.boxes[name] {
                    carried = last.at - home(group)
                    slide(group, from: carried, seconds)
                    group.grow(from: last.size, seconds)
                } else {
                    group.grow(from: nil, seconds)
                }
            }
            for widget in group.widgets where !widget.isHidden {
                if let last = before.widgets[widget.name] {
                    slide(widget, from: last - home(widget) - carried, seconds)
                } else if let layer = widget.layer {
                    layer.add(Self.move("opacity", from: 0, seconds), forKey: "arrive")
                }
            }
        }
        let here = Set(widgets.filter { !$0.isHidden }.map(\.name))
        for widget in old.widgets where !widget.isHidden && !here.contains(widget.name) { fade(widget, in: old, seconds) }
    }
    private func fade(_ widget: Widget, in old: Bar, _ seconds: Double) {
        let box = widget.convert(widget.bounds, to: old)
        widget.removeFromSuperview()
        widget.frame = box
        addSubview(widget)
        NSAnimationContext.runAnimationGroup({
            $0.duration = seconds
            widget.animator().alphaValue = 0
        }) { widget.removeFromSuperview() }
    }

    /// Where it belongs, in this bar.
    private func home(_ view: NSView) -> CGPoint { view.convert(.zero, to: self) }
    /// How far it still is from there. Everything here counts from the top, layers too.
    private func way(_ view: NSView) -> CGPoint {
        guard let layer = view.layer, let now = layer.presentation()?.position else { return .zero }
        return now - layer.position
    }
    private func slide(_ view: NSView, from way: CGPoint, _ seconds: Double) {
        guard abs(way.x) + abs(way.y) > 0.5 else { return }
        let move = Self.move("position", from: way, seconds)
        move.isAdditive = true
        move.toValue = CGPoint.zero
        view.layer?.add(move, forKey: "slide")
    }
    static func move(_ key: String, from: Any, _ seconds: Double) -> CABasicAnimation {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = from
        move.duration = seconds
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return move
    }
}

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
}
