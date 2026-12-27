import CoreGraphics

/// How large the picker is: the whole free screen, or a card in the middle of it with everything else left as it is.
struct PickerCard: Equatable {
    /// On the screen, counted from its lower left corner.
    let frame: CGRect
    /// The free part of the screen, for a card that is smaller than that.
    let whole: CGSize?
    var isWhole: Bool { whole == nil }

    /// `width` and `height` are percent of the screen, and `room` is what the bars leave free of it.
    init(width: CGFloat, height: CGFloat, screen: CGSize, room: CGRect) {
        let (width, height) = (max(10, min(100, width)), max(10, min(100, height)))
        guard width < 100 || height < 100 else {
            (frame, whole) = (room, nil)
            return
        }
        let free = room.insetBy(dx: 8, dy: 8)  // as far from the edges as the other panels
        func place(_ percent: CGFloat, _ all: CGFloat, _ from: CGFloat, _ to: CGFloat) -> (CGFloat, CGFloat) {
            let long = min((all * percent / 100).rounded(), to - from)
            return (max(from, min(to - long, ((all - long) / 2).rounded())), long)
        }
        let (x, wide) = place(width, screen.width, free.minX, free.maxX), (y, high) = place(height, screen.height, free.minY, free.maxY)
        (frame, whole) = (CGRect(x: x, y: y, width: wide, height: high), room.size)
    }
    init(frame: CGRect, whole: CGSize) { (self.frame, self.whole) = (frame, whole) }
    init(_ config: Config, screen: CGSize, room: CGRect) {
        self.init(width: config.num("picker", "width"), height: config.num("picker", "height"), screen: screen, room: room)
    }
}

/// What the pictures leave free around them, and how high the line of words is that stands in the lower part of it. 0 is no line at all.
struct PickerMargin {
    var above: CGFloat = PickerSpace.above, below: CGFloat = PickerSpace.below, side: CGFloat = PickerSpace.side, line: CGFloat = 32

    /// The whole screen has much to spare. A card has little, and where it is very low or narrow the pictures come before the words.
    init(_ size: CGSize, isWhole: Bool) {
        guard !isWhole else { return }
        let edge = max(5, min(20, min(size.width, size.height) * 0.06)).rounded()
        line = size.height < 150 || size.width < 130 ? 0 : size.height < 360 || size.width < 420 ? 22 : 32
        (above, side) = (edge, edge)
        below = line > 0 ? line + 2 * Self.gap(edge) : edge
    }
    /// Between the line and what is above and below it.
    static func gap(_ edge: CGFloat) -> CGFloat { max(6, (edge * 0.7).rounded()) }
    /// Where the line begins, from below.
    var foot: CGFloat { line > 0 ? ((below - line) / 2).rounded() : 6 }
}
