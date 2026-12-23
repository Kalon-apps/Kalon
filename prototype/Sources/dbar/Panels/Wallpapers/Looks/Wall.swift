import CoreGraphics

/// Plain rows of rounded tiles in the shape of the screen.
struct Wall: GridLook {
    static let name = "wall"
    let grid: TileGrid, grown: CGFloat = 1.1
    private let space: PickerSpace

    init(_ space: PickerSpace) {
        let height = max(96, min(170, space.size.height * 0.155)).rounded()
        let gap: CGFloat = 14
        let width = (height * space.ratio).rounded()
        self.space = space
        grid = TileGrid(space, tile: CGSize(width: width, height: height), pitch: CGSize(width: width + gap, height: height + gap))
    }
    func radius(_ size: CGSize) -> CGFloat { min(space.radius, size.height / 5) }
}
