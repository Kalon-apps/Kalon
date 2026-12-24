import AppKit
import Testing

@testable import Kalon

/// Whatever people put in the bar, nothing may lie on top of anything else or stick out.
@MainActor @Suite(.serialized) struct CrowdedBars {
    private func boxes(_ position: String, left: Int, center: Int, right: Int) throws -> [NSRect] {
        Rehearsal.unseen = true
        let home = Home()
        let sides = [("left", left), ("center", center), ("right", right)]
        func names(_ side: String, _ count: Int) -> [String] { (0..<count).map { "\(side)\($0)" } }
        var text = "[bar]\nposition = \"\(position)\"\n" + sides.map { "\($0.0) = \(TomlEdit.literal(names($0.0, $0.1) as [Any]))\n" }.joined()
        for (side, count) in sides { for name in names(side, count) { text += "[widget.\(name)]\ntype = \"text\"\ntext = \"Some words here\"\n" } }
        let config = try home.config(text)
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.remove() }
        bar.layoutSubtreeIfNeeded()
        let shown = bar.subviews.compactMap { $0 as? WidgetGroup }.filter { !$0.isHidden }.flatMap { group in
            group.widgets.filter { !$0.isHidden }.map { group.convert($0.frame, to: bar) }
        }
        for (index, box) in shown.enumerated() {
            #expect(bar.bounds.insetBy(dx: -1, dy: -1).contains(box), "\(position): \(box) sticks out of \(bar.bounds)")
            for other in shown[(index + 1)...] {
                #expect(box.intersection(other).width < 1 || box.intersection(other).height < 1, "\(position): \(box) and \(other)")
            }
        }
        return shown
    }
    @Test(arguments: ["top", "bottom", "left", "right"]) func nothingOverlaps(_ position: String) throws {
        #expect(try boxes(position, left: 2, center: 1, right: 2).count == 5)  // room for all: all are there
        for (left, center, right) in [(30, 0, 0), (0, 0, 30), (0, 30, 0), (30, 30, 30), (3, 9, 6), (12, 1, 2)] {
            #expect(try boxes(position, left: left, center: center, right: right).count > 3)
        }
    }
    /// JSON can say "-1e999", which becomes endless. Writing that again ends a program at once, and this one is the bar.
    @Test func anEndlessNumberDoesNotEndTheBar() {
        let feed = Feed(Data(#"{"text":"a","panel":[{"type":"progress","value":-1e999},{"type":"text","text":"b"}]}"#.utf8))
        #expect(feed.text == "a" && feed.panel.count == 1 && JSON.data(feed.panel) != nil && JSON.data(["x": -Double.infinity]) == nil)
    }
    @Test func aFieldKeepsItsNameWhenRowsArriveAbove() {
        let field: Table = ["type": "input", "action": "send.add"]
        FeedModel.shared.load(Data("[]".utf8), trusted: true)
        #expect(FeedModel.shared.origin == .person)
        FeedModel.shared.load(Data("[]".utf8), trusted: false)  // another program changed what an open panel shows
        #expect(FeedModel.shared.origin == .stranger)
        let few = FeedPanel.named([["type": "text", "text": "A"], field])
        let more = FeedPanel.named([["type": "text", "text": "B"], ["type": "text", "text": "A"], field])
        #expect(few.last?.name == more.last?.name && Set(more.map(\.name)).count == 3)
    }
    /// What has to be seen for now, such as the dot of a running recording, keeps its place however full the bar gets.
    @Test(arguments: ["top", "left"]) func whatMustBeSeenStays(_ position: String) throws {
        let before = Widget.mustShow, wanted = ["right0", "center0", "left29", "tail"]
        Widget.mustShow.formUnion(wanted)
        defer { Widget.mustShow = before }
        Rehearsal.unseen = true
        let home = Home()
        func names(_ side: String, _ count: Int) -> [String] { (0..<count).map { "\(side)\($0)" } }
        let lanes = [("left", names("left", 30)), ("center", names("center", 1)), ("right", names("right", 30))]
        var text = "[bar]\nposition = \"\(position)\"\n" + lanes.map { "\($0.0) = \(TomlEdit.literal(($0.0 == "left" ? $0.1 + ["g"] : $0.1) as [Any]))\n" }.joined()
        text += "[group.g]\nwidgets = [\"head\", \"tail\"]\nfold = \"first\"\n"
        for name in lanes.flatMap(\.1) + ["head", "tail"] { text += "[widget.\(name)]\ntype = \"text\"\ntext = \"Some words here\"\n" }
        let config = try home.config(text)
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.remove() }
        bar.layoutSubtreeIfNeeded()
        for name in wanted { #expect(bar.widget(name) != nil, "\(name) is left out") }
        let kept = wanted.compactMap { name in bar.widget(name).map { $0.convert($0.bounds, to: bar) } }
        let shown = bar.widgets.filter { !$0.isHidden }.map { $0.convert($0.bounds, to: bar) }
        for box in kept {
            #expect(bar.bounds.insetBy(dx: -1, dy: -1).contains(box), "\(position): \(box) sticks out")
            #expect(shown.filter { $0.intersection(box).width > 1 && $0.intersection(box).height > 1 }.count == 1, "\(position): something lies on \(box)")
        }
    }
    /// A bar that hides itself has slid away, and nobody sees what is on it.
    @Test func aBarThatSlidAwayShowsNothing() throws {
        Rehearsal.unseen = true
        for (hides, shows) in [("false", true), ("true", false)] {
            let config = try Home().config("[bar]\nauto_hide = \(hides)\nright = [\"clock\"]\n")
            let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
            defer { bar.remove() }
            #expect(bar.shows("clock") == shows, "auto_hide = \(hides)")
        }
    }
    /// The words about a mistake may shrink to their icon, but never go away.
    @Test(arguments: ["top", "left"]) func aMistakeStaysInSight(_ position: String) throws {
        Rehearsal.unseen = true
        let home = Home()
        let names = (0..<30).map { "right\($0)" }
        var text = "[bar]\nposition = \"\(position)\"\nright = \(TomlEdit.literal(names as [Any]))\n"
        for name in names { text += "[widget.\(name)]\ntype = \"text\"\ntext = \"Some words here\"\n" }
        let config = try home.config(text)
        let problem = "Settings line 12: this word is not a setting that exists, look here"
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: problem)
        defer { bar.remove() }
        #expect(bar.widget("error")?.crowded == false && (bar.widget("error")?.length ?? 0) > 0)
    }
}
