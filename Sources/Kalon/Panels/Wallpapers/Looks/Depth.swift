import CoreGraphics
import Foundation

/// The chosen card in front and the others further and further back at its sides. The proportions come from skwd-wall's depth view.
struct Depth: RowLook {
    static let name = "depth"
    let space: PickerSpace, side: Int, limit: Int?, lean: CGFloat = 0
    private let card: CGSize
    private static let away: CGFloat = 0.26
    private var most: CGFloat { card.width * 0.09 }

    init(_ space: PickerSpace) {
        self.space = space
        var (height, beside) = (space.height(0.52, 0.48, most: 620), space.wish.beside)
        if space.whole != nil {
            (height, beside) = space.height(across: 0.46, most: 4) { (Self.back($0) + 0.5 / (1 + Self.away * CGFloat($0))) * PickerSpace.even($1 * space.ratio) }
        }
        (side, limit) = (beside > 0 ? beside : 4, beside > 0 ? beside : nil)
        card = CGSize(width: PickerSpace.even(height * space.ratio), height: height)
    }
    /// How far from the middle a card stands, for one that is 1 wide. Each step back is a little shorter than the one before, as with things that stand in a row.
    private static func back(_ steps: CGFloat) -> CGFloat { log(1 + away * steps) / away * 0.62 }
    private static func back(_ steps: Int) -> CGFloat { back(CGFloat(steps)) }
    var picture: CGSize { CGSize(width: card.width + 2 * most, height: card.height) }
    var step: CGFloat { card.width * 0.5 }
    func radius(_ size: CGSize) -> CGFloat { min(space.radius, size.height / 6) }

    func place(_ tile: Int, chosen: Int, at: CGFloat) -> TilePlace {
        let steps = CGFloat(tile) - at
        let far = abs(steps), dim = space.wish.dim
        let x = (steps < 0 ? -1 : 1) * Self.back(far) * card.width
        return TilePlace(
            middle: CGPoint(x: center.x + x, y: center.y), size: card, scale: 1 / (1 + Self.away * far),
            light: max(min(0.22, 1 - dim), 1 - dim * (min(1, far) + max(0, far - 1) / 4)), drift: drift(x, most), shown: shown(far), front: -far)
    }
}
