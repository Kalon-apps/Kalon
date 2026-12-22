import AppKit
import Testing

@testable import dbar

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
    @Test func aLookCannotStartAtLogin() {
        #expect(
            (SettingsList.appearance(["bar": ["start_at_login": true, "thickness": 30.0] as Table], in: Home().folder)["bar"] as? Table)?.keys.sorted() == [
                "thickness"
            ])
    }
    @Test func startingIsNotPartOfTheLook() {
        #expect(SettingsList.starting.map(\.key) == ["start_at_login"])
        #expect(!SettingsList.look.contains { $0.key == "start_at_login" } && SettingsList.look.count > 8)
    }
}
