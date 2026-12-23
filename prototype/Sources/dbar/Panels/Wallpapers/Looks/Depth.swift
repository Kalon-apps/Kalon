import CoreGraphics
import Foundation

/// The chosen card in front and the others further and further back at its sides. The proportions come from skwd-wall's depth view.
struct Depth: RowLook {
    static let name = "depth"
    let space: PickerSpace, side = 4, lean: CGFloat = 0
    private let card: CGSize, away: CGFloat = 0.26
    private var most: CGFloat { card.width * 0.09 }

    init(_ space: PickerSpace) {
        self.space = space
        let height = min(space.size.height * 0.52, space.size.width * 0.48 / space.ratio, 620).rounded()
        card = CGSize(width: (height * space.ratio).rounded(), height: height)
    }
    var picture: CGSize { CGSize(width: card.width + 2 * most, height: card.height) }
    var step: CGFloat { card.width * 0.5 }
    func radius(_: CGSize) -> CGFloat { space.radius }

    func place(_ tile: Int, chosen: Int, at: CGFloat) -> TilePlace {
        let steps = CGFloat(tile) - at
        let far = abs(steps)
        // Each step back is a little shorter than the one before, as with things that stand in a row.
        let x = (steps < 0 ? -1 : 1) * log(1 + away * far) / away * card.width * 0.62
        return TilePlace(
            middle: CGPoint(x: center.x + x, y: center.y), size: card, scale: 1 / (1 + away * far),
            light: max(0.22, 1 - 0.42 * min(1, far) - 0.1 * max(0, far - 1)),
            drift: drift(x, most), front: -far)
    }
}
