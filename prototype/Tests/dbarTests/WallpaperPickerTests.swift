import AppKit
import Testing

@testable import dbar

@MainActor @Suite struct ChoosingAWallpaper {
    private let home = Home("")
    init() { #expect(Project.ready) }
    private func url(_ name: String) -> URL { home.folder.appendingPathComponent("all/" + name) }
    private func choice(_ names: String = "a b c d", favorites: [String] = [], now: String? = nil) -> WallpaperChoice {
        WallpaperChoice(names.split(separator: " ").map { url(String($0)) }, favorites: favorites, now: now.map(url))
    }
    private func names(_ choice: WallpaperChoice) -> String { choice.pictures.map(\.lastPathComponent).joined(separator: " ") }

    // MARK: which one
    @Test func favouritesComeFirstAndItStartsAtTheOneOnTheDesktop() {
        let all = choice(favorites: ["d", "b", "gone"], now: "c")
        #expect(names(all) == "b d a c" && all.chosen == url("c") && all.isNow)
        #expect(choice(now: "a/../b").chosen == url("b"), "the same place written differently")
        #expect(choice(now: "elsewhere").index == 0 && choice().index == 0 && !choice().isNow)
    }
    @Test func itStopsAtTheEnds() {
        var all = choice(now: "b")
        all.go(to: all.index + 1)
        #expect(all.chosen == url("c"))
        all.go(to: 99)
        #expect(all.chosen == url("d"))
        all.go(to: -3)
        #expect(all.chosen == url("a"))
    }
    /// Otherwise the picture would jump away at the moment it is given a star.
    @Test func aStarKeepsEverythingInItsPlace() {
        var all = choice(favorites: ["b"], now: "c")
        all.star()
        #expect(names(all) == "b a c d" && all.chosen == url("c") && all.starred == ["b", "c"])
        all.star()
        #expect(all.starred == ["b"])
    }
    @Test func nothingToChooseFrom() {
        var none = choice("")
        none.go(to: 1)
        none.star()
        #expect(none.chosen == nil && none.index == 0 && none.starred.isEmpty && !none.isNow)
    }

    // MARK: the keys
    @Test func theKeys() {
        func order(_ code: UInt16, _ letter: String = "") -> PickerOrder? { PickerOrder(key: code, letter: letter) }
        #expect(order(123) == .step(-1) && order(124) == .step(1) && order(4, "h") == .step(-1) && order(37, "l") == .step(1))
        #expect(order(36) == .use && order(76) == .use && order(53) == .leave && order(1, "s") == .star)
        #expect(order(115) == .first && order(119) == .last && order(0, "a") == nil)
    }

    // MARK: taking it, or not
    private final class Heard { var used: [URL] = [], starred: [String] = [], left = 0, shown: [String] = [] }
    private func model(_ choice: WallpaperChoice, fails: Bool = false) -> (PickerModel, Heard) {
        let heard = Heard()
        let model = PickerModel(
            choice, folder: home.folder,
            apply: {
                if fails { throw Template.Problem(what: "“x” is not a picture.") }
                heard.used.append($0)
            }, star: { heard.starred.append($0) })
        model.left = { heard.left += 1 }
        model.preview = { heard.shown.append(String(decoding: $0, as: UTF8.self)) }
        model.pause = 0.05
        return (model, heard)
    }
    @Test func returnTakesItAndCloses() {
        let (model, heard) = model(choice(now: "a"))
        for order: PickerOrder in [.step(1), .step(1), .use] { model.obey(order) }
        #expect(heard.used == [url("c")] && heard.left == 1 && model.applied)
        for order: PickerOrder in [.use, .step(1), .leave] { model.obey(order) }
        #expect(heard.used.count == 1 && heard.left == 1, "it is closing, so nothing counts any more")
    }
    @Test func escapeChangesNothing() {
        let (model, heard) = model(choice(now: "a"))
        for order: PickerOrder in [.last, .leave] { model.obey(order) }
        #expect(heard.used.isEmpty && heard.starred.isEmpty && heard.left == 1 && !model.applied)
    }
    @Test func theOneThatIsThereAlreadyIsNotSetAgain() {
        let (model, heard) = model(choice(now: "b"))
        model.obey(.use)
        #expect(heard.used.isEmpty && heard.left == 1 && !model.applied)
    }
    @Test func whatCannotBeUsedSaysSoAndStaysOpen() {
        let (model, heard) = model(choice(now: "a"), fails: true)
        for order: PickerOrder in [.step(1), .use] { model.obey(order) }
        #expect(heard.left == 0 && !model.applied && model.problem == "“x” is not a picture.")
        model.obey(.step(1))
        #expect(model.problem == nil)
    }
    @Test func aStarIsPassedOn() {
        let (model, heard) = model(choice(now: "b"))
        model.obey(.star)
        #expect(heard.starred == ["b"] && model.choice.starred == ["b"] && heard.left == 0)
    }
    @Test func anEmptyFolderCanOnlyBeClosed() {
        let (model, heard) = model(choice(""))
        for order: PickerOrder in [.use, .star, .step(1), .last] { model.obey(order) }
        #expect(heard.used.isEmpty && heard.starred.isEmpty && heard.left == 0)
        model.obey(.leave)
        #expect(heard.left == 1)
    }

    // MARK: its colours
    /// The bar is drawn again for each one it hears about, so it only hears about the one a person stops at.
    @Test func onlyTheLastPictureIsShownInTheBar() async {
        let (model, heard) = model(choice(now: "a"))
        for name in ["a", "b", "c", "d"] { model.found(colors: Data(name.utf8), of: url(name)) }
        for _ in 0..<3 { model.obey(.step(1)) }
        #expect(heard.shown.isEmpty)
        #expect(await wait(20) { model.settled })
        #expect(heard.shown == ["d"])
    }
    @Test func coloursThatComeLateCountOnlyForThePictureInSight() async {
        let (model, heard) = model(choice(now: "a"))
        model.obey(.step(1))
        #expect(await wait(20) { model.settled })
        model.found(colors: Data("a".utf8), of: url("a"))
        #expect(heard.shown.isEmpty)
        model.found(colors: Data("b".utf8), of: url("b"))
        #expect(heard.shown == ["b"])
    }
    /// Return may come faster than the pause. The bar then gets these colours before it is told to keep them.
    @Test func takingItShowsItsColoursAtOnce() {
        let (model, heard) = model(choice(now: "a"))
        model.found(colors: Data("b".utf8), of: url("b"))
        for order: PickerOrder in [.step(1), .use] { model.obey(order) }
        #expect(heard.shown == ["b"] && heard.left == 1)
    }

    // MARK: the settings
    @Test func theFolderIsTheOneForThisTimeOfDay() throws {
        let config = try home.config("[wallpaper]\nfolder = \"/all\"\ndark_folder = \"/dark\"")
        #expect(Wallpapers(config).folder(isDark: true).path == "/dark" && Wallpapers(config).folder(isDark: false).path == "/all")
    }
    @Test func turningAFavouriteInTheSettings() throws {
        let config = try home.config("[wallpaper]\nfavorites = [\"a.jpg\"]")
        #expect(config.favorites("wallpaper") == ["a.jpg"] && config.favorites("theme") == [])
        #expect(config.favorites("wallpaper", turning: "b.jpg") == ["a.jpg", "b.jpg"] && config.favorites("wallpaper", turning: "a.jpg") == [])
    }
}

@Suite struct TheRowOfWallpapers {
    private let row = RowShape(size: CGSize(width: 900, height: 130), ratio: 1.5)

    @Test func theChosenOneIsInTheMiddleAndShapedLikeTheScreen() {
        let box = row.box(3, at: 3)
        #expect(box == CGRect(x: 352.5, y: 0, width: 195, height: 130))
        #expect(row.box(2, at: 3).height == 130 && row.box(2, at: 3).width < box.width * 0.7)
    }
    @Test func theyNeverTouchAndNeverJump() {
        for step in 0..<60 {
            let at = 2 + Double(step) / 20
            for card in 0..<8 {
                let (one, next) = (row.box(card, at: at), row.box(card + 1, at: at))
                #expect(abs(next.minX - one.maxX - row.gap) < 0.01)
                #expect(abs(row.box(card, at: at + 0.001).minX - one.minX) < 1)
            }
        }
    }
    @Test func aFlickGoesFurtherThanASlowMove() {
        #expect(row.rest(from: 3.2, speed: 0, count: 9) == 3 && row.rest(from: 3.6, speed: 0, count: 9) == 4)
        #expect(row.rest(from: 3.2, speed: 60, count: 9) > 4 && row.rest(from: 3.2, speed: -60, count: 9) < 3)
        #expect(row.rest(from: 7.9, speed: 900, count: 9) == 8 && row.rest(from: 0.1, speed: -900, count: 9) == 0)
    }
    /// Only what can be seen is made and kept, however many pictures there are.
    @Test func onlyThoseInSightCount() {
        #expect(row.near(250, count: 500).count < 24 && row.near(250, count: 500).contains(250))
        #expect(row.near(0, count: 2) == 0..<2 && row.near(0, count: 0).isEmpty)
        #expect(row.box(row.near(250, count: 500).upperBound, at: 250).minX > 900, "nothing in sight is left out")
    }
    /// The controls keep clear of the bar, wherever it is, and of the notch.
    @Test func theBarStaysFree() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
        func room(_ edge: String, _ bar: CGRect) -> CGRect { PickerStage.room(on: screen, notch: 38, bar: bar, edge: edge) }
        #expect(room("top", CGRect(x: 0, y: 860, width: 1500, height: 40)) == CGRect(x: 0, y: 0, width: 1500, height: 860))
        #expect(room("bottom", CGRect(x: 0, y: 8, width: 1500, height: 30)) == CGRect(x: 0, y: 38, width: 1500, height: 824))
        #expect(room("left", CGRect(x: 0, y: 0, width: 40, height: 862)) == CGRect(x: 40, y: 0, width: 1460, height: 862))
        #expect(room("right", CGRect(x: 1460, y: 0, width: 40, height: 862)) == CGRect(x: 0, y: 0, width: 1460, height: 862))
        #expect(room("top", .zero) == CGRect(x: 0, y: 0, width: 1500, height: 862), "there is no bar")
    }
}
