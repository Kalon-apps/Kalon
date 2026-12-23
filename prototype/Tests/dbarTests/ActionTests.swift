import AppKit
import Testing

@testable import dbar

/// Writes down what an action asked for instead of doing it.
final class Notebook: Bridge {
    var said: [String] = []
    /// The widgets that panels were opened for.
    var asked: [String] = []
    func openPanel(_ kind: String, from _: NSView?, widget: String?) {
        said.append("panel \(kind)")
        if let widget { asked.append(widget) }
    }
    func openMenu(of app: String) { said.append("menu \(app)") }
    func openSettings(_ page: String) { said.append("settings \(page)") }
    func send(_ message: String, _ value: SentValue?, to widget: String) { said.append("send \(message) to \(widget)") }
    func change(_ change: BarChange) { said.append("change \(change.words)") }
    func runCommand(_ command: String, for widget: String?) { said.append("run \(command)") }
    func note(_ act: NoteAct, _: String?) { said.append("note \(act)") }
    func held(_ act: HeldAct) { said.append("held \(act)") }
    func bar(_ order: BarOrder) { said.append("bar \(order.rawValue)") }
    func icon(_: String, shown _: Bool) {}
    func put(_ key: String, _ literal: String, of widget: String) { said.append("put \(widget).\(key) = \(literal)") }
    func set(volume: Float, of app: String) { said.append("volume \(volume) of \(app)") }
}

@MainActor @Suite(.serialized) struct Permissions {
    private let notes = Notebook()
    init() { Bridges.current = notes }

    @Test func thePersonMayRunCommands() {
        Actions.perform("touch /tmp/x", by: .person)
        #expect(notes.said == ["run touch /tmp/x"])
        Actions.perform("panel.control", by: .person)
        #expect(notes.said.last == "panel control")
    }
    @Test(arguments: [
        "touch /tmp/x", "keys.cmd+space", "keys.return", "open -a Calculator", "bar.quit; rm -rf x", "debug.click clock 50 left", "bar.position.middle",
        "bar.look.../../evil", "bar.colors.../../evil",
    ])
    func strangersMayNot(_ words: String) {
        Actions.perform(words, by: .stranger)
        #expect(notes.said.isEmpty, "\(notes.said)")
    }
    /// Looks at the marks only: a test that really asked could shut this Mac down.
    @Test func onlyThePersonEndsTheSession() {
        #expect(Actions.all.filter(\.personal).map(\.name).sorted() == ["bar.quit", "session.logout", "session.restart", "session.shutdown", "session.sleep"])
        #expect(!Actions.perform("bar.quit", by: .stranger) && notes.said.isEmpty)
        #expect(Actions.perform("bar.quit", by: .person) && notes.said == ["bar quit"])
    }
    @Test func strangersMayUseNamedActionsAndTheirOwnMessages() {
        Actions.perform("panel.control", by: .stranger)
        #expect(notes.said == ["panel control"])
        Actions.perform("send.start", by: .stranger, widget: "timer")
        #expect(notes.said.last == "send start to timer")
        Actions.perform("bar.position.left", by: .stranger)
        #expect(notes.said.last == "change position.left")
    }
    @Test func aPressThatEndsElsewhereWasAChangeOfMind() throws {
        let config = try Home().config("[bar]\nleft = [\"x\"]\n[widget.x]\ntype = \"text\"\ntext = \"Hello\"\nclick = \"panel.control\"\n")
        let look = Look(config: config, theme: Theme(config: config), vertical: false, thickness: 30)
        let widget = WidgetKinds.find("text").view(Style(name: "x", look: look))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView?.addSubview(widget)
        widget.frame = NSRect(x: 0, y: 0, width: 80, height: 30)
        func release(_ x: CGFloat) throws {
            widget.mouseUp(
                with: try #require(
                    NSEvent.mouseEvent(
                        with: .leftMouseUp, location: NSPoint(x: x, y: 15), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                        clickCount: 1, pressure: 0)))
        }
        try release(200)
        #expect(notes.said.isEmpty)
        try release(40)
        #expect(notes.said == ["panel control"])
    }
    @Test func aMisspeltActionIsNoticed() throws {
        #expect(try Home().config("[widget.clock]\nclick = \"muisc.next\"").problems.count == 1)
        #expect(try Home().config("[widget.clock]\nclick = \"music.next\"\nright_click = \"open -a Notes\"").problems.isEmpty)
    }
    @Test func everyOfferedClickExists() {
        for choice in Actions.choices { #expect(!choice.title.isEmpty) }
        #expect(Set(Actions.choices.map(\.name)).count == Actions.choices.count)
        for kind in WidgetKinds.all {
            for action in Array(kind.clicks.values) + kind.menu {
                Bridges.current = notes
                #expect(Actions.isNamed(action), "\(kind) \(action)")
            }
        }
    }
}
