import CoreGraphics

/// Plain rows of rounded tiles in the shape of the screen.
struct Wall: GridLook {
    static let name = "wall"
    let grid: TileGrid, space: PickerSpace, growth: CGFloat = 0.1

    init(_ space: PickerSpace) {
        self.space = space
        grid = TileGrid(space, height: max(96, min(170, (space.whole ?? space.size).height * 0.155)) * space.shrink) { height in
            let width = PickerSpace.even(height * space.ratio), gap = space.gap(height)
            return .init(tile: CGSize(width: width, height: height), pitch: CGSize(width: width + gap, height: height + gap), stagger: 0)
        }
    }
    func radius(_ size: CGSize) -> CGFloat { min(space.radius, size.height / 5) }
}
