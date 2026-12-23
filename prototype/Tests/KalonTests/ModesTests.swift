import AppKit
import Testing

@testable import Kalon

/// The icons for what is switched on.
@MainActor @Suite(.serialized) struct SwitchedOn {
    init() { #expect(Project.ready) }

    private func widget(_ text: String = "") throws -> Widget {
        let config = try Home().config(text)
        #expect(config.problems.isEmpty, "\(config.problems)")
        let look = Look(config: config, theme: Theme(config: config), vertical: false, thickness: 30)
        let widget = WidgetKinds.find("modes").view(Style(name: "modes", look: look))
        widget.refresh()
        return widget
    }
    private func quiet(_ on: Bool) { NoteSource.shared.load(.init(notes: [], unread: 0, quiet: on)) }

    @Test func itIsThereOnlyWhileSomethingIsOn() throws {
        quiet(false)
        #expect(try widget("[widget.modes]\nshow = [\"quiet\"]").length == 0)
        quiet(true)
        defer { quiet(false) }
        let on = try widget("[widget.modes]\nshow = [\"quiet\"]")
        #expect(on.length > 0 && on.parts.map(\.name) == ["Do not disturb"])
        #expect(try widget("[widget.modes]\nshow = [\"lid\"]").length == 0, "only the ones asked for")
    }
    @Test func aClickOnOneTurnsThatOneOff() throws {
        quiet(true)
        defer { quiet(false) }
        let notes = Notebook()
        let before = Bridges.current
        defer { Bridges.current = before }
        Bridges.current = notes
        let on = try widget("[widget.modes]\nshow = [\"quiet\"]")
        on.setFrameSize(NSSize(width: on.length, height: 30))
        on.clicked(at: NSPoint(x: on.length / 2, y: 15))
        #expect(notes.said.count == 1 && notes.said[0].contains("note"), "\(notes.said)")
    }
    /// Watching Night Shift costs memory, so without its icon nothing may watch it.
    @Test func onlyWhatIsShownIsWatched() throws {
        let config = try Home().config("[bar]\nleft = [\"modes\"]\n[widget.modes]\nshow = [\"quiet\", \"awake\"]")
        let needs = ModesKind.needs("modes", config)
        #expect(needs.count == 2 && !needs.contains { $0 === ScreenSource.shared })
        #expect(ModesKind.needs("modes", try Home().config("")).contains { $0 === ScreenSource.shared })
    }
    @Test func theBarShowsItAsSoonAsItIsOn() throws {
        quiet(false)
        defer { quiet(false) }
        let config = try Home().config("[bar]\nleft = [\"modes\"]\n[widget.modes]\nshow = [\"quiet\"]")
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.remove() }
        let widget = try #require(bar.subviews.compactMap { $0 as? WidgetGroup }.first?.widgets.first)
        #expect(widget.length == 0)
        quiet(true)
        bar.refresh(NoteSource.shared)
        #expect(widget.length > 0)
    }
    @Test func itIsInANewBarFromTheStart() throws {
        #expect(try Home().config("").widgets.contains("modes"))
    }
    /// The control center shows the same switches, so both must know the same ones.
    @Test func everyModeIsAlsoAButton() {
        for mode in Mode.all { #expect(Shortcut.find(mode.id)?.action == mode.action, "\(mode.id)") }
    }
}
