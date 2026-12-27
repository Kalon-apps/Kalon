import AppKit

/// The outline of a panel. It is worked out as if the bar were above, with `u` running along the bar and `v` away from it,
/// and then turned towards the edge the bar is really on.
struct PanelShape: Equatable {
    /// From where to where along the bar, and how far it reaches from the bar.
    var start: CGFloat, end: CGFloat, depth: CGFloat
    /// Rounding of the far corners, and of the hollow ones where it flows into the bar. Without a hollow it floats at `lift`.
    var radius: CGFloat, hollow: CGFloat, lift: CGFloat = 0
    /// How much of the bar's own edge it covers, so no line is left between them.
    var overlap: CGFloat = 0

    /// Pulled back into the bar.
    var folded: PanelShape {
        var shape = self
        if hollow > 0 { shape.depth = 0 } else { shape.lift = lift - 14 }
        return shape
    }
    /// Always the same number of pieces in the same order, so one outline can turn into another.
    func outline(on side: Side) -> CGPath {
        let path = CGMutablePath()
        let r = min(radius, depth / 2, (end - start) / 2)
        let h = min(hollow, depth / 2)
        let near = hollow > 0 ? overlap : lift
        let far = near + depth
        func p(_ u: CGFloat, _ v: CGFloat) -> CGPoint { side.point(u, v) }
        if hollow > 0 {
            path.move(to: p(start - h, 0))
            path.addLine(to: p(start - h, near))
            bend(path, p(start - h, near), p(start, near), p(start, near + h))
        } else {
            path.move(to: p(start + r, near))
            path.addLine(to: p(start + r, near))
            bend(path, p(start + r, near), p(start, near), p(start, near + r))
        }
        foot(path, r, far, p)
        if hollow > 0 {
            path.addLine(to: p(end, near + h))
            bend(path, p(end, near + h), p(end, near), p(end + h, near))
            path.addLine(to: p(end + h, 0))
        } else {
            path.addLine(to: p(end, near + r))
            bend(path, p(end, near + r), p(end, near), p(end - r, near))
            path.addLine(to: p(end - r, near))
        }
        path.closeSubpath()
        return path
    }
    /// The line around it, `width` thick and inside the outline. Open towards the bar, whose own line it continues.
    func rim(on side: Side, width: CGFloat) -> CGPath {
        let half = width / 2
        guard hollow > 0 else {
            return PanelShape(start: start + half, end: end - half, depth: max(0, depth - width), radius: max(0, radius - half), hollow: 0, lift: lift + half)
                .outline(on: side)
        }
        let path = CGMutablePath()
        let r = max(0, min(radius, depth / 2, (end - start) / 2) - half)
        let h = min(hollow, depth / 2) + half
        let near = overlap - half
        let left = start + half
        let right = end - half
        func p(_ u: CGFloat, _ v: CGFloat) -> CGPoint { side.point(u, v) }
        path.move(to: p(left - h, near))
        bend(path, p(left - h, near), p(left, near), p(left, near + h))
        PanelShape(start: left, end: right, depth: depth, radius: r, hollow: h).foot(path, r, max(near + h, overlap + depth - half), p)
        path.addLine(to: p(right, near + h))
        bend(path, p(right, near + h), p(right, near), p(right + h, near))
        return path
    }
    private func foot(_ path: CGMutablePath, _ r: CGFloat, _ far: CGFloat, _ p: (CGFloat, CGFloat) -> CGPoint) {
        path.addLine(to: p(start, far - r))
        bend(path, p(start, far - r), p(start, far), p(start + r, far))
        path.addLine(to: p(end - r, far))
        bend(path, p(end - r, far), p(end, far), p(end, far - r))
    }
    /// A quarter of a circle from one point to another, around a corner.
    private func bend(_ path: CGMutablePath, _ from: CGPoint, _ corner: CGPoint, _ to: CGPoint) {
        func toward(_ a: CGPoint) -> CGPoint { CGPoint(x: a.x + (corner.x - a.x) * 0.5523, y: a.y + (corner.y - a.y) * 0.5523) }
        path.addCurve(to: to, control1: toward(from), control2: toward(to))
    }

    /// Where the bar is, on a canvas that begins at the bar. y runs upwards.
    struct Side: Equatable {
        let edge: String, canvas: CGSize
        var vertical: Bool { edge == "left" || edge == "right" }
        func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            switch edge {
            case "bottom": CGPoint(x: u, y: v)
            case "left": CGPoint(x: v, y: u)
            case "right": CGPoint(x: canvas.width - v, y: u)
            default: CGPoint(x: u, y: canvas.height - v)
            }
        }
        func box(_ u: ClosedRange<CGFloat>, _ v: ClosedRange<CGFloat>) -> CGRect {
            let a = point(u.lowerBound, v.lowerBound)
            let b = point(u.upperBound, v.upperBound)
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
        /// Along the bar and away from it.
        func turn(_ size: CGSize) -> (along: CGFloat, away: CGFloat) { vertical ? (size.height, size.width) : (size.width, size.height) }
    }
    /// The box the content is in.
    func box(on side: Side) -> CGRect {
        let near = hollow > 0 ? overlap : lift
        return side.box(start...max(start, end), near...(near + depth))
    }
}

/// How panels look: like a part of the bar, or as a card of their own beside it.
struct PanelLook {
    let attached: Bool, fill: NSColor, line: NSColor, lineWidth: CGFloat
    var blur: Bool
    let shadow: Bool, radius: CGFloat, distance: CGFloat, opacity: CGFloat
    /// Where along the bar its own round corners end.
    let barRadius: CGFloat

    /// Only a bar with a surface of its own can grow a panel.
    static func attaches(_ config: Config, _ theme: Theme) -> Bool {
        let bar = theme.color(config.str("bar", "background"), config.num("bar", "background_opacity")).alphaComponent
        return config.flag("panel", "attached") && (bar >= 0.5 || config.flag("bar", "blur"))
    }
    init(_ config: Config, _ theme: Theme) {
        attached = Self.attaches(config, theme)
        let from = attached ? "bar" : "panel"
        fill = theme.color(config.str(from, "background"), config.num(from, "background_opacity"))
        line = theme.color(config.str(from, "border"))
        lineWidth = line.alphaComponent > 0 ? config.num(from, "border_width") : 0
        blur = config.flag(from, "blur")
        shadow = theme.shadow("panel", config) && (!attached || fill.alphaComponent > 0.8)
        radius = config.num("panel", "radius")
        distance = config.num("panel", "distance")
        opacity = attached ? config.num("bar", "opacity") : 1
        barRadius = EdgeCurve.rounding(config)
    }

    /// Where a panel of this size goes: at the widget that asked, but never past the ends of the bar or the screen,
    /// and beside the bars at the edges next to this one when there is room. Another bar at the same edge, farther in, is not covered:
    /// the panel begins behind it.
    func shape(_ size: CGSize, anchor: CGRect, bar: CGRect, canvas: CGRect, side: PanelShape.Side, clearOf others: [Standing] = []) -> PanelShape {
        let usual = shape(size, anchor: anchor, bar: bar, canvas: canvas, side: side, clearOf: others, past: 0)
        let box = usual.box(on: side).offsetBy(dx: canvas.minX, dy: canvas.minY)
        let past = others.filter { other in
            let frame = other.frame
            let beside = side.vertical ? frame.minY < box.maxY && frame.maxY > box.minY : frame.minX < box.maxX && frame.maxX > box.minX
            return other.edge == side.edge && beside && canvas.intersects(frame)
        }.map { BarPlaces.reach($0.frame, side.edge, canvas) }.max() ?? 0
        return past > 0 ? shape(size, anchor: anchor, bar: bar, canvas: canvas, side: side, clearOf: others, past: past) : usual
    }
    private func shape(_ size: CGSize, anchor: CGRect, bar: CGRect, canvas: CGRect, side: PanelShape.Side, clearOf others: [Standing], past: CGFloat) -> PanelShape {
        let (along, away) = side.turn(size)
        let middle = side.vertical ? anchor.midY - canvas.minY : anchor.midX - canvas.minX
        let from = side.vertical ? bar.minY - canvas.minY : bar.minX - canvas.minX
        let to = side.vertical ? bar.maxY - canvas.minY : bar.maxX - canvas.minX
        // The notch is no bar: too short to grow a panel out of. Nor can it grow through another bar.
        let joined = attached && past == 0 && to - from >= along + 2 * (radius + barRadius)
        var room = joined ? from + barRadius + radius...to - barRadius - radius : 8...max(8, (side.vertical ? canvas.height : canvas.width) - 8)
        let free = Standing.free(canvas, notch: 0, others.filter { ["left", "right"].contains($0.edge) != side.vertical })
        let space = joined ? radius : 8
        let least = max(room.lowerBound, (side.vertical ? free.minY - canvas.minY : free.minX - canvas.minX) + space)
        let most = min(room.upperBound, (side.vertical ? free.maxY - canvas.minY : free.maxX - canvas.minX) - space)
        if most - least >= along { room = least...most }
        let start = max(room.lowerBound, min(middle - along / 2, room.upperBound - along)).rounded()
        return PanelShape(
            start: start, end: start + along, depth: away, radius: radius, hollow: joined ? max(1, radius) : 0, lift: joined ? 0 : past + distance + lineWidth,
            overlap: joined ? lineWidth : 0)
    }
}
