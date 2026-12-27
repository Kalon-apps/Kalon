import CoreGraphics

/// Where the pictures are: on the whole free screen, or in a part in the middle of it. What is behind them covers the screen either way.
struct PickerArea: Equatable {
    /// On the screen, counted from its lower left corner.
    let frame: CGRect
    /// The free part of the screen, when the pictures get less than that.
    let whole: CGSize?
    var isWhole: Bool { whole == nil }

    /// `width` and `height` are percent of the screen, and `room` is what the bars leave free of it.
    init(width: CGFloat, height: CGFloat, screen: CGSize, room: CGRect) {
        let (width, height) = (max(10, min(100, width)), max(10, min(100, height)))
        guard width < 100 || height < 100 else {
            (frame, whole) = (room, nil)
            return
        }
        // As far from the edges as the panels, and above the line of words.
        let free = CGRect(x: room.minX + 8, y: room.minY + PickerSpace.words, width: room.width - 16, height: room.height - PickerSpace.words - 8)
        func place(_ percent: CGFloat, _ all: CGFloat, _ from: CGFloat, _ to: CGFloat) -> (CGFloat, CGFloat) {
            let long = min((all * percent / 100).rounded(), to - from)
            return (max(from, min(to - long, ((all - long) / 2).rounded())), long)
        }
        let (x, wide) = place(width, screen.width, free.minX, free.maxX), (y, high) = place(height, screen.height, free.minY, free.maxY)
        (frame, whole) = (CGRect(x: x, y: y, width: wide, height: high), room.size)
    }
    init(_ config: Config, screen: CGSize, room: CGRect) {
        self.init(width: config.num("picker", "width"), height: config.num("picker", "height"), screen: screen, room: room)
    }
}

/// What the pictures leave free around them. The chosen one grows into it.
struct PickerMargin {
    var above: CGFloat = PickerSpace.above, below: CGFloat = PickerSpace.below, side: CGFloat = PickerSpace.side

    /// The whole screen has much to spare, and the line of words below. A part of it has little, and the line is not in it.
    init(_ size: CGSize, isWhole: Bool) {
        guard !isWhole else { return }
        let edge = max(5, min(20, min(size.width, size.height) * 0.06)).rounded()
        (above, below, side) = (edge, edge, edge)
    }
}
