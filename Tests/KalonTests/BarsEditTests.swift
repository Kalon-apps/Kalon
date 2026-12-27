import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// The settings app with more than one bar.
@MainActor @Suite(.serialized) struct EditingSeveralBars {
    let home = Home("# mine\n[bar]\nleft = [\"clock\", \"sys\"]\ncenter = []\nright = [\"battery\"]\nthickness = 40\nwm_gap = 9\n[group.sys]\nwidgets = [\"volume\", \"wifi\"]\n")
    private func model() -> SettingsModel { SettingsModel(file: home.file) }
    private func side(_ model: SettingsModel, _ bar: String, _ name: String) -> String {
        (model.config.bar(bar)?.root.get(["bar", name]) as? [Any] ?? ["?"]).compactMap { $0 as? String }.joined(separator: " ")
    }

    @Test func aNewBarWorksAtOnceAndIsOneStep() throws {
        let model = model()
        let start = home.text()
        #expect(!model.hasSeveralBars && model.bar == .bar)
        model.addBar()
        #expect(model.config.names == ["main", "left-bar"] && model.picked == "left-bar" && model.problem == nil)
        #expect(model.shown.str("bar", "position") == "left" && Bars.title(model.picked) == "Left bar")
        #expect(side(model, "left-bar", "left") == "workspaces" && side(model, "left-bar", "right") == "control", "those that are in no bar yet")
        model.addBar()
        #expect(model.shown.str("bar", "position") == "bottom" && model.picked == "bottom-bar")
        for _ in 0..<3 { model.addBar() }
        #expect(model.config.names == ["main", "left-bar", "bottom-bar", "right-bar", "left-bar-2", "left-bar-3"])
        for _ in 0..<5 { model.undo() }
        #expect(home.text() == start && model.picked == "main")
    }
    /// With most of them in a bar already, one that is left must not come twice.
    @Test func aNewBarHasTwoDifferentWidgets() {
        let useful = ["workspaces", "clock", "control", "notifications", "session"]
        for free in useful {
            home.write("[bar]\nleft = \(TomlEdit.literal(useful.filter { $0 != free } as [Any]))\ncenter = []\nright = []\n")
            let model = model()
            model.addBar()
            let two = model.shown.widgets
            #expect(two.count == 2 && two[0] == free && two[1] != free, "\(two)")
        }
    }
    @Test func everythingBelongsToThePickedBar() {
        let model = model()
        model.addBar()
        model.set(model.bar, "thickness", 26.0)
        model.move("w:clock", to: .before("w:workspaces"))
        model.add("clock")
        #expect(side(model, "left-bar", "left") == "clock workspaces clock-1" && side(model, "main", "left") == "clock sys")
        #expect(model.config.num("bar", "thickness") == 40 && model.shown.num("bar", "thickness") == 26)
        model.set(model.bar, "thickness", nil)
        #expect(model.shown.num("bar", "thickness") == 40 && model.config.user.get(["bars", "left-bar", "thickness"]) == nil)
        model.picked = "main"
        #expect(model.lanes()["left"]?.map(\.id) == ["w:clock", "g:sys"])
    }
    @Test func whatAValueComesFrom() throws {
        let model = model()
        model.addBar()
        let thickness = try #require(SettingsList.of("bars").first { $0.key == "thickness" })
        #expect(model.own(model.bar, "thickness") == nil && model.inherited(model.bar, thickness) as? Double == 40)
    }
    @Test func aWidgetGoesToAnotherBar() {
        let model = model()
        model.addBar()
        model.picked = "main"
        model.move("w:battery", to: .bar("left-bar"))
        #expect(side(model, "main", "right") == "" && side(model, "left-bar", "right") == "control battery")
        model.move("g:sys", to: .bar("left-bar"))
        #expect(side(model, "main", "left") == "clock" && side(model, "left-bar", "right") == "control battery sys")
        #expect(model.config.root.get(["group", "sys", "widgets"]) as? [String] == ["volume", "wifi"])
        model.move("w:session", to: .bar("left-bar"))
        #expect(side(model, "left-bar", "right") == "control battery sys session", "one that was in no bar")
        model.move("w:clock", to: .bar("main"))
        #expect(side(model, "main", "left") == "clock", "dropped on its own bar it stays")
        let before = home.text()
        model.undo()
        #expect(side(model, "left-bar", "right") == "control battery sys" && home.text() != before)
    }
    @Test func droppedOnABarsPicture() {
        let frames = ["lanes": CGRect(x: 0, y: 100, width: 300, height: 200), "bar:side": CGRect(x: 0, y: 0, width: 80, height: 50)]
        let lanes = Dictionary(uniqueKeysWithValues: SettingsModel.sides.map { ($0, [SettingsModel.Entry]()) })
        #expect(SettingsModel.place(of: "w:clock", at: CGPoint(x: 20, y: 20), in: lanes, frames) == .bar("side"))
        #expect(SettingsModel.place(of: "w:clock", at: CGPoint(x: 120, y: 20), in: lanes, frames) == nil)
    }
    @Test func aNewNameKeepsItsPlaceAndNotes() {
        home.write(home.text()! + "\n# near my hand\n[bars.side]  # yes\ngap = 3\n[bars.low]\nposition = \"bottom\"\n")
        let model = model()
        model.renameBar("side", "My Dock")
        #expect(home.text()!.contains("# near my hand\n[bars.\"My Dock\"]  # yes\ngap = 3\n") && model.config.names == ["main", "My Dock", "low"])
        #expect(model.picked == "My Dock" && model.problem == nil)
        for bad in ["low", "LOW", "main", "a/b", ""] {
            model.note = nil
            model.renameBar("My Dock", bad)
            #expect(model.note != nil && model.config.names == ["main", "My Dock", "low"], "\(bad)")
        }
    }
    @Test(arguments: ["bars.side.gap = 3\nbars.side.position = \"left\"\n", "bars = { side = { gap = 3, position = \"left\" } }\n", "[bars]\nside = { gap = 3, position = \"left\" }\n"])
    func aNewNameHoweverItWasWritten(_ text: String) throws {
        let table = try Toml.parse(TomlEdit.rename(text, ["bars", "side"], to: "low"))
        #expect(TomlEdit.literal(table) == #"{ bars = { low = { gap = 3, position = "left" } } }"#)
    }
    @Test func aCopyHasEverythingAndIsItsOwn() {
        let model = model()
        model.duplicateBar("main")
        #expect(model.picked == "main-copy" && model.problem == nil && side(model, "main-copy", "left") == "clock sys-copy" && side(model, "main-copy", "center") == "")
        #expect(model.config.user.get(["bars", "main-copy", "wm_gap"]) == nil, "what is about all bars is not copied")
        model.set(model.bar, "thickness", 24.0)
        model.duplicateBar("main-copy")
        #expect(model.shown.num("bar", "thickness") == 24 && model.config.num("bar", "thickness") == 40)
    }
    /// Whatever is done to one of the two, the other is as it was.
    @Test func nothingLeadsFromACopyToItsBar() {
        home.write(home.text()! + "gap = 5\n[bars.low]\nposition = \"bottom\"\nleft = [\"sys\", [\"music\", \"session\"]]\n")
        let model = model()
        for name in ["main", "low"] {
            model.duplicateBar(name)
            let bar = model.config.bar(name)!
            #expect(model.shown.widgets == bar.widgets && model.shown.str("bar", "position") == bar.str("bar", "position") && model.problem == nil)
            #expect(Set(model.shown.groupOf.values).isDisjoint(with: bar.groupOf.values) && model.config.root.get(["group", "sys-copy", "gap"]) as? Double == 5)
            let there = bar.widgets
            for widget in model.shown.widgets { model.move("w:" + widget, to: .out) }
            #expect(model.shown.widgets == [] && model.config.bar(name)?.widgets == there)
        }
        model.picked = "main"
        model.set(model.bar, "position", "right")
        #expect(model.config.bar("main-copy")?.str("bar", "position") == "top" && model.config.bar("low-copy")?.str("bar", "position") == "bottom")
        #expect(Set(model.config.names) == ["main", "low", "main-copy", "low-copy"])
    }
    /// It is for all bars. Where it is chosen it shows as it is meant, and the note says which bars lost or kept something.
    @Test func aLookTakesOutTheShapeOfThePickedBar() {
        let sections = "[bar]\nradius = 9\n[bars.side]\nposition = \"left\"\nradius = 7\nthickness = 30\n[bars.low]\nradius = 5\n[bars.other]\nauto_hide = true\n"
        func choose(_ bar: String, _ text: String = sections) -> SettingsModel {
            home.write(text)
            let model = self.model()
            model.store = Project.store
            model.picked = bar
            model.use(look: "islands")
            return model
        }
        func radius(_ model: SettingsModel, _ bar: String) -> Any? { model.config.user.get(Bars.section(bar) + ["radius"]) }
        var model = choose("side")
        #expect(radius(model, "main") == nil && radius(model, "side") == nil && radius(model, "low") as? Double == 5)
        #expect(model.config.bar("side")?.str("bar", "position") == "left" && model.config.str("bar", "look") == "islands")
        #expect(model.shown.root.get(["bar", "radius"]) as? Double == model.config.base.get(["bar", "radius"]) as? Double)
        #expect(model.note == "Your own changes to the shape and colours of the main bar and the side bar were taken out, so that this look shows as it is meant. Undo brings them back. The low bar keeps its own.")
        model.undo()
        #expect(home.text() == sections)
        model = choose("main")
        #expect(radius(model, "main") == nil && radius(model, "side") as? Double == 7)
        #expect(model.note?.contains("colours of the main bar were taken out") == true && model.note?.hasSuffix("The side bar and the low bar keep their own.") == true)
        model = choose("side", "[bars.side]\nradius = 7\n")
        #expect(model.note?.contains("colours of the side bar were taken out") == true && model.note?.contains("keep") == false)
        #expect(model.config.names == ["main", "side"], "it is still there")
        model = choose("main", "[bar]\nradius = 9\n")
        #expect(model.note?.contains("shape and colours were taken out") == true)
    }
    @Test func offAndOnAndGone() {
        let model = model()
        model.addBar()
        let with = home.text()
        model.switchBar("left-bar", on: false)
        #expect(!model.shown.flag("bar", "enabled") && model.config.inUse == ["clock", "volume", "wifi", "battery"])
        model.switchBar("left-bar", on: true)
        #expect(home.text() == with)
        model.switchBar("main", on: false)
        #expect(!model.config.flag("bar", "enabled") && model.config.inUse == ["workspaces", "control"])
        model.switchBar("main", on: true)
        model.deleteBar("left-bar")
        #expect(model.config.names == ["main"] && model.picked == "main" && !home.text()!.contains("bars"))
        model.undo()
        #expect(home.text() == with && model.config.names.count == 2)
        model.deleteBar("main")
        #expect(home.text() == with)
    }
    /// Groups without a name are in both bars. Each keeps its widgets, whatever is moved.
    @Test func noWidgetIsLostWhenGroupsHaveNoName() {
        home.write("[bar]\nleft = [[\"clock\", \"battery\"], \"music\"]\ncenter = []\nright = []\n[bars.side]\nleft = [[\"wifi\", \"volume\"]]\nright = [\"session\"]\n")
        let start = home.text()!
        for step in ["w:music to side", "g:group-1 to side", "w:clock to side", "g:group-2 to main", "group music", "group session", "w:wifi out"] {
            home.write(start)
            let model = model()
            let words = step.split(separator: " ").map(String.init)
            model.picked = ["g:group-2 to main", "group session", "w:wifi out"].contains(step) ? "side" : "main"
            switch words[0] {
            case "group": model.group(words[1])
            default: model.move(words[0], to: words[1] == "out" ? .out : .bar(words[2]))
            }
            let all = model.config.bars.flatMap(\.widgets).sorted()
            #expect(all == ["battery", "clock", "music", "session", "volume", "wifi"].filter { step != "w:wifi out" || $0 != "wifi" }, "\(step): \(home.text()!)")
        }
    }
    /// The last setting of a bar takes its name out of the file. The bar stays, however it was written.
    @Test(arguments: [("[bars]\nside.enabled = false\n", "enabled"), ("[bars]\nside = { gap = 3 }\n", "gap"), ("bars.side.gap = 3\n", "gap"), ("[bars.side]\ngap = 3\n", "gap")])
    func aBarWithNothingLeftToSayStays(_ text: String, _ key: String) {
        home.write(text)
        let model = model()
        #expect(model.config.names == ["main", "side"])
        if key == "enabled" { model.switchBar("side", on: true) } else { model.set(.bars("side"), key, nil) }
        #expect(model.config.names == ["main", "side"] && model.config.bar("side")?.flag("bar", "enabled") == true && model.problem == nil, "\(home.text()!)")
        #expect(model.own(.bars("side"), "gap") == nil && model.note == nil)
    }
    /// A group described once may be in several bars.
    @Test func whatAnotherBarStillUsesStays() {
        home.write(home.text()! + "[bars.side]\nleft = [\"sys\", \"clock-1\"]\n[widget.clock-1]\ntype = \"clock\"\n")
        let model = model()
        model.ungroup("sys")
        #expect(side(model, "main", "left") == "clock volume wifi" && model.config.bar("side")?.widgets == ["volume", "wifi", "clock-1"])
        model.picked = "side"
        model.ungroup("sys")
        #expect(model.config.root.get(["group", "sys"]) == nil)
        model.picked = "main"
        #expect(model.placed == ["clock", "volume", "wifi", "battery", "clock-1"] && !model.available.contains("clock"))
        model.delete("clock-1")
        #expect(model.problem == nil && side(model, "side", "left") == "volume wifi", "gone from every bar")
    }
}

/// Searching and changing by words, when a setting is there once for each bar.
@MainActor @Suite(.serialized) struct FindingTheRightBar {
    let home = Home("[bar]\nleft = [\"clock\"]\ncenter = []\nright = []\n[bars.side]\nposition = \"left\"\nleft = [\"music\"]\n[bars.left-bar]\nleft = [\"wifi\"]\n")
    private func now(_ model: SettingsModel, _ path: String...) -> Any? { model.config.user.get(path) }

    @Test func aResultSaysWhichBar() throws {
        let model = SettingsModel(file: home.file)
        let places = model.find("thickness").found.map(\.place)
        #expect(Array(places.prefix(3)) == ["Main bar", "Side bar", "Left bar"], "\(places)")
        let side = try #require(model.find("side bar thickness").found.first)
        #expect(side.place == "Side bar" && side.items[0].t == .bars("side"))
        #expect(model.find("space between bar and windows").found.first?.place == "All bars")
        model.open(side.open)
        #expect(model.page == "look" && model.picked == "side" && model.lookPart == "bar")
        #expect(model.find("left bar").jumps.contains { $0.open == "bar.left-bar" })
        model.open("bar.left-bar")
        #expect(model.page == "bar" && model.picked == "left-bar")
    }
    /// From a menu or the search the page shows the bar with the widget. On the page itself the picked bar stays.
    @Test func openingAWidgetPicksItsBar() {
        let model = SettingsModel(file: home.file)
        model.open("look")
        model.open("widget.music")
        #expect(model.picked == "side" && model.widget == "widget.music")
        model.open("widget.clock")
        #expect(model.picked == "side")
        model.query = "clock"
        model.open("widget.clock")
        #expect(model.picked == "main")
    }
    @Test func changingOneByWords() {
        let model = SettingsModel(file: home.file)
        #expect(model.change("side bar thickness 30") == "Side bar · Thickness: 32 → 30" && now(model, "bars", "side", "thickness") as? Double == 30)
        #expect(model.change("thickness 44") != nil && now(model, "bar", "thickness") as? Double == 44, "without a name it is the main one")
        #expect(model.change("main bar gap 5") != nil && now(model, "bar", "gap") as? Double == 5)
        #expect(model.change("left bar top gap 7") != nil && now(model, "bars", "left-bar", "margin") as? Double == 7)
        #expect(model.change("side bar edge right") != nil && now(model, "bars", "side", "position") as? String == "right")
        #expect(model.change("left bar bottom") != nil && now(model, "bars", "left-bar", "position") as? String == "bottom")
        #expect(model.change("side bar off") != nil && now(model, "bars", "side", "enabled") as? Bool == false)
        #expect(model.change("side bar on") != nil && now(model, "bars", "side", "enabled") == nil)
        #expect(model.change("side bar screen edge left") != nil && now(model, "bars", "side", "position") as? String == "left")
        #expect(model.change("edge left") != nil && now(model, "bar", "position") as? String == "left")
        #expect(model.config.problems == [])
    }
    /// One command for each bar that is on, whatever script its name is in.
    @Test func theLauncherHidesEachBarByItself() {
        func toggles(_ text: String) -> Set<String> {
            home.write(text)
            let model = SettingsModel(file: home.file)
            let all = model.actionCommands(program: "/kalon", icon: "", beside: Project.store)
            #expect(all.keys.allSatisfy { $0.allSatisfy(\.isASCII) })
            return Set(model.config.names.filter { name in all.values.contains { $0.contains("\"bar.toggle.\(name)\"") } })
        }
        #expect(toggles("[bar]\n[bars.\"左\"]\n[bars.\"右\"]\n[bars.\"б\"]\n") == ["main", "左", "右", "б"])
        #expect(toggles("[bar]\n[bars.side]\n[bars.low]\nenabled = false\n") == ["main", "side"])
        #expect(toggles("[bar]\n[bars.side]\nenabled = false\n") == [], "the command for all bars is enough")
    }
    @Test func theLauncherHasTheSettingsOfEachBar() {
        let all = SettingsModel(file: home.file).commands(program: "/kalon", icon: "")
        #expect(all.values.contains { $0.contains("\"bars.side.thickness\"") && $0.contains("Side bar: Thickness") })
        #expect(all.values.contains { $0.contains("\"bar.thickness\"") } && !all.values.contains { $0.contains("bars.side.wm_gap") })
    }
}

@Suite struct ChoosingScreens {
    @Test func oneMoreOrLess() {
        func turned(_ name: String, _ wish: [String]) -> String { TomlEdit.literal(ScreensControl.turned(name, in: wish)) }
        #expect(turned("Dell U2720Q", ["all"]) == #""Dell U2720Q""# && turned("LG", ["main"]) == #""LG""#)
        #expect(turned("LG", ["Dell"]) == #"["Dell", "LG"]"# && turned("Dell U2720Q", ["Dell", "LG"]) == #""LG""#, "a part of the name is that screen")
        #expect(turned("LG", ["LG"]) == #""all""#)
        #expect([["all"], ["main"], ["LG"], ["LG", "Dell"], []].map(ScreensControl.title) == ["All screens", "Main screen", "LG", "2 screens", "No screen"])
    }
}

/// The real page in a window nobody sees, with the pointer.
@MainActor @Suite(.serialized) final class DraggingOnThePage {
    /// Dark like the tests that look at colours meanwhile, because all share them.
    private let home = Home("[theme]\nmode = \"dark\"\n[bar]\nleft = []\ncenter = []\nright = [\"battery\"]\n[bars.side]\nposition = \"left\"\n")
    private let model: SettingsModel
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 900), styleMask: .borderless, backing: .buffered, defer: false)
    /// The widget is looked for in these rows from below, because the text of the page decides where it is.
    private let rows = Array(stride(from: 450.0, to: 370, by: -20))
    private var main: [String] { model.config.widgets }
    private var side: [String] { model.config.bar("side")?.widgets ?? [] }

    init() async throws {
        model = SettingsModel(file: home.file)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VStack(alignment: .leading, spacing: 20) { BarPage(m: model) }.frame(width: 800, height: 900, alignment: .top))
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(400))
    }
    private func send(_ kind: NSEvent.EventType, _ spot: CGPoint) async throws {
        window.sendEvent(
            NSEvent.mouseEvent(
                with: kind, location: NSPoint(x: spot.x, y: 900 - spot.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        try await Task.sleep(for: .milliseconds(15))
    }
    /// From one spot past the others to the last.
    private func drag(_ way: CGPoint...) async throws {
        try await send(.leftMouseDown, way[0])
        for (from, to) in zip(way, way.dropFirst()) {
            for share in [0.1, 0.5, 0.9, 1] {
                try await send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
            }
        }
        try await send(.leftMouseUp, way.last!)
        try await Task.sleep(for: .milliseconds(300))
    }
    private func widget(_ y: Double) -> CGPoint { CGPoint(x: 660, y: y) }
    private let mainPicture = CGPoint(x: 46, y: 50), sidePicture = CGPoint(x: 150, y: 50)

    @Test func aWidgetLetGoOnAPictureIsInThatBar() async throws {
        defer { window.close() }
        // First onto the picked bar, where nothing happens.
        for y in rows { try await drag(widget(y), mainPicture) }
        #expect(main == ["battery"] && side == [] && model.picked == "main")
        for y in rows where side.isEmpty { try await drag(widget(y), sidePicture) }
        #expect(main == [] && side == ["battery"])
        try await send(.leftMouseDown, sidePicture)
        try await send(.leftMouseUp, sidePicture)
        #expect(await wait(1) { model.picked == "side" }, "and a click picks the bar")
    }
    /// The place it had on the way must not be remembered as where it is.
    @Test(arguments: [CGPoint(x: 660, y: 720), CGPoint(x: 140, y: 480)]) func whatWasElsewhereAndBackCanBePickedUpAgain(_ elsewhere: CGPoint) async throws {
        defer { window.close() }
        for y in rows { try await drag(widget(y), elsewhere, widget(y)) }
        #expect(main == ["battery"] && home.text()?.contains("right = [\"battery\"]") == true, "it is where it was")
        for y in rows where side.isEmpty { try await drag(widget(y), sidePicture) }
        #expect(side == ["battery"])
    }
}

/// Many words mean a screen: its brightness, whether it sleeps, its edge. Only a screen that is there may become the place of a bar.
@MainActor @Suite(.serialized) struct WordsAboutScreens {
    private let home = Home("[bar]\nleft = [\"clock\"]\n")
    private var model: SettingsModel { SettingsModel(file: home.file) }
    private func screens() -> Any? { model.config.user.get(["bar", "screens"]) }

    @Test(arguments: [
        "display brightness 50", "monitor off", "display sleep", "screens of all", "screen brightness 40", "display time", "screen on", "screens nowhere",
        "bar screens brightness", "screens a",
    ])
    func otherWordsLeaveTheBarWhereItIs(_ words: String) {
        _ = model.change(words)
        #expect(screens() == nil && model.config.str("bar", "position") == "top", "\(home.text() ?? "")")
    }
    @Test(arguments: ["screen left", "screen edge left", "screens lef", "edge left", "position left"]) func anEdgeIsAnEdge(_ words: String) {
        #expect(model.change(words) == "The bar is at the left." && screens() == nil && model.config.str("bar", "position") == "left")
    }
    @Test func aScreenByItsNameOrOneInTheFile() throws {
        let real = try #require(NSScreen.screens.first?.localizedName)
        let word = try #require(real.split(separator: " ").first).lowercased()
        #expect(model.change("screens main") != nil && screens() as? String == "main")
        #expect(model.change("screens \(word)") != nil && screens() as? String == real)
        #expect(model.set("bar.screens", to: "Attic") == "Whole bar · Screens: all, main, or names of screens." && screens() as? String == real)
        home.write("[bar]\nscreens = [\"Attic\", \"main\"]\n")
        #expect(model.change("screens attic") != nil && screens() as? String == "Attic", "it is only unplugged")
        #expect(model.change("screens Main, attic") != nil && screens() as? [String] == ["main", "Attic"])
        #expect(model.config.problems == [])
    }
    @Test func whichScreenIsMeant() {
        let here = ["Built-in Retina Display", "DELL U2720Q", "DELL P2419H"]
        func called(_ typed: String) -> String? { Screens.called(typed, in: here) }
        #expect(called("retina") == here[0] && called("dell u27") == here[1] && called("Built-in") == here[0])
        #expect(called("dell") == nil && called("u") == nil && called("play") == nil && called("off") == nil)
    }
}
