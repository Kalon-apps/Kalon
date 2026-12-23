import Foundation

/// Where each picture in the strip is. The chosen one is as wide as the screen's shape asks for, the others are cut narrower,
/// and halfway between two both are halfway. `at` is the picture in the middle, with a fraction while a finger moves the strip.
struct RowShape {
    let size: CGSize, wide: CGFloat, narrow: CGFloat, gap: CGFloat = 8
    /// How far a finger moves for one picture.
    var step: CGFloat { narrow + gap }

    /// `ratio` is that of the screen, width by height.
    init(size: CGSize, ratio: CGFloat) {
        self.size = size
        wide = (size.height * ratio).rounded()
        narrow = (size.height * ratio * 0.56).rounded()
    }
    func box(_ card: Int, at: Double) -> CGRect {
        let away = Double(card) - at
        let near = max(0, 1 - abs(away))
        let width = narrow + (wide - narrow) * near
        // The first neighbour has half of the large one between itself and the middle. After that all are equally wide.
        let middle = min(abs(away), 1) * ((wide + narrow) / 2 + gap) + max(0, abs(away) - 1) * step
        return CGRect(x: size.width / 2 + (away < 0 ? -middle : middle) - width / 2, y: 0, width: width, height: size.height)
    }
    /// Those in sight, and one more on each side.
    func near(_ card: Int, count: Int) -> Range<Int> {
        let side = Int((size.width / 2 / step).rounded(.up)) + 1
        return max(0, card - side)..<max(0, min(count, card + side + 1))
    }
    /// Where the strip comes to rest when the finger lets go at this speed, in points for each step of the screen.
    func rest(from at: Double, speed: Double, count: Int) -> Int { max(0, min(count - 1, Int((at + speed * 5 / step).rounded()))) }
}
