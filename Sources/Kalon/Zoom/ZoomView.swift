import CoreGraphics

/// How the picture moves while the screen is larger.
enum ZoomFollow: String, CaseIterable { case pointer, edge, still }

/// Which part of the picture fills the screen.
/// The pointer moves over the glass as always: at the same speed, and to every edge. What is under it is a point of the picture, and that
/// is the point macOS and every app speak of. So there are two places here: `hand`, on the glass, and `content`, in the picture.
struct ZoomView: Equatable {
    /// All screens together, because macOS makes them larger as one.
    let screen: CGRect
    private(set) var factor: CGFloat = 1
    /// The middle of what is seen, as exact as it was wished for.
    private var wish: CGPoint

    init(screen: CGRect, factor: CGFloat = 1) {
        self.screen = screen
        self.factor = factor
        wish = CGPoint(x: screen.midX, y: screen.midY)
    }
    /// The middle of what is seen, as macOS has it: it knows only whole points, and never shows what is beside the screen.
    var centre: CGPoint { inside(CGPoint(x: wish.x.rounded(), y: wish.y.rounded())) }
    /// What to ask macOS for. It cuts off what is behind the comma and then moves the view inside, so at the far edge it needs the next number.
    var request: CGPoint {
        CGPoint(x: centre.x.rounded(centre.x > screen.midX ? .up : .down), y: centre.y.rounded(centre.y > screen.midY ? .up : .down))
    }

    func content(under hand: CGPoint) -> CGPoint {
        CGPoint(x: centre.x + (hand.x - screen.midX) / factor, y: centre.y + (hand.y - screen.midY) / factor)
    }
    func hand(over content: CGPoint) -> CGPoint {
        CGPoint(x: screen.midX + (content.x - centre.x) * factor, y: screen.midY + (content.y - centre.y) * factor)
    }

    /// Larger or smaller around the pointer: what is under it stays there.
    mutating func zoom(to new: CGFloat, hand: CGPoint) {
        let under = content(under: hand)
        factor = new
        wish = inside(CGPoint(x: under.x - (hand.x - screen.midX) / new, y: under.y - (hand.y - screen.midY) / new))
    }
    /// `push` is how far the pointer was moved, which counts also when the edge of the screen holds it.
    mutating func follow(_ how: ZoomFollow, hand: CGPoint, push: CGSize) {
        switch how {
        case .pointer: wish = CGPoint(x: hand.x - (hand.x - screen.midX) / factor, y: hand.y - (hand.y - screen.midY) / factor)
        case .edge:
            if hand.x >= screen.maxX - Self.edge && push.width > 0 || hand.x <= screen.minX + Self.edge && push.width < 0 { wish.x += push.width / factor }
            if hand.y >= screen.maxY - Self.edge && push.height > 0 || hand.y <= screen.minY + Self.edge && push.height < 0 { wish.y += push.height / factor }
        case .still: return
        }
        wish = inside(wish)
    }
    /// The pointer never gets quite to the edge.
    private static let edge: CGFloat = 3

    private func inside(_ point: CGPoint) -> CGPoint {
        let half = CGSize(width: screen.width / factor / 2, height: screen.height / factor / 2)
        return CGPoint(
            x: min(screen.maxX - half.width, max(screen.minX + half.width, point.x)), y: min(screen.maxY - half.height, max(screen.minY + half.height, point.y)))
    }
}
