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
    /// It slides behind the bar that stands at its edge, and must not take the clicks meant for that one.
    @Test func aHidingBarWaitsBehindTheOneThatStands() throws {
        let all = try bars("[bar]\n[bars.more]\nauto_hide = true\nthickness = 28\nleft = [\"clock\"]\n")
        defer { all.forEach { $0.remove() } }
        #expect(all[1].panel.frame.minY == all[0].panel.frame.minY - 2 && all[1].panel.frame.height == 28)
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
}
