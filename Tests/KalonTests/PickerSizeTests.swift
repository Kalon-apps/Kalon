import AppKit
import Testing

@testable import Kalon

/// How large the picker is, and that everything in it fits, whatever a person asks for.
@Suite struct TheSizeOfThePicker {
    init() { #expect(Project.ready) }
    private static let looks = PickerLooks.all.map { $0.name }
    /// A laptop, a large screen, a very wide one, one on its side and a small old one. The bar takes the top.
    private static let screens = [(1512, 982), (2560, 1440), (3440, 1440), (1080, 1920), (1024, 768)].map { CGSize(width: $0.0, height: $0.1) }
    private static let parts = [10, 14, 20, 35, 60, 90, 100] as [CGFloat]

    private func card(_ width: CGFloat, _ height: CGFloat, _ screen: CGSize = screens[0]) -> PickerArea {
        PickerArea(width: width, height: height, screen: screen, room: CGRect(x: 0, y: 0, width: screen.width, height: screen.height - 38))
    }
    private func space(_ card: PickerArea, _ screen: CGSize, _ count: Int, _ wish: PickerWish) -> PickerSpace {
        PickerSpace(size: card.frame.size, count: count, ratio: screen.width / screen.height, radius: 16, wish: wish, whole: card.whole)
    }
    private func box(_ place: TilePlace, _ look: any PickerLook) -> CGRect {
        let size = CGSize(width: (place.size.width + look.lean * place.size.height) * place.scale, height: place.size.height * place.scale)
        return CGRect(x: place.middle.x - size.width / 2, y: place.middle.y - size.height / 2, width: size.width, height: size.height)
    }
    /// Those that can be seen when nothing moves. Nobody has chosen one of them, so none has grown.
    private func seen(_ look: any PickerLook, at: CGFloat, chosen: Int = -1) -> [(tile: Int, place: TilePlace)] {
        look.near(at).map { ($0, look.place($0, chosen: chosen, at: at)) }.filter { $0.1.shown > 0.01 }
    }
    /// The free part of the card, without the line of words.
    private func area(_ space: PickerSpace) -> CGRect {
        CGRect(x: space.margin.side, y: space.margin.below, width: space.size.width - 2 * space.margin.side, height: space.high).insetBy(dx: -0.01, dy: -0.01)
    }

    // MARK: the card
    @Test func itIsAShareOfTheScreenAndInTheMiddle() {
        let one = card(20, 30)
        #expect(!one.isWhole && abs(one.frame.width - 302) <= 1 && abs(one.frame.height - 295) <= 1)
        #expect(abs(one.frame.midX - 756) <= 1 && abs(one.frame.midY - 491) <= 1)
    }
    @Test func aHundredAndAHundredIsTheWholeFreeScreen() {
        #expect(card(100, 100).isWhole && card(100, 100).frame == CGRect(x: 0, y: 0, width: 1512, height: 944) && card(100, 100).whole == nil)
        #expect(!card(100, 50).isWhole && !card(50, 100).isWhole)
    }
    /// A bar at any edge stays free, with a little space, and nothing goes past the screen.
    @Test func itKeepsClearOfTheBar() {
        let screen = CGSize(width: 1512, height: 982)
        for room in [CGRect(x: 0, y: 0, width: 1512, height: 940), CGRect(x: 0, y: 42, width: 1512, height: 940), CGRect(x: 60, y: 0, width: 1452, height: 982)] {
            for width in Self.parts {
                for height in Self.parts where width < 100 || height < 100 {
                    let frame = PickerArea(width: width, height: height, screen: screen, room: room).frame
                    #expect(room.insetBy(dx: 8, dy: 8).contains(frame), "\(width) \(height) \(room) \(frame)")
                }
            }
        }
    }
    @Test func whatIsOutOfRangeIsTheNearestThatWorks() {
        #expect(card(3, 0).frame == card(10, 10).frame && card(300, 100).isWhole)
        let config = Config(user: ["picker": ["width": 20.0, "height": 40.0]], dir: Project.store)
        #expect(PickerArea(config, screen: Self.screens[0], room: CGRect(origin: .zero, size: Self.screens[0])).frame.width == card(20, 40).frame.width)
        #expect(PickerArea(Config(user: [:], dir: Project.store), screen: Self.screens[0], room: CGRect(origin: .zero, size: Self.screens[0])).isWhole)
        for (key, wrong) in [("width", 101.0), ("height", -1.0)] {
            #expect(SettingsList.check(["picker": [key: wrong]], in: Project.store).problems.count == 1)
        }
    }

    // MARK: rows and columns
    /// What the owner asked for: so many rows of so many, whatever the size, none cut off, none over another, in the middle.
    @Test(arguments: ["honeycomb", "wall"], [(1, 1), (1, 6), (2, 6), (3, 4), (5, 4), (7, 2), (12, 1), (12, 20)]) func rowsAndColumnsAreKept(
        _ name: String, _ asked: (rows: Int, columns: Int)
    ) {
        let (rows, columns) = asked
        for screen in Self.screens {
            for width in Self.parts {
                for height in Self.parts {
                    for gap in [0, 8, 40] as [CGFloat] {
                        let what = "\(rows)x\(columns) in \(width)x\(height) of \(screen), gap \(gap)"
                        let space = space(card(width, height, screen), screen, 300, PickerWish(gap: gap, rows: rows, columns: columns))
                        let look = PickerLooks.find(name).init(space)
                        for at in [look.ends.lowerBound, look.at(showing: 150, from: 0), look.ends.upperBound] {
                            let seen = seen(look, at: at)
                            let lines = Dictionary(grouping: seen) { ($0.place.middle.y * 10).rounded() }
                            #expect(lines.count == rows && lines.values.allSatisfy { $0.count == columns }, "\(what): \(lines.values.map(\.count))")
                            let boxes = seen.map { box($0.place, look) }, all = boxes.reduce(CGRect.null) { $0.union($1) }
                            #expect(area(space).contains(all), "\(what): \(all)")
                            #expect(abs(all.midX - area(space).midX) < 0.6 && abs(all.midY - area(space).midY) < 0.6, "\(what) is not in the middle: \(all)")
                            #expect(seen.allSatisfy { $0.place.shown == 1 })
                        }
                        // In their own shape, and as large as possible: a tenth more would not fit.
                        let tile = look.picture, shape = name == "wall" ? screen.width / screen.height : 3.0.squareRoot() / 2
                        #expect(abs(tile.width / tile.height / shape - 1) < 0.09, "\(what): \(tile)")
                        let one = seen(look, at: 0).map { box($0.place, look) }.reduce(CGRect.null) { $0.union($1) }
                        #expect(one.width > area(space).width * 0.8 || one.height > area(space).height * 0.8, "\(what) leaves too much free: \(one)")
                    }
                }
            }
        }
    }
    @Test(arguments: ["honeycomb", "wall"], [(0, 0), (3, 4), (5, 4), (0, 7), (6, 0)]) func noneLiesOnAnother(_ name: String, _ asked: (rows: Int, columns: Int)) {
        for (width, height) in [(10, 10), (20, 20), (60, 15), (12, 80), (100, 100)] as [(CGFloat, CGFloat)] {
            let screen = Self.screens[0]
            let look = PickerLooks.find(name).init(space(card(width, height), screen, 100, PickerWish(rows: asked.rows, columns: asked.columns)))
            let seen = seen(look, at: 0)
            for (index, a) in seen.enumerated() {
                for b in seen[(index + 1)...] {
                    var move = CGAffineTransform(translationX: b.place.middle.x - a.place.middle.x, y: b.place.middle.y - a.place.middle.y)
                    let shared = look.outline(a.place.size).intersection(look.outline(b.place.size).copy(using: &move)!).boundingBoxOfPath
                    #expect(shared.isNull || min(shared.width, shared.height) < 0.05, "\(name) \(asked) in \(width)x\(height): \(a.tile) and \(b.tile) share \(shared)")
                }
            }
        }
    }
    /// With 0, as many as fit at the wished size, and all of them whole.
    @Test(arguments: ["honeycomb", "wall"]) func asManyAsFit(_ name: String) {
        for screen in Self.screens {
            for width in Self.parts {
                for height in Self.parts where width < 100 || height < 100 {
                    var last = 0
                    for size in [2, 1, 0.5] as [CGFloat] {
                        let space = space(card(width, height, screen), screen, 300, PickerWish(size: size))
                        let look = PickerLooks.find(name).init(space), seen = seen(look, at: look.at(showing: 150, from: 0))
                        #expect(seen.count >= max(1, last) && seen.allSatisfy { area(space).contains(box($0.place, look)) }, "\(width)x\(height) of \(screen) at \(size)")
                        last = seen.count
                    }
                }
            }
        }
        // A fifth of the screen in both directions holds a handful without anything else being set.
        let look = PickerLooks.find(name).init(space(card(20, 20), Self.screens[0], 300, PickerWish()))
        #expect((4...20).contains(seen(look, at: 0).count))
    }
    /// The rest is reached by the keys, one whole row after another, and by scrolling, which stops at a whole row too.
    @Test(arguments: ["honeycomb", "wall"], [(20, 20), (60, 15), (12, 80), (100, 100)] as [(CGFloat, CGFloat)]) func theRestIsReached(
        _ name: String, _ size: (CGFloat, CGFloat)
    ) throws {
        let space = space(card(size.0, size.1), Self.screens[0], 50, PickerWish(rows: 3, columns: 4))
        let look = PickerLooks.find(name).init(space)
        var (tile, at) = (0, 0 as CGFloat)
        while let next = look.next(from: tile, .down, at: at, lane: look.place(0, chosen: 0, at: 0).middle.x) {
            tile = next
            at = look.at(showing: tile, from: at)
            #expect(area(space).contains(box(look.place(tile, chosen: -1, at: at), look)) && seen(look, at: at).count >= 10)
        }
        #expect(tile / 4 == 12 && at == look.ends.upperBound)
        for part in stride(from: 0, through: 1, by: 0.07) {
            let rest = look.rest(look.ends.upperBound * part)
            #expect(look.ends.contains(rest) && seen(look, at: rest).allSatisfy { area(space).contains(box($0.place, look)) })
        }
        #expect(look.rest(look.notch) > 0, "one step of a wheel moves on")
    }
    @Test func aFewAreInTheMiddle() {
        for name in ["honeycomb", "wall"] {
            let space = space(card(30, 40), Self.screens[0], 4, PickerWish(rows: 5, columns: 4))
            let look = PickerLooks.find(name).init(space), all = seen(look, at: 0).map { box($0.place, look) }.reduce(CGRect.null) { $0.union($1) }
            #expect(seen(look, at: 0).count == 4 && look.ends == 0...0 && abs(all.midY - area(space).midY) < 0.6 && abs(all.midX - area(space).midX) < 0.6)
        }
    }

    // MARK: one row
    /// Nobody asked for halves: those beside the chosen one stand wholly in a small picker, as many as asked for.
    @Test(arguments: ["depth", "slices"]) func thoseBesideAreWhole(_ name: String) {
        for screen in Self.screens {
            for width in Self.parts {
                for height in Self.parts where width < 100 || height < 100 {
                    for beside in [0, 1, 3, 8] {
                        for size in [0.5, 1, 2] as [CGFloat] {
                            let what = "\(beside) in \(width)x\(height) of \(screen) at \(size)"
                            let space = space(card(width, height, screen), screen, 100, PickerWish(size: size, beside: beside))
                            let look = PickerLooks.find(name).init(space), seen = seen(look, at: 50, chosen: 50)
                            #expect(beside == 0 ? seen.count >= 3 : seen.count == 2 * beside + 1, "\(what): \(seen.count)")
                            #expect(seen.allSatisfy { $0.place.shown == 1 && area(space).contains(box($0.place, look)) }, "\(what)")
                        }
                    }
                }
            }
        }
    }

    // MARK: all looks
    /// The chosen one grows, and still has a little space to the edge of the card, also at the first and the last.
    @Test(arguments: looks) func theChosenOneStaysInside(_ name: String) {
        for screen in Self.screens {
            for width in Self.parts {
                for height in Self.parts where width < 100 || height < 100 {
                    for (rows, columns) in [(0, 0), (1, 1), (5, 4), (12, 20)] {
                        let space = space(card(width, height, screen), screen, 77, PickerWish(rows: rows, columns: columns))
                        let look = PickerLooks.find(name).init(space)
                        for chosen in [0, 38, 76] {
                            let at = look.at(showing: chosen, from: 0)
                            let box = box(look.place(chosen, chosen: chosen, at: at), look)
                            #expect(CGRect(origin: .zero, size: space.size).insetBy(dx: 1, dy: 1).contains(box), "\(rows)x\(columns) \(width)x\(height) \(screen) \(box)")
                        }
                    }
                }
            }
        }
    }
    /// Little is left free around them. On the whole screen the selected one stays clear of its edges too.
    @Test func thePicturesHaveMostOfIt() {
        for width in Self.parts {
            for height in Self.parts {
                let space = space(card(width, height), Self.screens[0], 50, PickerWish())
                #expect(space.high > space.size.height * 0.7, "\(width)x\(height)")
            }
        }
        let space = space(card(100, 100), Self.screens[0], 50, PickerWish(rows: 3, columns: 5)), look = Honeycomb(space)
        #expect(box(look.place(0, chosen: 0, at: 0), look).minX > 10)
    }
    /// The whole screen is laid out as it always was: these numbers come from before there was a size.
    @Test func theWholeScreenStaysAsItWas() {
        let whole = PickerSpace(size: CGSize(width: 1512, height: 944), count: 200, ratio: 1512.0 / 982, radius: 16)
        let places = PickerLooks.all.map { look -> [Int] in
            let place = look.init(whole).place(7, chosen: 5, at: 5)
            return [place.middle.x, place.middle.y, place.size.width, place.size.height].map { Int($0.rounded()) }
        }
        #expect(places == Self.before)
        #expect(PickerLooks.all.allSatisfy { look in look.init(whole).near(0).allSatisfy { look.init(whole).place($0, chosen: 0, at: 0).shown == 1 } })
    }
    private static let before: [[Int]] = [[253, 662, 175, 202], [1480, 492, 725, 471], [1276, 492, 104, 452], [407, 694, 225, 146]]
}
