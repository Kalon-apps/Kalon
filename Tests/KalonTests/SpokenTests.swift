import AppKit
import Testing

@testable import Kalon

/// The bar must also work for somebody who listens to the screen.
@MainActor @Suite(.serialized) struct SpokenBars {
    @Test func everyWidgetSaysWhatItIs() throws {
        Rehearsal.unseen = true
        let home = Home()
        let config = try home.config(
            "[bar]\nleft = [\"clock\", \"hello\"]\nright = [\"volume\"]\n[widget.hello]\ntype = \"text\"\ncontent = \"Good morning\"\nclick = \"bar.toggle\"\n")
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.remove() }
        let hello = try #require(bar.widget("hello"))
        let clock = try #require(bar.widget("clock"))
        #expect(
            hello.isAccessibilityElement() && hello.accessibilityLabel() == "Hello" && hello.accessibilityValue() as? String == "Good morning"
                && hello.accessibilityRole() == .button)
        #expect((clock.accessibilityValue() as? String)?.isEmpty == false)
        let notes = Notebook()
        let before = Bridges.current
        Bridges.current = notes
        defer { Bridges.current = before }
        #expect(hello.accessibilityPerformPress() && notes.said == ["bar toggle"])
    }
    /// A press does what a click does, also while the widget names its own action, such as a running recording's "stop".
    @Test func aPressDoesWhatAClickDoes() throws {
        Rehearsal.unseen = true
        let config = try Home().config("[bar]\nleft = [\"rec\"]\n[widget.rec]\ntype = \"script\"\ncommand = \"true\"\n")
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.remove() }
        FeedSource.shared.accept(Feed(Data(#"{"text":"0:05","click":"record.stop"}"#.utf8)), for: "rec")
        let rec = try #require(bar.widgets.first { $0.name == "rec" })
        let notes = Notebook()
        let before = Bridges.current
        Bridges.current = notes
        defer { Bridges.current = before }
        #expect(rec.accessibilityPerformPress() && notes.said == ["bar recordStop"])
    }
    private final class Pair: Widget {
        var pressed = "", names = ["Mail", "Music"]
        override var parts: [(name: String, box: NSRect, press: () -> Void)] {
            names.map { name in (name, NSRect(x: 0, y: 0, width: 10, height: 10), { [weak self] in self?.pressed = name }) }
        }
    }
    /// macOS keeps no hold of the parts inside a widget, so the widget has to.
    @Test func partsStayAliveAndTheSame() throws {
        let home = Home()
        let config = try home.config("[bar]\nleft = [\"clock\"]\n")
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.remove() }
        let clock = try #require(bar.widget("clock"))
        let pair = Pair(clock.style, clock.kind)
        weak var mail: NSAccessibilityElement?
        autoreleasepool { mail = pair.accessibilityChildren()?.first as? NSAccessibilityElement }
        #expect(mail?.accessibilityLabel() == "Mail" && mail === pair.accessibilityChildren()?.first as? NSAccessibilityElement)
        #expect(mail?.accessibilityPerformPress() == true && pair.pressed == "Mail")
        pair.names = ["Notes"]
        #expect((pair.accessibilityChildren() as? [NSAccessibilityElement])?.map { $0.accessibilityLabel() } == ["Notes"])
    }
    @Test func aLookCannotStartAtLogin() {
        #expect(
            (SettingsList.appearance(["bar": ["start_at_login": true, "thickness": 30.0] as Table], in: Home().folder)["bar"] as? Table)?.keys.sorted() == [
                "thickness"
            ])
    }
    @Test func startingIsNotPartOfTheLook() {
        #expect(SettingsList.behaviour.contains { $0.key == "start_at_login" })
        #expect(!SettingsList.look.contains { $0.key == "start_at_login" } && SettingsList.look.count > 8)
    }
}
