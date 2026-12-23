import CoreGraphics
import Foundation

/// A way to lay out the small wallpapers: where each is, what shape it has and how it moves. Everything else exists once, for all of them.
/// To add one, write a file in Looks and add it to `PickerLooks.all`, and its name to the setting `wallpaper.look`.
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
    /// The one in the middle is always the chosen one, so the pointer does not choose: everything would run away from it.
    var middleIsChosen: Bool { get }
}

extension PickerLook {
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
    /// What the tiles leave free above and below, the lower one for the line of words.
    static let above: CGFloat = 28, below: CGFloat = 68
}

struct TilePlace: Equatable {
    var middle: CGPoint, size: CGSize, scale: CGFloat = 1
    /// How bright it is, and how far its picture has moved to the right inside it.
    var light: CGFloat = 1, drift: CGFloat = 0
    /// The one with more lies on top.
    var front: CGFloat = 0
}

enum Way { case left, right, up, down }

// MARK: rows and columns
/// Tiles in rows from top to bottom, which scroll when there are more than fit. Every second row may be moved to the side.
struct TileGrid {
    let tile: CGSize, pitch: CGSize, columns: Int, ends: ClosedRange<CGFloat>
    private let size: CGSize, count: Int, stagger: CGFloat, top: CGFloat, left: CGFloat, rows: Int

    /// `pitch` is from the middle of one to the middle of the next.
    init(_ space: PickerSpace, tile: CGSize, pitch: CGSize, stagger: CGFloat = 0) {
        (self.tile, self.pitch, self.stagger, size, count) = (tile, pitch, stagger, space.size, space.count)
        let high = space.size.height - PickerSpace.above - PickerSpace.below
        let fit = max(1, Int((high - tile.height) / pitch.height) + 1)
        let most = max(1, Int((space.size.width - 48 - tile.width - stagger) / pitch.width) + 1)
        // As wide as it is high while everything fits, and only wider than that when there are more.
        columns = min(most, max(1, Int(Double(count).squareRoot().rounded(.up)), (count + fit - 1) / fit))
        rows = (count + columns - 1) / columns
        let all = CGFloat(max(0, rows - 1)) * pitch.height + tile.height
        ends = 0...max(0, all - high)
        top = space.size.height - PickerSpace.above - max(0, high - all) / 2 - tile.height / 2
        left = (space.size.width - CGFloat(columns - 1) * pitch.width - (rows > 1 ? stagger : 0)) / 2
    }
    func middle(_ tile: Int, at: CGFloat) -> CGPoint {
        let (row, column) = (tile / columns, tile % columns)
        return CGPoint(x: left + CGFloat(column) * pitch.width + (row % 2 == 1 ? stagger : 0), y: top - CGFloat(row) * pitch.height + at)
    }
    /// The rows in sight and one more on each side.
    func near(_ at: CGFloat) -> Range<Int> {
        let first = Int(((top + at - size.height - tile.height / 2) / pitch.height).rounded(.up)) - 1
        let last = Int(((top + at + tile.height / 2) / pitch.height).rounded(.down)) + 1
        let from = max(0, min(first, rows)) * columns
        return min(from, count)..<max(min(from, count), min(count, (max(0, last) + 1) * columns))
    }
    /// Its row and half of the next one, so one sees that there is more.
    func at(showing tile: Int, from at: CGFloat) -> CGFloat {
        let row = CGFloat(tile / columns) * pitch.height
        let high = size.height - PickerSpace.above - PickerSpace.below
        let half = pitch.height / 2
        let new = max(row + self.tile.height + half - high, min(at, row - half))
        return max(ends.lowerBound, min(ends.upperBound, new))
    }
}
/// A look whose tiles stay where they are, and the chosen one grows.
protocol GridLook: PickerLook {
    var grid: TileGrid { get }
    var grown: CGFloat { get }
}
extension GridLook {
    var picture: CGSize { grid.tile }
    var lean: CGFloat { 0 }
    var drifts: Bool { false }
    var step: CGFloat { 1 }
    var middleIsChosen: Bool { false }
    var ends: ClosedRange<CGFloat> { grid.ends }
    func near(_ at: CGFloat) -> Range<Int> { grid.near(at) }
    func at(showing chosen: Int, from at: CGFloat) -> CGFloat { grid.at(showing: chosen, from: at) }
    func place(_ tile: Int, chosen: Int, at: CGFloat) -> TilePlace {
        let on = tile == chosen
        return TilePlace(middle: grid.middle(tile, at: at), size: grid.tile, scale: on ? grown : 1, light: on ? 1 : 0.56, front: on ? 1 : 0)
    }
}

// MARK: one row
/// A look with the chosen one in the middle and the others at its sides. `at` is the number of the one in the middle, with a fraction on the way to the next.
protocol RowLook: PickerLook {
    var space: PickerSpace { get }
    /// How many are in sight on each side.
    var side: Int { get }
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
    var center: CGPoint { CGPoint(x: space.size.width / 2, y: (space.size.height + PickerSpace.below - PickerSpace.above) / 2) }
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
