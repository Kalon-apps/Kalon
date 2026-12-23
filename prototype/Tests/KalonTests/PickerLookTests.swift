import AppKit
import Testing

@testable import Kalon

/// Where the tiles are, in each look. One that is added later is tested here too.
@Suite struct TheLooksOfThePicker {
    init() { #expect(Project.ready) }
    private static let names = PickerLooks.all.map { $0.name }
    private func space(_ count: Int, _ width: CGFloat = 1512, _ height: CGFloat = 944) -> PickerSpace {
        PickerSpace(size: CGSize(width: width, height: height), count: count, ratio: 1512.0 / 982, radius: 16)
    }
    private func look(_ name: String, _ count: Int = 25) -> any PickerLook { PickerLooks.find(name).init(space(count)) }
    private func box(_ look: any PickerLook, _ tile: Int, chosen: Int, at: CGFloat) -> CGRect {
        let place = look.place(tile, chosen: chosen, at: at)
        let size = CGSize(width: (place.size.width + abs(look.lean) * place.size.height) * place.scale, height: place.size.height * place.scale)
        return CGRect(x: place.middle.x - size.width / 2, y: place.middle.y - size.height / 2, width: size.width, height: size.height)
    }

    @Test func namesAreUnique() { #expect(Set(Self.names).count == Self.names.count && Self.names.first == "honeycomb") }

    /// It is large, bright and on top, and all of it can be seen, wherever a person comes from.
    @Test(arguments: names, [1, 2, 7, 25, 500]) func theChosenOneCanBeSeen(_ name: String, _ count: Int) {
        for (width, height) in [(1512.0, 944.0), (1472, 950), (2560, 1400), (1024, 700)] as [(CGFloat, CGFloat)] {
            let look = PickerLooks.find(name).init(space(count, width, height))
            for (chosen, from) in [(0, look.ends.upperBound), (count / 2, 0), (count - 1, 0), (count / 2, look.ends.upperBound)] {
                let at = look.at(showing: chosen, from: from)
                #expect(look.ends.contains(at) && look.near(at).contains(chosen))
                let place = look.place(chosen, chosen: chosen, at: at)
                let box = box(look, chosen, chosen: chosen, at: at)
                #expect(CGRect(x: 0, y: 0, width: width, height: height).contains(box), "\(count) \(chosen) \(box)")
                #expect(place.light == 1)
                for other in look.near(at) where other != chosen {
                    let its = look.place(other, chosen: chosen, at: at)
                    #expect(its.light < 0.75 && its.front < place.front && its.scale * its.size.width < place.scale * place.size.width)
                }
            }
        }
    }
    /// Only these are made and read, however many pictures there are.
    @Test(arguments: names) func onlyThoseInSightCount(_ name: String) {
        let look = look(name, 500)
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
        for chosen in [0, 1, 250, 498, 499] {
            let at = look.at(showing: chosen, from: 0)
            let near = look.near(at)
            #expect(near.count < 80 && near.lowerBound >= 0 && near.upperBound <= 500)
            for other in 0..<500 where !near.contains(other) {
                // In depth the ones further back are hidden rather than out of sight.
                let place = look.place(other, chosen: chosen, at: at)
                #expect(!screen.intersects(box(look, other, chosen: chosen, at: at)) || place.scale < 0.45, "\(name) \(chosen) \(other)")
            }
        }
        #expect(PickerLooks.find(name).init(space(0)).near(0).isEmpty)
    }
    @Test(arguments: names) func rightAndLeftGoThereAndBack(_ name: String) throws {
        let look = look(name)
        let next = try #require(look.next(from: 11, .right, at: 0, lane: nil))
        #expect(next == 12 && look.next(from: next, .left, at: 0, lane: nil) == 11)
        #expect(look.next(from: 0, .left, at: 0, lane: nil) == nil && look.next(from: 24, .right, at: 0, lane: nil) == nil)
    }
    /// Every row of a honeycomb lies between those of the last, so going down must not drift away to a side.
    @Test(arguments: ["honeycomb", "wall"]) func upAndDownStayInTheirLane(_ name: String) throws {
        let look = look(name, 500)
        let columns = try #require((1...20).first { look.next(from: $0, .up, at: 0, lane: nil) != nil })
        var (tile, at) = (3, 0 as CGFloat)
        let lane = look.place(tile, chosen: tile, at: 0).middle.x
        for row in 1...20 {
            tile = try #require(look.next(from: tile, .down, at: at, lane: lane))
            at = look.at(showing: tile, from: at)
            #expect(tile / columns == row)
            #expect(abs(look.place(tile, chosen: tile, at: at).middle.x - lane) <= look.picture.width / 2 + 4)
        }
        for _ in 1...20 { tile = try #require(look.next(from: tile, .up, at: at, lane: lane)) }
        #expect(tile == 3 && look.next(from: 3, .up, at: 0, lane: lane) == nil)
        #expect(
            look.next(from: 3, .right, at: 0, lane: nil) == 4 && look.next(from: columns - 1, .right, at: 0, lane: nil) == nil, "it stops at the end of a row")
    }
    @Test func tilesInRowsDoNotOverlap() {
        for name in ["honeycomb", "wall"] {
            let look = look(name)
            for (one, other) in [(6, 7), (6, 11), (6, 12), (6, 1)] {
                let (a, b) = (look.place(one, chosen: 0, at: 0), look.place(other, chosen: 0, at: 0))
                var move = CGAffineTransform(translationX: b.middle.x - a.middle.x, y: b.middle.y - a.middle.y)
                let shared = look.outline(a.size).intersection(look.outline(b.size).copy(using: &move)!)
                #expect(shared.isEmpty, "\(name) \(one) \(other)")
            }
        }
    }
    /// The picture inside moves the other way than its card, which is what makes it look deep, and never shows its end.
    @Test(arguments: ["depth", "slices"]) func thePictureDriftsAgainstItsCard(_ name: String) {
        let look = look(name)
        var last: TilePlace?
        for step in 0...40 {
            let place = look.place(10, chosen: 10, at: 8 + CGFloat(step) / 10)
            if let last { #expect(place.middle.x < last.middle.x && place.drift >= last.drift) }
            let spare = (look.picture.width - place.size.width - look.lean * place.size.height) / 2
            #expect(abs(place.drift) <= spare + 0.01)
            last = place
        }
        #expect(look.place(10, chosen: 10, at: 10).drift == 0 && look.place(10, chosen: 10, at: 8).drift < 0)
    }
    @Test func eachLookCanBeChosenInTheSettings() throws {
        let setting = try #require(SettingsList.of("wallpaper").first { $0.key == "look" })
        #expect(setting.options == PickerLooks.all.map { $0.name } && setting.fallback as? String == "honeycomb" && !setting.hidden)
    }
}
