import AppKit

/// The hollow corners with which a bar curves into the edge of the screen. Over the whole edge they hang from its inner side
/// along the two sides of the screen; a shorter bar flares out beside itself along its edge. Only numbers and outlines, no windows.
///
/// Worked out as if the bar were above, with `u` running along it and `v` away from the screen edge, like the panels.
struct EdgeCurve {
    /// The size while "Rounded corners" is 0, so that the switch is seen to do something.
    static let usual: CGFloat = 12
    /// A floating bar does not touch the edge.
    static func isOn(_ config: Config) -> Bool { config.flag("bar", "curve_into_edge") && config.num("bar", "margin") == 0 }
    /// How round the corners of this bar are, which panels keep clear of.
    static func rounding(_ config: Config) -> CGFloat {
        let radius = config.num("bar", "radius")
        return radius == 0 && isOn(config) ? usual : radius
    }

    /// Where the drawing is on the screen: the bar and what hangs from it or stands beside it.
    let frame: CGRect
    let size: CGFloat
    /// How round the bar itself is. Only the inner corners of a shorter bar are, see `mask`.
    let rounded: CGFloat
    /// The sides of the screen that the inner corners and the wished ones are on.
    private let inner: String, wished: String
    /// The round corners of the bar, for a view that counts y one way or the other.
    func mask(flipped: Bool) -> CACornerMask {
        rounded == 0 ? [] : Theme.corners(inner, flipped: flipped).intersection(Theme.corners(wished, flipped: flipped))
    }
    /// The hollow corners on the screen, and their outline in `frame`, which never covers the bar.
    let pieces: [CGRect], fill: CGPath
    /// The bar and its corners in one, in `frame`.
    let whole: CGPath

    /// nil when there is nothing to curve. A corner that would lie on one of the bars in `beside`, or off the screen, is left out.
    init?(_ config: Config, bar: CGRect, screen: CGRect, beside: [CGRect] = []) {
        guard Self.isOn(config) else { return nil }
        let edge = config.str("bar", "position")
        let upright = edge == "left" || edge == "right"
        let long = upright ? bar.height : bar.width
        let thick = upright ? bar.width : bar.height
        let ends = config.num("bar", "margin_ends")
        let full = ends <= 0
        let radius = Self.rounding(config)
        let f = max(0, full ? min(radius, long / 2) : min(radius, thick / 2, ends))
        size = f
        rounded = full ? 0 : min(radius, thick / 2)

        inner = ["top": "bottom", "bottom": "top", "left": "right", "right": "left"][edge] ?? "bottom"
        wished = config.str("bar", "corners")

        let before = full ? 0 : f
        let depth = full ? thick + f : thick
        let width = long + 2 * before
        var frame =
            switch edge {
            case "bottom": CGRect(x: bar.minX - before, y: bar.minY, width: width, height: depth)
            case "left": CGRect(x: bar.minX, y: bar.minY - before, width: depth, height: width)
            case "right": CGRect(x: bar.maxX - depth, y: bar.minY - before, width: depth, height: width)
            default: CGRect(x: bar.minX - before, y: bar.maxY - depth, width: width, height: depth)
            }
        self.frame = frame
        let side = PanelShape.Side(edge: edge, canvas: frame.size)
        func p(_ u: CGFloat, _ v: CGFloat) -> CGPoint { side.point(u + before, v) }

        let fill = CGMutablePath()
        var pieces: [CGRect] = []
        // At each end: where the bar ends, and which way is along it.
        for (end, along) in [(CGFloat(0), CGFloat(1)), (long, -1)] where f > 0 {
            // The corner the quarter circle bends around, and its two ends.
            let corner = full ? (end, thick) : (end, 0)
            let one = full ? (end + along * f, thick) : (end - along * f, 0)
            let two = full ? (end, thick + f) : (end, f)
            let a = p(corner.0, corner.1)
            let b = p(one.0 + two.0 - corner.0, one.1 + two.1 - corner.1)
            let piece = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: f, height: f).offsetBy(dx: frame.minX, dy: frame.minY)
            let taken = beside.contains { !$0.intersection(piece).insetBy(dx: 0.5, dy: 0.5).isEmpty }
            guard !taken, screen.insetBy(dx: -0.5, dy: -0.5).contains(piece) else { continue }
            pieces.append(piece)
            func toward(_ from: (CGFloat, CGFloat)) -> CGPoint {
                p(from.0 + (corner.0 - from.0) * 0.5523, from.1 + (corner.1 - from.1) * 0.5523)
            }
            fill.move(to: p(corner.0, corner.1))
            fill.addLine(to: p(one.0, one.1))
            fill.addCurve(to: p(two.0, two.1), control1: toward(one), control2: toward(two))
            fill.closeSubpath()
        }
        self.pieces = pieces
        self.fill = fill

        // The bar as it is drawn: square, or round at its inner corners.
        let body = CGMutablePath()
        // The bar's inner corner at each end of `u`.
        let drawn = Theme.corners(inner, flipped: false).intersection(Theme.corners(wished, flipped: false))
        let radiusThere = rounded
        func round(_ end: String) -> CGFloat { drawn.isDisjoint(with: Theme.corners(end, flipped: false)) ? 0 : radiusThere }
        let low = round(upright ? "bottom" : "left")
        let high = round(upright ? "top" : "right")
        body.move(to: p(0, 0))
        body.addArc(tangent1End: p(0, thick), tangent2End: p(long, thick), radius: low)
        body.addArc(tangent1End: p(long, thick), tangent2End: p(long, 0), radius: high)
        body.addLine(to: p(long, 0))
        body.closeSubpath()
        whole = fill.isEmpty ? body : body.union(fill)
    }

    /// The line around it all, `width` thick and inside the outline, so it follows the curves and nothing runs across a joint.
    func line(_ width: CGFloat) -> CGPath {
        whole.copy(strokingWithWidth: 2 * width, lineCap: .butt, lineJoin: .miter, miterLimit: 4).intersection(whole)
    }
}
