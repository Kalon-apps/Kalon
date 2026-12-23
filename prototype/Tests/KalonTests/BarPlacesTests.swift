import AppKit
import Testing

@testable import Kalon

/// Where several bars stand on one screen. Nothing here opens a window.
@Suite struct WhereBarsStand {
    private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), beside = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
    private func wish(_ edge: String, _ thick: CGFloat = 40, margin: CGFloat = 0, ends: CGFloat = 0, hides: Bool = false) -> BarPlaces.Wish {
        .init(edge: edge, thickness: thick, margin: margin, ends: ends, hides: hides)
    }

    /// Exactly where the one bar stood before there could be more.
    @Test func oneBarStandsWhereItDid() {
        func only(_ edge: String) -> CGRect? { BarPlaces([wish(edge, margin: 6, ends: 10)], on: laptop, notch: 38).frames[0] }
        #expect(only("top") == CGRect(x: 10, y: 936, width: 1492, height: 40))
        #expect(only("bottom") == CGRect(x: 10, y: 6, width: 1492, height: 40))
        #expect(only("left") == CGRect(x: 6, y: 10, width: 40, height: 924))
        #expect(only("right") == CGRect(x: 1466, y: 10, width: 40, height: 924))
        #expect(BarPlaces([], on: laptop, notch: 38).taken == ["top": 0, "bottom": 0, "left": 0, "right": 0])
    }
    @Test func sidesBeginWhereTopAndBottomEnd() {
        let all = BarPlaces([wish("left"), wish("top", 50), wish("bottom", 30, margin: 4), wish("right", 44, margin: 6)], on: laptop, notch: 38)
        #expect(all.frames[0] == CGRect(x: 0, y: 34, width: 40, height: 898))
        #expect(all.frames[1] == CGRect(x: 0, y: 932, width: 1512, height: 50) && all.frames[2]?.width == 1512)
        #expect(all.taken == ["top": 50, "bottom": 34, "left": 40, "right": 50])
    }
    /// A thin bar at the top still leaves the strip beside the notch alone.
    @Test func sidesNeverReachIntoTheNotchStrip() {
        #expect(BarPlaces([wish("top", 24), wish("left")], on: laptop, notch: 38).frames[1]?.maxY == 944)
    }
    @Test func theFirstAtAnEdgeIsTheOuterOne() {
        for (edge, first, second) in [
            ("top", CGRect(x: 0, y: 942, width: 1512, height: 40), CGRect(x: 0, y: 906, width: 1512, height: 30)),
            ("left", CGRect(x: 0, y: 0, width: 40, height: 944), CGRect(x: 46, y: 0, width: 30, height: 944)),
        ] {
            let both = BarPlaces([wish(edge), wish(edge, 30, margin: 6)], on: laptop, notch: 38)
            #expect(both.frames == [first, second] && both.taken[edge] == 76)
        }
    }
    @Test func oneThatHidesTakesNothingAndMovesNobody() {
        let stay = [wish("top"), wish("left"), wish("bottom", 30)]
        let alone = BarPlaces(stay, on: laptop, notch: 38)
        for edge in BarPlaces.edges {
            for at in 0...stay.count {
                var all = stay
                all.insert(wish(edge, 36, margin: 5, hides: true), at: at)
                let places = BarPlaces(all, on: laptop, notch: 38)
                var frames = places.frames
                let hiding = frames.remove(at: at)
                #expect(frames == alone.frames && places.taken == alone.taken)
                #expect(frames.allSatisfy { !($0!.intersects(hiding!)) }, "\(edge)")
            }
        }
    }
    /// Slid out of sight, two points of it still notice the pointer, always at the edge itself. A bar that stands there may be see-through,
    /// shorter or thinner, so nothing can wait behind it.
    @Test func whereAHiddenOneWaits() {
        let both = BarPlaces([wish("top"), wish("top", 30, hides: true)], on: laptop, notch: 38)
        #expect(both.away(1).minY == 980 && both.away(1).height == 30)
        #expect(BarPlaces([wish("left", hides: true)], on: laptop, notch: 38).away(0).maxX == 2)
        #expect(BarPlaces([wish("right", hides: true)], on: beside, notch: 0).away(0).minX == beside.maxX - 2)
        #expect(BarPlaces([wish("bottom", 30, hides: true), wish("bottom", 20)], on: beside, notch: 0).away(0).maxY == beside.minY + 2)
        for edge in BarPlaces.edges {
            for stands in [wish(edge, 30, margin: 8, ends: 200), wish(edge, 14), wish(edge, 60)] {
                let seen = BarPlaces([stands, wish(edge, 32, margin: 5, hides: true)], on: beside, notch: 0).away(1).intersection(beside)
                #expect(min(seen.width, seen.height) == 2, "\(edge)")
            }
        }
    }
    /// Every combination of up to four bars, on two screens: no overlap, nobody outside, and the room is what they take.
    @Test func manyCombinations() {
        var some: [BarPlaces.Wish] = []
        for edge in BarPlaces.edges { for (thick, margin, ends) in [(28.0, 0.0, 0.0), (46, 8, 30)] { some.append(wish(edge, thick, margin: margin, ends: ends)) } }
        some += ["top", "left"].map { wish($0, 40, margin: 4, hides: true) } + [wish("left", 900), wish("top", 500), wish("bottom", 500, ends: 4000)]
        var lists: [[BarPlaces.Wish]] = []
        var longest: [[BarPlaces.Wish]] = [[]]
        for _ in 0..<4 {
            longest = longest.flatMap { list in some.map { list + [$0] } }
            lists += longest
        }
        var checked = 0
        for (screen, notch) in [(laptop, 38.0), (beside, 0)] {
            for list in lists {
                let places = BarPlaces(list, on: screen, notch: notch)
                let standing = list.indices.filter { !list[$0].hides }.compactMap { places.frames[$0] }
                var fine = places.frames.compactMap { $0 }.allSatisfy { screen.contains($0) && $0.width >= 10 && $0.height >= 10 }
                for (index, one) in standing.enumerated() { fine = fine && !standing[(index + 1)...].contains { $0.intersects(one) } }
                for (index, one) in places.frames.enumerated() where list[index].hides && one != nil { fine = fine && !standing.contains { $0.intersects(one!) } }
                // What is left in the middle touches no bar, and is as large as it can be.
                for (edge, taken) in places.taken {
                    let deepest = list.indices.filter { !list[$0].hides && list[$0].edge == edge }.compactMap { places.frames[$0] }.map { BarPlaces.reach($0, edge, screen) }
                    fine = fine && taken == deepest.max() ?? 0
                }
                checked += 1
                if !fine { Issue.record("\(list) on \(screen): \(places)") }
            }
        }
        #expect(checked > 30_000)
    }
    @Test func whatIsFreeForPopUpsAndNotifications() {
        let places = BarPlaces([wish("top"), wish("left", 30, margin: 5), wish("right", 20, hides: true)], on: laptop, notch: 38)
        let bars = zip(["top", "left", "right"], places.frames).map { Standing(frame: $1!, edge: $0) }
        #expect(Standing.free(laptop, notch: 38, bars) == CGRect(x: 35, y: 0, width: 1457, height: 942))
        #expect(Standing.free(laptop, notch: 38, []) == CGRect(x: 0, y: 0, width: 1512, height: 944))
        #expect(Standing.free(laptop, notch: 38, [Standing(frame: beside, edge: "top")]).width == 1512, "a bar on another screen is in nobody's way")
    }
}
