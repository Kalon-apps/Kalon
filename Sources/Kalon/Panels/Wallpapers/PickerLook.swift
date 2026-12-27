import CoreGraphics
import Foundation

/// A way to lay out the small wallpapers: where each is, what shape it has and how it moves. Everything else exists once, for all of them.
/// To add one, write a file in Looks and add it to `PickerLooks.all`, and its name to the setting `picker.look`.
///
/// `at` is how far a person has moved through them. What it counts is up to the look. y runs upwards.
protocol PickerLook {
    static var name: String { get }
    init(_ space: PickerSpace)
    /// The size of the picture in a tile. Where it is larger than the tile, it can move inside.
    var picture: CGSize { get }
    func place(_ tile: Int, chosen: Int, at: CGFloat) -> TilePlace
    /// How round the corners of a tile of this size are.
    func radius(_ size: CGSize) -> CGFloat
    /// The edge of a tile of this size, around zero: a rounded box, unless the look says otherwise.
    func outline(_ size: CGSize) -> CGPath
    /// How far the top of a tile leans to the right, as a part of its height.
    var lean: CGFloat { get }
    /// The picture moves inside its tile, so the tile cuts it all the time. Otherwise it is cut to its shape once.
    var drifts: Bool { get }

    /// Those in sight, and some around them.
    func near(_ at: CGFloat) -> Range<Int>
    /// How far one can move.
    var ends: ClosedRange<CGFloat> { get }
    /// Where to move so that this one can be seen well.
    func at(showing chosen: Int, from at: CGFloat) -> CGFloat
    /// How far a finger moves for 1.
    var step: CGFloat { get }
    /// How far one step of a mouse wheel goes.
    var notch: CGFloat { get }
    /// Where it comes to rest when a finger let go here.
    func rest(_ at: CGFloat) -> CGFloat
    /// The small mark at the side that says there is more, and which part of it this is. nil where the pictures say so themselves.
    func mark(_ at: CGFloat) -> CGRect?
    /// The one in the middle is always the chosen one, so the pointer does not choose: everything would run away from it.
    var middleIsChosen: Bool { get }
}

extension PickerLook {
    var notch: CGFloat { 1 }
    func rest(_ at: CGFloat) -> CGFloat { at }
    func mark(_: CGFloat) -> CGRect? { nil }
    func outline(_ size: CGSize) -> CGPath {
        let box = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        return CGPath(roundedRect: box, cornerWidth: radius(size), cornerHeight: radius(size), transform: nil)
    }
}

enum PickerLooks {
    static let all: [any PickerLook.Type] = [Honeycomb.self, Depth.self, Slices.self, Wall.self]
    static func find(_ name: String) -> any PickerLook.Type { all.first { $0.name == name } ?? all[0] }
    static func after(_ name: String) -> any PickerLook.Type {
        let place = all.firstIndex { $0.name == find(name).name } ?? 0
        return all[(place + 1) % all.count]
    }
}

/// What a look has to work with: the part of the screen that is free, how many pictures there are, and the shape of the screen, width by height.
struct PickerSpace {
    let size: CGSize, count: Int, ratio: CGFloat, radius: CGFloat
    var wish = PickerWish()
    /// The free part of the screen, when the pictures get only a part of it.
    var whole: CGSize?
    /// What the tiles leave free above and below on a whole screen, the lower one for the line of words, and at both sides.
    static let above: CGFloat = 28, below: CGFloat = 68, side: CGFloat = 40
    /// How far the line of words reaches up from below, with a little space above it.
    static let words: CGFloat = 60
    var margin: PickerMargin { PickerMargin(size, isWhole: whole == nil) }
    /// How high tiles can be.
    var high: CGFloat { size.height - margin.above - margin.below }
    /// The height of one large card: so much of the free height and width, times what a person wishes, while it fits.
    func height(_ part: CGFloat, _ across: CGFloat, most: CGFloat) -> CGFloat {
        min(min(size.height * part, size.width * across / ratio, most) * wish.size, high, size.width * 0.8 / ratio).rounded()
    }
    /// The same in a part of the screen, and how many stand beside it: as many as a person wants, or else as many as fit, and always wholly.
    /// `reach` is how far the last of so many goes from the middle, when the large one is that high.
    func height(across: CGFloat, most: Int, _ reach: (Int, CGFloat) -> CGFloat) -> (height: CGFloat, beside: Int) {
        let half = size.width / 2 - margin.side, least = max(1, wish.beside)
        var height = min(min(high * 0.9, size.width * across / ratio) * wish.size, high)
        while height > 2, reach(least, height) > half { height -= Self.step(height) }
        return (height, wish.beside > 0 ? least : (1...most).last { reach($0, height) <= half } ?? 1)
    }
    /// Pictures in a part of the screen are a little closer to each other, and never further apart than they are high.
    func gap(_ height: CGFloat) -> CGFloat { min(wish.gap * shrink.squareRoot(), height) }
    /// How much smaller than usual the pictures in a part of the screen are when nobody says how many there should be. In a fifth of the screen in both
    /// directions they are a third as large: there are fewer of them, but not only one or two.
    var shrink: CGFloat { whole.map { pow(size.width * size.height / ($0.width * $0.height), 0.35) } ?? 1 }

    /// Sizes go in whole points, and small ones in finer steps, or they would lose their shape.
    static func step(_ height: CGFloat) -> CGFloat { height > 48 ? 1 : height > 24 ? 0.5 : 0.25 }
    static func even(_ length: CGFloat) -> CGFloat { length > 48 ? length.rounded() : (length * 4).rounded() / 4 }
}

/// What a person set about the tiles. 0 rows, columns or neighbours leaves that to the look.
struct PickerWish: Equatable {
    /// 1 is the normal size.
    var size: CGFloat = 1, gap: CGFloat = 8, rows = 0, columns = 0, beside = 0
    /// How much darker the others are than the chosen one, up to 1.
    var dim: CGFloat = 0.45
}
extension PickerWish {
    init(_ config: Config) {
        func number(_ key: String) -> CGFloat { config.num("picker", key) }
        self.init(
            size: max(0.3, min(3, number("tile_size") / 100)), gap: number("tile_gap"), rows: Int(number("rows")), columns: Int(number("columns")), beside: Int(number("beside")),
            dim: number("dim"))
    }
}

struct TilePlace: Equatable {
    var middle: CGPoint, size: CGSize, scale: CGFloat = 1
    /// How bright it is, and how far its picture has moved to the right inside it.
    var light: CGFloat = 1, drift: CGFloat = 0
    /// 0 when it is not to be seen at all.
    var shown: CGFloat = 1
    /// The one with more lies on top.
    var front: CGFloat = 0
}

enum Way { case left, right, up, down }

// MARK: rows and columns
/// Tiles in rows from top to bottom, which scroll when there are more than fit. Every second row may be moved to the side.
struct TileGrid {
    /// `pitch` is from the middle of one to the middle of the next.
    struct Cell { let tile: CGSize, pitch: CGSize, stagger: CGFloat }
    let tile: CGSize, pitch: CGSize, columns: Int, ends: ClosedRange<CGFloat>
    private let space: PickerSpace, stagger: CGFloat, top: CGFloat, left: CGFloat, rows: Int
    /// How many rows are in sight, where only whole ones are: in a part of the screen, and when a person asked for a number of rows. Otherwise halves show that there is more.
    private let whole: Int?

    /// `height` is that of a tile when a person wishes nothing else, and `cell` says what belongs to a tile of some height.
    init(_ space: PickerSpace, height: CGFloat, _ cell: (CGFloat) -> Cell) {
        self.space = space
        let wish = space.wish, high = space.high, wide = space.size.width - 2 * space.margin.side, across = min(wish.columns, space.count)
        func fit(_ long: CGFloat, _ one: CGFloat, _ pitch: CGFloat) -> Int { Int((long - one) / pitch + 1.000001) }
        func rows(_ cell: Cell) -> Int { fit(high, cell.tile.height, cell.pitch.height) }
        func aside(_ cell: Cell) -> CGFloat { wish.rows == 1 ? 0 : cell.stagger }  // a row alone stands in the middle
        func columns(_ cell: Cell) -> Int { fit(wide - aside(cell), cell.tile.width, cell.pitch.width) }
        // Rows fill the height. Whatever does not fit makes the tiles smaller.
        var height = min(high, wish.rows > 0 ? high : height * wish.size).rounded(.down), new = cell(height)
        while height > 1, rows(new) < max(1, wish.rows) || columns(new) < max(1, across) || new.tile.width + aside(new) > wide {
            height -= PickerSpace.step(height)
            new = cell(height)
        }
        (tile, pitch) = (new.tile, new.pitch)
        let some = max(1, rows(new)), fit = wish.rows > 0 ? min(some, wish.rows) : some, most = max(1, columns(new)), count = space.count
        // As wide as it is high while everything fits, and only wider than that when there are more.
        let good = min(most, max(1, Int(Double(count).squareRoot().rounded(.up)), (count + fit - 1) / fit))
        self.columns = across > 0 ? min(across, most) : good
        self.rows = (count + self.columns - 1) / self.columns
        whole = wish.rows > 0 || space.whole != nil ? min(fit, max(1, self.rows)) : nil
        let seen = whole ?? self.rows, all = CGFloat(max(0, seen - 1)) * pitch.height + tile.height
        stagger = seen > 1 ? new.stagger : 0
        ends = 0...(whole == nil ? max(0, all - high) : CGFloat(max(0, self.rows - seen)) * pitch.height)
        top = space.size.height - space.margin.above - max(0, high - all) / 2 - tile.height / 2
        left = (space.size.width - CGFloat(self.columns - 1) * pitch.width - stagger) / 2
    }
    func middle(_ tile: Int, at: CGFloat) -> CGPoint {
        let (row, column) = (tile / columns, tile % columns)
        return CGPoint(x: left + CGFloat(column) * pitch.width + (row % 2 == 1 ? stagger : 0), y: top - CGFloat(row) * pitch.height + at)
    }
    /// A row that is no longer one of the whole ones in sight goes away on its way out, instead of being cut by the edge.
    func shown(_ tile: Int, at: CGFloat) -> CGFloat {
        guard let whole else { return 1 }
        let row = CGFloat(tile / columns) - at / pitch.height, out = max(-row, row - CGFloat(whole - 1))
        return out < 0.001 ? 1 : max(0, 1 - 2 * out)
    }
    /// The rows in sight and one more on each side.
    func near(_ at: CGFloat) -> Range<Int> {
        let count = space.count
        let first = whole != nil ? Int((at / pitch.height).rounded(.down)) - 1 : Int(((top + at - space.size.height - tile.height / 2) / pitch.height).rounded(.up)) - 1
        let last = whole.map { Int((at / pitch.height).rounded(.up)) + $0 } ?? Int(((top + at + tile.height / 2) / pitch.height).rounded(.down)) + 1
        let from = max(0, min(first, rows)) * columns
        return min(from, count)..<max(min(from, count), min(count, (max(0, last) + 1) * columns))
    }
    private func inside(_ at: CGFloat) -> CGFloat { max(ends.lowerBound, min(ends.upperBound, at)) }
    /// Its row, and where halves show, half of the next one, so one sees that there is more.
    func at(showing tile: Int, from at: CGFloat) -> CGFloat {
        if let whole {
            let row = CGFloat(tile / columns)
            return inside(max(row - CGFloat(whole - 1), min(row, (at / pitch.height).rounded())) * pitch.height)
        }
        let row = CGFloat(tile / columns) * pitch.height, high = space.high
        let half = min(pitch.height / 2, max(0, high - self.tile.height))
        return inside(max(row + self.tile.height + half - high, min(at, row - half)))
    }
    var notch: CGFloat { whole == nil ? 40 : max(40, pitch.height) }
    func rest(_ at: CGFloat) -> CGFloat { whole == nil ? at : inside((at / pitch.height).rounded() * pitch.height) }
    func mark(_ at: CGFloat) -> CGRect? {
        guard let whole, rows > whole else { return nil }
        let long = CGFloat(whole - 1) * pitch.height + tile.height, high = max(12, long * CGFloat(whole) / CGFloat(rows))
        let y = top + tile.height / 2 - high - (long - high) * max(0, min(1, at / ends.upperBound))
        return CGRect(x: space.size.width - space.margin.side / 2 - 1.5, y: y, width: 3, height: high)
    }
}
/// A look whose tiles stay where they are, and the chosen one grows.
protocol GridLook: PickerLook {
    var grid: TileGrid { get }
    var space: PickerSpace { get }
    /// How much larger the chosen one is, where there is room for that.
    var growth: CGFloat { get }
}
extension GridLook {
    var picture: CGSize { grid.tile }
    var lean: CGFloat { 0 }
    var drifts: Bool { false }
    var step: CGFloat { 1 }
    var notch: CGFloat { grid.notch }
    func rest(_ at: CGFloat) -> CGFloat { grid.rest(at) }
    func mark(_ at: CGFloat) -> CGRect? { grid.mark(at) }
    var middleIsChosen: Bool { false }
    var ends: ClosedRange<CGFloat> { grid.ends }
    func near(_ at: CGFloat) -> Range<Int> { grid.near(at) }
    func at(showing chosen: Int, from at: CGFloat) -> CGFloat { grid.at(showing: chosen, from: at) }
    func place(_ tile: Int, chosen: Int, at: CGFloat) -> TilePlace {
        let on = tile == chosen
        // It grows into the space around all tiles and never up to the edge: a little of that space is left.
        let margin = space.margin, part: CGFloat = 1.4
        let grown = 1 + min(growth, part * margin.side / grid.tile.width, part * margin.above / grid.tile.height)
        return TilePlace(
            middle: grid.middle(tile, at: at), size: grid.tile, scale: on ? grown : 1, light: on ? 1 : 1 - space.wish.dim, shown: grid.shown(tile, at: at),
            front: on ? 1 : 0)
    }
}

// MARK: one row
/// A look with the chosen one in the middle and the others at its sides. `at` is the number of the one in the middle, with a fraction on the way to the next.
protocol RowLook: PickerLook {
    var space: PickerSpace { get }
    /// How many are in sight on each side.
    var side: Int { get }
    /// With none more than that on a side. nil where they go on to the edge of the screen.
    var limit: Int? { get }
}
extension RowLook {
    var drifts: Bool { true }
    var middleIsChosen: Bool { true }
    var ends: ClosedRange<CGFloat> { 0...CGFloat(max(0, space.count - 1)) }
    func at(showing chosen: Int, from _: CGFloat) -> CGFloat { CGFloat(chosen) }
    func near(_ at: CGFloat) -> Range<Int> {
        let middle = Int(at.rounded())
        return max(0, min(space.count, middle - side - 1))..<max(0, min(space.count, middle + side + 2))
    }
    /// The middle of the row.
    var center: CGPoint { CGPoint(x: space.size.width / 2, y: (space.size.height + space.margin.below - space.margin.above) / 2) }
    /// Those further away than that are gone, the last one little by little.
    func shown(_ far: CGFloat) -> CGFloat { limit.map { max(0, min(1, CGFloat($0) + 1 - far)) } ?? 1 }
    /// The picture moves against its tile: to the right while the tile goes to the left.
    func drift(_ x: CGFloat, _ most: CGFloat) -> CGFloat { -max(-1, min(1, x / (space.size.width / 2))) * most }
}

// MARK: directions
extension PickerLook {
    /// The tile that a person sees in this direction, or nil when there is none. Up and down keep to `lane`, where the way began:
    /// in a honeycomb each row lies between those of the last, and one would drift away to a side.
    func next(from tile: Int, _ way: Way, at: CGFloat, lane: CGFloat?) -> Int? {
        let at = self.at(showing: tile, from: at)
        let here = place(tile, chosen: tile, at: at)
        let all = near(at).filter { $0 != tile }.map { (tile: $0, spot: place($0, chosen: tile, at: at).middle) }
        switch way {
        case .left, .right:
            let ahead = all.filter { abs($0.spot.y - here.middle.y) < here.size.height / 2 && ($0.spot.x > here.middle.x) == (way == .right) }
            return ahead.min { abs($0.spot.x - here.middle.x) < abs($1.spot.x - here.middle.x) }?.tile
        case .up, .down:
            let ahead = all.filter { abs($0.spot.y - here.middle.y) >= here.size.height / 2 && ($0.spot.y > here.middle.y) == (way == .up) }
            let row = ahead.map { abs($0.spot.y - here.middle.y) }.min() ?? 0
            let lane = lane ?? here.middle.x
            return ahead.filter { abs($0.spot.y - here.middle.y) < row + 1 }.min { abs($0.spot.x - lane) + 0.5 < abs($1.spot.x - lane) }?.tile
        }
    }
}
