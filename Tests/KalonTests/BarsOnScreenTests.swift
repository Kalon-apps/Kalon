import AppKit
import Testing

@testable import Kalon

/// Real bars in real windows that nobody sees.
@MainActor @Suite(.serialized) struct BarsOnTheScreen {
    private let home = Home(), screen: NSScreen
    init() throws {
        Rehearsal.unseen = true
        screen = try #require(NSScreen.screens.first)
    }
    private func bars(_ text: String, after old: [Bar] = [], problem: String? = nil) throws -> [Bar] {
        let config = try home.config(text)
        var old = old
        let new = Bar.all(config, Theme(config: config), problem: problem, on: [screen], after: &old)
        old.forEach { $0.remove() }
        return new
    }
    private static let two = """
        [bar]
        left = ["clock"]
        center = []
        right = ["battery"]
        [bars.side]
        position = "left"
        background = "primary"
        thickness = 30
        left = ["clock", "session"]
        """

    @Test func eachHasItsOwnPlaceWidgetsAndLook() throws {
        let all = try bars(Self.two)
        defer { all.forEach { $0.remove() } }
        #expect(all.map(\.name) == ["main", "side"] && all.map(\.position) == ["top", "left"])
        #expect(all.map { $0.widgets.map(\.name) } == [["clock", "battery"], ["clock", "session"]])
        #expect(all[1].panel.frame.width == 36 && !all[0].panel.frame.intersects(all[1].panel.frame))
        #expect(all[1].panel.frame.maxY == screen.frame.maxY - max(32, screen.safeAreaInsets.top))
        #expect(all[0].look.config.str("bar", "background") == "surface" && all[1].look.config.str("bar", "background") == "primary")
        #expect(all.allSatisfy { !$0.panel.isMovable })
    }
    @Test func aBarThatIsOffOrForAnotherScreenIsNotThere() throws {
        #expect(try bars("[bar]\nenabled = false\n").isEmpty)
        let all = try bars("[bar]\nenabled = false\n[bars.a]\nleft = [\"clock\"]\n[bars.b]\nscreens = \"A screen nobody has\"\n")
        defer { all.forEach { $0.remove() } }
        #expect(all.map(\.name) == ["a"])
    }
    /// The bar on the display that a window covers goes, unless it is wanted over full screen apps too.
    @Test func aBarMakesWayOnTheCoveredDisplay() throws {
        let number = try #require(screen.number)
        let all = try bars("[bar]\nleft = [\"clock\"]\n[bars.side]\nposition = \"left\"\nleft = [\"clock\"]\nfullscreen = true\n")
        defer { all.forEach { $0.remove() } }
        #expect(all.map { $0.makesWay(for: [number]) } == [true, false])
        #expect(all.allSatisfy { !$0.makesWay(for: []) && !$0.makesWay(for: [number + 1]) })
    }
    /// Changing one leaves the window of the other, and its own, where they are.
    @Test func aChangeKeepsTheWindows() throws {
        let first = try bars(Self.two)
        let next = try bars(Self.two.replacingOccurrences(of: "session", with: "wifi"), after: first)
        defer { next.forEach { $0.remove() } }
        #expect(next[0].panel === first[0].panel && next[1].panel === first[1].panel && next[1].widgets.map(\.name) == ["clock", "wifi"])
    }
    @Test func aMistakeIsSaidOnce() throws {
        let all = try bars(Self.two, problem: "a mistake")
        defer { all.forEach { $0.remove() } }
        #expect(all.map { $0.widgets.filter { $0.name == "error" }.count } == [1, 0] && ProblemKind.problem == "a mistake")
    }
    /// The words about a mistake are where they can be seen: not in a bar that is hidden, nor in one that hides by itself while another stands.
    @Test func aMistakeIsSaidWhereItIsSeen() throws {
        let config = try home.config("[bar]\nauto_hide = true\n[bars.a]\nposition = \"left\"\nauto_hide = false\n[bars.b]\nposition = \"right\"\nauto_hide = false\n")
        func teller(_ hidden: Set<String>) -> [String] {
            var none: [Bar] = []
            let all = Bar.all(config, Theme(config: config), problem: "a mistake", on: [screen], hidden: hidden, after: &none)
            defer { all.forEach { $0.remove() } }
            return all.filter { $0.widgets.contains { $0.name == "error" } }.map(\.name)
        }
        #expect(teller([]) == ["a"] && teller(["a"]) == ["b"] && teller(["a", "b"]) == ["main"] && teller(["main", "a", "b"]) == ["main"])
    }
    /// It slides past the bar that stands at its edge to the edge itself, and must not take the clicks meant for that one.
    @Test func aHidingBarWaitsAtTheEdgeBehindTheOneThatStands() throws {
        let all = try bars("[bar]\n[bars.more]\nauto_hide = true\nthickness = 28\nleft = [\"clock\"]\n")
        defer { all.forEach { $0.remove() } }
        #expect(all[1].panel.frame.minY == screen.frame.maxY - 2 && all[1].panel.frame.height == 28)
        #expect(all[1].panel.level.rawValue < all[0].panel.level.rawValue, "whichever came forward last")
        let order = NSWindow.windowNumbers(options: [.allSpaces]) ?? []
        if let one = order.firstIndex(of: all[0].panel.windowNumber as NSNumber), let two = order.firstIndex(of: all[1].panel.windowNumber as NSNumber) {
            #expect(one < two, "the standing one is in front")
        }
    }
    @Test func theWindowManagerHearsWhatEachEdgeNeeds() throws {
        let all = try bars("[bar]\nthickness = 30\n[bars.a]\nmargin = 4\n[bars.b]\nposition = \"right\"\n[bars.c]\nposition = \"bottom\"\nauto_hide = true\n")
        defer { all.forEach { $0.remove() } }
        #expect(Bar.room(all) == ["top": 64, "right": 36])
    }
    @Test func aWidgetInTwoBarsHearsTheSameNews() throws {
        let name = "twice-\(UUID().uuidString.prefix(6))"
        let text = "[bar]\nleft = [\"\(name)\"]\n[bars.low]\nposition = \"bottom\"\nleft = [\"\(name)\"]\n[widget.\(name)]\nrun = \"true\"\n"
        let all = try bars(text)
        defer { all.forEach { $0.remove() } }
        FeedSource.shared.accept(Feed(Data(#"{"text":"Hello there"}"#.utf8)), for: name)
        all.forEach { $0.refresh(FeedSource.shared) }
        let lengths = all.map { $0.widgets[0].length }
        #expect(lengths[0] > 40 && lengths[0] == lengths[1])
        #expect(try home.config(text).inUse.filter { $0 == name }.count == 1)
    }
}

/// Hiding and showing by name.
@Suite struct BarsOutOfSight {
    @Test func allOrOne() {
        var away = OutOfSight()
        away.turn("side", of: ["main", "side"])
        #expect(away.names == ["side"])
        away.turn(nil, of: ["main", "side"])
        #expect(away.names == ["main", "side"], "one is still there, so all go")
        away.turn("main", of: ["main", "side"])
        #expect(away.names == ["side"])
        away.turn(nil, of: ["main", "side"])
        away.turn(nil, of: ["main", "side"])
        #expect(away.names == [])
    }
    @Test func oneThatIsOffIsNotHiddenAndComesBackInSight() {
        var away = OutOfSight()
        away.turn("side", of: ["main"])
        #expect(away.names == [])
        away.turn("side", of: ["main", "side"])
        away.forget(allBut: ["main", "side"])
        #expect(away.names == ["side"], "nothing was switched")
        away.forget(allBut: ["main"])
        #expect(away.names == [])
    }
}

@MainActor @Suite(.serialized) struct PanelsWithSeveralBars {
    private let home = Home()
    private let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
    init() { Rehearsal.unseen = true }

    /// From a shortcut no bar was clicked.
    @Test func aShortcutOpensItWhereTheWidgetIs() throws {
        let config = try home.config("[bar]\nleft = [\"clock\"]\ncenter = []\nright = []\n[bars.side]\nposition = \"left\"\nleft = [\"control\", \"volume\"]\n")
        var none: [Bar] = []
        let bars = Bar.all(config, Theme(config: config), problem: nil, on: Array(NSScreen.screens.prefix(1)), after: &none)
        defer { bars.forEach { $0.remove() } }
        func opens(_ kind: String, _ widget: String? = nil) -> String? { Bar.opening(kind, widget, in: bars)?.name }
        #expect(opens("volume") == "side" && opens("control.weather") == "side" && opens("calendar") == "main")
        #expect(opens("music") == "main" && opens("widget", "volume") == "side" && Bar.opening("music", nil, in: []) == nil)
        #expect(Bar.opening("music", nil, in: [bars[1]])?.name == "side", "the main bar is off")
    }
    @Test func theRequestTellsWhichBarAndWhereTheOthersAre() throws {
        let request = PanelRequest(kind: "music", anchor: .zero, bar: .zero, edge: "left", name: "side", bars: [Standing(frame: screen, edge: "top")])
        guard case .open(let back)? = Wire.read(PanelOrder.self, Wire.line(PanelOrder.open(request))) else {
            Issue.record("lost")
            return
        }
        #expect(back.name == "side" && back.bars == request.bars && PanelWindow.Place(back).others.count == 1)
    }
    /// A panel of the bar at the top does not lie on the one at the side.
    @Test(arguments: [true, false]) func aPanelLeavesTheBarsBesideItFree(_ attached: Bool) throws {
        let config = try home.config("[panel]\nattached = \(attached)\nradius = 12\ndistance = 6\n")
        let look = PanelLook(config, Theme(config: config))
        let bar = CGRect(x: 0, y: 860, width: 1500, height: 40)
        let canvas = CGRect(x: 0, y: 0, width: 1500, height: 860)
        let side = PanelShape.Side(edge: "top", canvas: canvas.size)
        func place(_ x: CGFloat, _ others: [Standing]) -> (CGFloat, CGFloat) {
            let shape = look.shape(CGSize(width: 300, height: 200), anchor: CGRect(x: x, y: 865, width: 20, height: 30), bar: bar, canvas: canvas, side: side, clearOf: others)
            return (shape.start - shape.hollow, shape.end + shape.hollow)
        }
        let others = [Standing(frame: CGRect(x: 0, y: 0, width: 46, height: 860), edge: "left"), Standing(frame: CGRect(x: 1454, y: 0, width: 46, height: 860), edge: "right")]
        #expect(place(20, others).0 >= 46 && place(1480, others).1 <= 1454)
        #expect(place(20, []).0 < 46 && place(700, others) == place(700, []))
        #expect(place(20, [Standing(frame: CGRect(x: 0, y: 0, width: 1500, height: 40), edge: "bottom")]) == place(20, []))
    }
    /// Two bars at one edge: a panel of the outer one begins behind the inner one, unless that one ends before it.
    @Test(arguments: BarPlaces.edges, [true, false]) func aPanelOfTheOuterBarLeavesTheInnerOneFree(_ edge: String, _ attached: Bool) throws {
        let config = try home.config("[panel]\nattached = \(attached)\nradius = 12\ndistance = 6\n")
        let look = PanelLook(config, Theme(config: config))
        let upright = ["left", "right"].contains(edge)
        func bars(_ ends: CGFloat) -> [CGRect] {
            let wishes = [(40.0, 0.0), (30, ends)].map { BarPlaces.Wish(edge: edge, thickness: $0, margin: 0, ends: $1, hides: false) }
            return BarPlaces(wishes, on: screen, notch: 0).frames.compactMap { $0 }
        }
        func panel(_ ends: CGFloat, at spot: CGFloat, elsewhere: CGFloat = 0) -> (CGRect, PanelShape) {
            let (bar, inner) = (bars(ends)[0], bars(ends)[1].offsetBy(dx: elsewhere, dy: elsewhere))
            var canvas = screen
            switch edge {
            case "top": canvas.size.height -= 40
            case "bottom": (canvas.origin.y, canvas.size.height) = (40, 860)
            case "left": (canvas.origin.x, canvas.size.width) = (40, 1460)
            default: canvas.size.width -= 40
            }
            let side = PanelShape.Side(edge: edge, canvas: canvas.size)
            let anchor = CGRect(x: upright ? bar.minX : spot, y: upright ? spot : bar.minY, width: 20, height: 20)
            let shape = look.shape(
                CGSize(width: 200, height: 200), anchor: anchor, bar: bar, canvas: canvas, side: side, clearOf: [Standing(frame: inner, edge: edge)])
            return (shape.box(on: side).offsetBy(dx: canvas.minX, dy: canvas.minY), shape)
        }
        let (box, shape) = panel(0, at: 450)
        #expect(!box.intersects(bars(0)[1]) && shape.lift >= 36 && shape.hollow == 0 && screen.contains(box))
        #expect(panel(340, at: 60).1 == panel(0, at: 60, elsewhere: 5000).1, "the inner one is too short to be in the way, or on another screen")
        #expect(panel(340, at: 60).1.lift < 36)
    }
    @Test func aPanelWearsTheColoursOfItsBar() throws {
        let config = try home.config("[bar]\nbackground = \"none\"\n[panel]\nattached = true\n[bars.side]\nbackground = \"primary\"\n")
        let theme = Theme(config: config)
        let side = try #require(config.bar("side"))
        #expect(!PanelLook(config, theme).attached && PanelLook(side, theme).attached)
    }
}

/// Two bars with the same widget: what is clicked at one happens at that one.
@MainActor @Suite(.serialized) final class MenusOfTheClickedBar {
    private let home = Home("[bar]\nleft = [\"clock\"]\ncenter = []\nright = []\n[bars.side]\nposition = \"left\"\nleft = [\"clock\", \"music\"]\n")
    private let config: Config
    private var bars: [Bar]
    init() throws {
        Rehearsal.unseen = true
        config = try home.config(home.text()!)
        var none: [Bar] = []
        bars = Bar.all(config, Theme(config: config), problem: nil, on: Array(NSScreen.screens.prefix(1)), after: &none)
        let bridge = Bridges.current  // other tests listen there meanwhile
        BarApp(file: home.file).bars = bars
        Bridges.current = bridge
    }
    private func leave() {
        BarApp.shared.bars = []
        bars.forEach { $0.remove() }
    }
    private func widgets(_ bar: String) throws -> [String]? { try Config(file: SettingsFile(home.file)).bar(bar)?.widgets }

    @Test func hidingAWidgetTakesItOutOfThatBar() throws {
        defer { leave() }
        let side = try #require(config.bar("side"))
        #expect(WidgetMenu("clock", side).bar == "side" && WidgetMenu("clock", config).bar == "main")
        WidgetMenu.hide("music", from: "main", in: home.file)
        #expect(try widgets("side") == ["clock", "music"], "it is not in the main bar")
        WidgetMenu.hide("clock", from: "side", in: home.file)
        #expect(try widgets("main") == ["clock"] && widgets("side") == ["music"])
    }
    @Test func allOptionsShowThatBar() {
        defer { leave() }
        let settings = SettingsModel(file: home.file)
        settings.open("widget.clock.side")
        #expect(settings.picked == "side" && settings.widget == "widget.clock")
        settings.open("widget.clock.main")
        #expect(settings.picked == "main")
        settings.open("widget.clock.nobody")
        #expect(settings.picked == "main" && settings.widget == "widget.clock")
    }
    /// A second right click closes the menu only where it is open.
    @Test func aRightClickOpensTheMenuThere() {
        defer { leave() }
        let panels = PanelClient { .init(program: "/bin/cat", arguments: []) }
        defer { panels.quit() }
        for bar in bars + bars {
            panels.openOwnMenu(in: bar, at: .zero)
            #expect(panels.open?.name == bar.name && panels.open?.bar == bar.panel.frame)
        }
        panels.openOwnMenu(in: bars[1], at: .zero)
        #expect(!panels.isOpen)
        let icon = MenuBarIcon(id: "some", name: "Some", bundle: "", pid: getpid(), index: 0, element: AXUIElementCreateApplication(getpid()), hint: "Some")
        for bar in bars {
            panels.openMenu(of: icon, from: bar.widgets[0], box: .zero)
            #expect(panels.open?.kind == "menu" && panels.open?.name == bar.name)
        }
        panels.openMenu(of: icon, from: bars[1].widgets[0], box: .zero)
        #expect(!panels.isOpen)
    }
    /// An extension that only has a button in the control center, while it is in the middle of something.
    @Test func aGuestComesAndGoes() throws {
        defer {
            leave()
            Feeders.shared.stop()
            FeedSource.shared.forget("test-guest")
        }
        home.add("test-guest")
        let text = home.text()! + "[control]\nshortcuts = [\"test-guest\"]\n"
        home.write(text)
        let app = BarApp.shared!
        app.config = try home.config(text)
        func places() -> [String] { app.bars.map { "\($0.name): " + $0.widgets.map(\.name).joined(separator: " ") } }
        func say(_ json: String) {
            FeedSource.shared.accept(Feed(Data(json.utf8)), for: "test-guest")
            app.host()
        }
        let before = app.bars[0].panel
        say(#"{"text":"ready"}"#)
        #expect(places() == ["main: clock", "side: clock music"])
        say(#"{"text":"4:59","running":true}"#)
        bars = app.bars
        #expect(places() == ["main: clock test-guest", "side: clock music"] && app.bars[0].panel === before, "the same window")
        #expect(app.bars[0].shows("test-guest") && Widget.mustShow.contains("test-guest"), "it stays when the bar is full")
        say(#"{"text":"done"}"#)
        bars = app.bars
        #expect(places() == ["main: clock", "side: clock music"] && !Widget.mustShow.contains("test-guest"))
        #expect(home.text() == text, "the settings know nothing of it")
    }
    /// The control center is asked for first and filled in after, and what only has a button there ends with the panel program.
    @Test func theControlCenterBringsItsExtensions() async throws {
        ExtensionFeeder.host = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
        home.add("test-guest", code: "kalon.show { text = 'here', panel = { { type = 'text', text = 'row' } } }")
        let text = home.text()! + "[control]\nshortcuts = [\"wifi\", \"test-guest\"]\n"
        home.write(text)
        let app = BarApp.shared!
        app.config = try home.config(text)
        Feeders.shared.use(app.config)
        let log = home.folder.appendingPathComponent("orders")
        let panels = PanelClient { .init(program: "/bin/sh", arguments: ["-c", "exec cat > '\(log.path)'"]) }
        FeedSource.shared.heard = { panels.feed($0, $1) }
        defer {
            leave()
            panels.quit()
            FeedSource.shared.heard = { _, _ in }
            Feeders.shared.visited = false
            Feeders.shared.stop()
            FeedSource.shared.forget("test-guest")
            try? FileManager.default.removeItem(at: Extension.data(of: "test-guest"))
        }
        func orders() -> [String] {
            (home.text("orders") ?? "").split(separator: "\n").compactMap { Wire.read(PanelOrder.self, Data($0.utf8)) }.map {
                switch $0 {
                case .open(let request): "open \(request.kind)"
                case .button(let news): "\(news.id): \(news.text)"
                case .close: "close"
                default: "other"
                }
            }.filter { $0 != "other" }
        }
        panels.toggle("clock", from: bars[0].widgets[0], widget: "clock")
        #expect(!Feeders.shared.visited && FeedSource.shared.feeds["test-guest"] == nil, "another panel is no reason to run it")
        // By its name it opens at its own page.
        panels.toggle("test-guest", from: nil, widget: nil)
        #expect(panels.open?.kind == "control.extension.test-guest" && Feeders.shared.visited)
        #expect(await wait { orders().last == "test-guest: here" })
        #expect(orders() == ["open clock", "test-guest: ", "open control.extension.test-guest", "test-guest: here"])
        // Closed, it says nothing more there. The next time its last word comes first.
        panels.close()
        FeedSource.shared.accept(Feed(text: "later"), for: "test-guest")
        panels.toggle("control", from: nil, widget: nil)
        #expect(await wait { orders().last == "open control" })
        #expect(Array(orders().suffix(3)) == ["close", "test-guest: later", "open control"])
        app.visit(false)
        #expect(!Feeders.shared.visited && FeedSource.shared.feeds["test-guest"]?.text == "later")
    }
    /// "Open calendar" in the menu of the clock at the side: its menu is closed by then, and the main bar has a clock as well.
    @Test func whatAMenuOpensStaysAtItsBar() async throws {
        defer { leave() }
        let replies = [PanelReply.closed, .openPanel("calendar", widget: "clock")].map { String(decoding: Wire.line($0), as: UTF8.self) }
        let panels = PanelClient { .init(program: "/bin/sh", arguments: ["-c", "read one; echo '\(replies[0])'; echo '\(replies[1])'; exec cat >/dev/null"]) }
        defer { panels.quit() }
        panels.toggle("widget", from: bars[1].widgets[0], widget: "clock")
        #expect(panels.open?.name == "side")
        #expect(await wait(3) { panels.open?.kind == "calendar" } && panels.open?.name == "side" && panels.open?.edge == "left")
    }
}
