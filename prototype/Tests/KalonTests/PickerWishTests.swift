import AppKit
import Testing

@testable import Kalon

/// What a person sets about the wallpaper picker, and what it does with that.
@Suite struct WishesForThePicker {
    init() { #expect(Project.ready) }
    private static let names = PickerLooks.all.map { $0.name }
    private let size = CGSize(width: 1512, height: 944)
    private func look(_ name: String, _ wish: PickerWish = PickerWish(), _ count: Int = 200) -> any PickerLook {
        PickerLooks.find(name).init(PickerSpace(size: size, count: count, ratio: 1512.0 / 982, radius: 16, wish: wish))
    }
    private func wish(_ change: (inout PickerWish) -> Void) -> PickerWish {
        var wish = PickerWish()
        change(&wish)
        return wish
    }
    /// How many are in the first row, and how many rows are wholly on the screen.
    private func counts(_ look: any PickerLook) -> (columns: Int, rows: Int) {
        let all = look.near(0).map { look.place($0, chosen: 0, at: 0) }
        let rows = Dictionary(grouping: all) { $0.middle.y.rounded() }
        let free = PickerSpace.below...(size.height - PickerSpace.above)
        let whole = rows.keys.filter { free.contains($0 - all[0].size.height / 2 + 1) && free.contains($0 + all[0].size.height / 2 - 1) }
        return (rows[all[0].middle.y.rounded()]!.count, whole.count)
    }

    @Test func theSettingsAndTheCodeBeginAlike() throws {
        let config = Config(user: [:], dir: Project.store)
        #expect(PickerWish(config) == PickerWish() && Backdrop(config) == Backdrop())
        #expect(try #require(SettingsList.of("wallpaper").first { $0.key == "background" }).options == Backdrop.Kind.allCases.map(\.rawValue))
    }
    @Test func whatIsSetArrives() {
        let config = Config(
            user: ["wallpaper": ["tile_size": 150.0, "tile_gap": 20.0, "rows": 3.0, "columns": 7.0, "beside": 2.0, "dim": 0.2, "background": "nothing"]],
            dir: Project.store)
        #expect(PickerWish(config) == PickerWish(size: 1.5, gap: 20, rows: 3, columns: 7, beside: 2, dim: 0.2) && Backdrop(config).kind == .nothing)
    }
    @Test(arguments: names) func largerAndSmaller(_ name: String) {
        let middle = { (size: CGFloat) in self.look(name, self.wish { $0.size = size }).place(5, chosen: 5, at: 5).size.width }
        #expect(middle(0.5) < middle(1) * 0.7 && middle(1.3) > middle(1) * 1.2)
    }
    /// As many rows as asked for fill the height, whatever the size says.
    @Test(arguments: ["honeycomb", "wall"], [1, 2, 3, 5, 8, 12]) func soManyRows(_ name: String, _ rows: Int) {
        let look = look(name, wish { ($0.rows, $0.size) = (rows, 0.5) })
        #expect(counts(look).rows == rows)
    }
    /// Tiles become smaller rather than leaving one out.
    @Test(arguments: ["honeycomb", "wall"], [1, 3, 7, 12, 20]) func soManyInARow(_ name: String, _ columns: Int) {
        for size in [0.5, 1, 2] {
            #expect(counts(look(name, wish { ($0.columns, $0.size) = (columns, size) })).columns == columns)
        }
        #expect(counts(look(name, wish { ($0.columns, $0.rows) = (columns, 4) })).columns == columns)
    }
    @Test(arguments: ["honeycomb", "wall", "slices"]) func theSpaceBetween(_ name: String) {
        func space(_ gap: CGFloat) -> CGFloat {
            let look = look(name, wish { ($0.gap, $0.size) = (gap, 0.6) })
            let (one, next) = (look.place(1, chosen: 0, at: 0), look.place(2, chosen: 0, at: 0))
            return next.middle.x - one.middle.x - (one.size.width + next.size.width) / 2
        }
        #expect(abs(space(0)) < 0.01 && abs(space(30) - 30) < 0.01)
    }
    @Test(arguments: ["depth", "slices"]) func soManyBesideTheLargeOne(_ name: String) {
        for beside in 1...3 {
            let look = look(name, wish { $0.beside = beside })
            let shown = (0..<200).filter { look.near(50).contains($0) && look.place($0, chosen: 50, at: 50).shown == 1 }
            #expect(shown == Array(50 - beside...50 + beside))
            #expect(look.near(50).filter { !shown.contains($0) }.allSatisfy { look.place($0, chosen: 50, at: 50).shown == 0 })
        }
    }
    @Test(arguments: names) func theOthersAreAsDarkAsWished(_ name: String) {
        let light = { (dim: CGFloat) in self.look(name, self.wish { $0.dim = dim }).place(6, chosen: 5, at: 5).light }
        #expect(light(0) == 1 && abs(light(0.7) - 0.3) < 0.01)
    }
    /// Whatever somebody sets, the chosen one is wholly on the screen and nothing breaks.
    @Test(arguments: names) func everyWishKeepsTheChosenOneOnTheScreen(_ name: String) {
        for (width, height) in [(1512.0, 944.0), (1024, 700), (2560, 1400), (700, 1100)] as [(CGFloat, CGFloat)] {
            for size in [0.5, 1, 2] as [CGFloat] {
                for (rows, columns) in [(0, 0), (1, 1), (12, 1), (1, 20), (12, 20)] {
                    for gap in [0, 40] as [CGFloat] {
                        let wish = PickerWish(size: size, gap: gap, rows: rows, columns: columns, beside: 1, dim: 0.9)
                        for count in [1, 25, 300] {
                            let look = PickerLooks.find(name).init(
                                PickerSpace(size: CGSize(width: width, height: height), count: count, ratio: 1.54, radius: 16, wish: wish))
                            let at = look.at(showing: count - 1, from: 0)
                            let place = look.place(count - 1, chosen: count - 1, at: at)
                            let box = CGSize(width: (place.size.width + look.lean * place.size.height) * place.scale, height: place.size.height * place.scale)
                            #expect(
                                CGRect(x: 0, y: 0, width: width, height: height).contains(
                                    CGRect(x: place.middle.x - box.width / 2, y: place.middle.y - box.height / 2, width: box.width, height: box.height)),
                                "\(width) \(size) \(rows)x\(columns) gap \(gap) of \(count): \(place)")
                            #expect(place.size.height > 10 && look.near(at).contains(count - 1))
                        }
                    }
                }
            }
        }
    }
    /// macOS blurs only what is behind some colour, and a click on nothing at all goes to the window below.
    @Test func thereIsAlwaysATraceOfColour() {
        #expect(Backdrop(kind: .nothing).strength > 0 && Backdrop(kind: .nothing).radius == 0)
        #expect(Backdrop(kind: .blur, blur: 20, tint: 0).strength > 0 && Backdrop(kind: .blur, blur: 20, tint: 0.4).radius == 20)
        #expect(Backdrop(kind: .colour, blur: 20).radius == 0 && Backdrop(kind: .colour).strength > 0.9)
        #expect(Backdrop(kind: .blur, canBlur: false).strength > 0.9, "without blur the small pictures need a calm background")
    }
}
