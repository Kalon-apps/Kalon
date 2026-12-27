import CoreGraphics

/// Six-sided tiles, every second row moved by half a tile.
struct Honeycomb: GridLook {
    static let name = "honeycomb"
    let grid: TileGrid, space: PickerSpace, growth: CGFloat = 0.18

    init(_ space: PickerSpace) {
        self.space = space
        grid = TileGrid(space, height: max(130, min(230, (space.whole ?? space.size).height * 0.215)) * space.shrink) { height in
            let width = PickerSpace.even(height * 3.0.squareRoot() / 2), gap = space.gap(height)
            return .init(
                tile: CGSize(width: width, height: height), pitch: CGSize(width: width + gap, height: height * 0.75 + gap * 3.0.squareRoot() / 2),
                stagger: (width + gap) / 2)
        }
    }
    func radius(_ size: CGSize) -> CGFloat { min(9, space.radius, size.height / 8) }
    func outline(_ size: CGSize) -> CGPath {
        let (x, y) = (size.width / 2, size.height / 2)
        let corners = [(0, y), (x, y / 2), (x, -y / 2), (0, -y), (-x, -y / 2), (-x, y / 2)].map { CGPoint(x: $0.0, y: $0.1) }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -x / 2, y: y * 0.75))  // in the middle of a side
        for (index, corner) in corners.enumerated() { path.addArc(tangent1End: corner, tangent2End: corners[(index + 1) % 6], radius: radius(size)) }
        path.closeSubpath()
        return path
    }
}
