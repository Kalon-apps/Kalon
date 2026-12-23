import CoreGraphics

/// Plain rows of rounded tiles in the shape of the screen.
struct Wall: GridLook {
    static let name = "wall"
    let grid: TileGrid, space: PickerSpace, growth: CGFloat = 0.1

    init(_ space: PickerSpace) {
        self.space = space
        let gap = space.wish.gap
        grid = TileGrid(space, height: max(96, min(170, space.size.height * 0.155))) { height in
            let width = (height * space.ratio).rounded()
            return .init(tile: CGSize(width: width, height: height), pitch: CGSize(width: width + gap, height: height + gap), stagger: 0)
        }
    }
    func radius(_ size: CGSize) -> CGFloat { min(space.radius, size.height / 5) }
}
