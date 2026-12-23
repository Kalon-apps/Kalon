import AppKit
import Testing

@testable import Kalon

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
        #expect(order(123) == .move(.left) && order(124) == .move(.right) && order(126) == .move(.up) && order(125) == .move(.down))
        #expect(order(4, "h") == .move(.left) && order(37, "l") == .move(.right) && order(40, "k") == .move(.up) && order(38, "j") == .move(.down))
        #expect(order(36) == .use && order(76) == .use && order(49, " ") == .look && order(48) == .turn && order(53) == .back && order(1, "s") == .star && order(43, ",") == .settings)
        #expect(order(115) == .first && order(119) == .last && order(0, "a") == nil)
        #expect(PickerOrder.move(.up).repeats && !PickerOrder.use.repeats && !PickerOrder.turn.repeats, "a key held down moves on, and does nothing else twice")
    }

    // MARK: taking it, or not
    private final class Screen: PickerScreen {
        var said: [String] = [], model: PickerModel!
        /// Tiles in rows of three.
        func next(_ way: Way) -> Int? {
            let new = model.choice.index + [.left: -1, .right: 1, .up: -3, .down: 3][way]!
            return model.choice.pictures.indices.contains(new) ? new : nil
        }
        func moved() { said.append("moved") }
        func starred() { said.append("starred") }
        func turned() { said.append("turned") }
        func previewed() { said.append("previewed") }
        func take() { said.append("take") }
        func leave() { said.append("leave") }
    }
    private final class Heard { var used: [URL] = [], starred: [String] = [], looks: [String] = [], settings = 0 }
    private func open(_ choice: WallpaperChoice, look: String = "honeycomb", fails: Bool = false) -> (PickerModel, Heard, Screen) {
        let (heard, screen) = (Heard(), Screen())
        let model = PickerModel(
            choice, look: look, folder: home.folder,
            .init(
                apply: {
                    if fails { throw Template.Problem(what: "“x” is not a picture.") }
                    heard.used.append($0)
                }, star: { heard.starred.append($0) }, look: { heard.looks.append($0) }, settings: { heard.settings += 1 }))
        model.screen = screen
        screen.model = model
        return (model, heard, screen)
    }
    /// The picture spreads over the screen first. Only when it covers everything the real one changes.
    @Test func aTileIsTakenAtOnce() {
        let (model, heard, screen) = open(choice(now: "a"))
        for order: PickerOrder in [.go(2), .use] { model.obey(order) }
        #expect(screen.said == ["moved", "take"] && heard.used.isEmpty)
        for order: PickerOrder in [.use, .move(.right), .turn, .back] { model.obey(order) }
        #expect(screen.said.count == 2 && model.choice.index == 2, "nothing counts any more")
        model.finish()
        #expect(heard.used == [url("c")] && screen.said.last == "leave" && model.applied)
        model.finish()
        model.end()
        #expect(heard.used.count == 1)
    }
    /// The bar's shortcut may close it while the circle grows. The person did click.
    @Test func whatWasTakenCountsThoughItIsClosedMeanwhile() {
        let (model, heard, _) = open(choice(now: "a"))
        for order: PickerOrder in [.go(1), .use] { model.obey(order) }
        model.end()
        #expect(heard.used == [url("b")] && model.applied)
    }
    @Test func escapeChangesNothing() {
        let (model, heard, screen) = open(choice(now: "a"))
        for order: PickerOrder in [.last, .back] { model.obey(order) }
        model.end()
        #expect(heard.used.isEmpty && heard.starred.isEmpty && screen.said == ["moved", "leave"] && !model.applied)
    }
    @Test func aPreviewCanBeLeftOrTaken() {
        let (model, heard, screen) = open(choice(now: "a"))
        for order: PickerOrder in [.go(1), .look, .move(.right), .move(.down), .turn] { model.obey(order) }
        #expect(model.mode == .preview && model.choice.chosen == url("c") && model.look == "honeycomb", "only left and right mean something there")
        model.obey(.back)
        #expect(model.mode == .tiles && model.choice.chosen == url("c") && !screen.said.contains("leave"))
        for order: PickerOrder in [.look, .look] { model.obey(order) }
        #expect(model.mode == .tiles, "Space shows it and hides it")
        for order: PickerOrder in [.look, .use] { model.obey(order) }
        model.finish()
        #expect(heard.used == [url("c")] && screen.said == ["moved", "previewed", "moved"] + Array(repeating: "previewed", count: 4) + ["take", "leave"])
    }
    @Test func inAPreviewLeftAndRightGoThroughAllOfThem() {
        let (model, _, _) = open(choice(now: "c"))
        for order: PickerOrder in [.look, .move(.right), .move(.right)] { model.obey(order) }
        #expect(model.choice.chosen == url("d"), "it stops at the end")
        for _ in 0..<2 { model.obey(.move(.left)) }
        #expect(model.choice.chosen == url("b"))
    }
    @Test func theOneThatIsThereAlreadyIsNotSetAgain() {
        let (model, heard, screen) = open(choice(now: "b"))
        model.obey(.use)
        model.finish()
        #expect(heard.used.isEmpty && screen.said == ["take", "leave"] && !model.applied)
    }
    @Test func whatCannotBeUsedSaysSoAndStaysOpen() {
        let (model, _, screen) = open(choice(now: "a"), fails: true)
        for order: PickerOrder in [.go(1), .use] { model.obey(order) }
        model.finish()
        #expect(screen.said == ["moved", "take", "previewed"] && model.mode == .tiles && !model.applied && model.problem == "“x” is not a picture.")
        model.obey(.go(2))
        #expect(model.problem == nil)
        model.obey(.look)
        model.failed("no")
        #expect(model.mode == .tiles && model.problem == "no", "and so does a preview that cannot be read")
    }
    @Test func aStarIsPassedOn() {
        let (model, heard, screen) = open(choice(now: "b"))
        model.obey(.star)
        #expect(heard.starred == ["b"] && model.choice.starred == ["b"] && screen.said == ["starred"])
    }
    @Test func tabGoesThroughTheLooksAndKeepsEach() {
        let (model, heard, screen) = open(choice(now: "b"), look: "nonsense")
        #expect(model.look == "honeycomb")
        for _ in PickerLooks.all { model.obey(.turn) }
        #expect(heard.looks == ["depth", "slices", "wall", "honeycomb"] && model.look == "honeycomb" && screen.said.filter { $0 == "turned" }.count == 4)
        #expect(model.choice.chosen == url("b"))
    }
    /// Its settings are one key away, also while one picture is large and when there is none at all.
    @Test func aCommaOpensItsSettings() {
        for before: [PickerOrder] in [[], [.look]] {
            let (model, heard, _) = open(choice(now: "b"))
            for order in before + [.settings] { model.obey(order) }
            #expect(heard.settings == 1 && heard.used.isEmpty)
        }
        let (empty, heard, _) = open(choice(""))
        empty.obey(.settings)
        #expect(heard.settings == 1)
        let (taking, busy, _) = open(choice(now: "a"))
        for order: PickerOrder in [.go(1), .use, .settings] { taking.obey(order) }
        #expect(busy.settings == 0, "the picture is on its way to the desktop")
    }
    @Test func anEmptyFolderCanOnlyBeClosed() {
        let (model, heard, screen) = open(choice(""))
        for order: PickerOrder in [.use, .star, .look, .move(.right), .last] { model.obey(order) }
        #expect(heard.used.isEmpty && heard.starred.isEmpty && screen.said.isEmpty)
        model.obey(.back)
        #expect(screen.said == ["leave"])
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

@Suite struct RoomForThePicker {
    /// The controls keep clear of the bar, wherever it is, and of the notch.
    @Test func theBarStaysFree() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
        func room(_ edge: String, _ bar: CGRect) -> CGRect { Standing.free(screen, notch: 38, [Standing(frame: bar, edge: edge)]) }
        #expect(room("top", CGRect(x: 0, y: 860, width: 1500, height: 40)) == CGRect(x: 0, y: 0, width: 1500, height: 860))
        #expect(room("bottom", CGRect(x: 0, y: 8, width: 1500, height: 30)) == CGRect(x: 0, y: 38, width: 1500, height: 824))
        #expect(room("left", CGRect(x: 0, y: 0, width: 40, height: 862)) == CGRect(x: 40, y: 0, width: 1460, height: 862))
        #expect(room("right", CGRect(x: 1460, y: 0, width: 40, height: 862)) == CGRect(x: 0, y: 0, width: 1460, height: 862))
        #expect(room("top", .zero) == CGRect(x: 0, y: 0, width: 1500, height: 862), "there is no bar")
    }
}
