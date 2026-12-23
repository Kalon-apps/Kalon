import CoreGraphics

/// Narrow slanted cards, the chosen one opened wide. The picture inside each stays upright and moves a little.
struct Slices: RowLook {
    static let name = "slices"
    let space: PickerSpace, side: Int, lean: CGFloat = 0.16
    private let height: CGFloat, wide: CGFloat, narrow: CGFloat, gap: CGFloat
    private var most: CGFloat { narrow * 0.35 }

    init(_ space: PickerSpace) {
        self.space = space
        height = space.height(0.5, 0.46, most: 640)
        gap = space.wish.gap
        wide = (height * space.ratio).rounded()
        narrow = (height * 0.23).rounded()
        side = space.wish.beside > 0 ? space.wish.beside : Int(((space.size.width - wide) / 2 / (narrow + gap)).rounded(.up))
    }
    var picture: CGSize { CGSize(width: wide + lean * height + 2 * most, height: height) }
    var step: CGFloat { narrow + gap }
    func radius(_: CGSize) -> CGFloat { min(space.radius, narrow / 5) }

    func place(_ tile: Int, chosen: Int, at: CGFloat) -> TilePlace {
        let steps = CGFloat(tile) - at
        let far = abs(steps)
        let open = max(0, 1 - far)
        // The first neighbour has half of the wide one between itself and the middle. After that all are equally narrow.
        let x = (steps < 0 ? -1 : 1) * (min(far, 1) * ((wide + narrow) / 2 + gap) + max(0, far - 1) * step)
        return TilePlace(
            middle: CGPoint(x: center.x + x, y: center.y), size: CGSize(width: narrow + (wide - narrow) * open, height: height),
            light: 1 - space.wish.dim * (1 - open), drift: drift(x, most), shown: shown(far), front: open)
    }
}
