import AppKit
import Testing

@testable import Kalon

/// Writes down what an action asked for instead of doing it.
final class Notebook: Bridge {
    var said: [String] = []
    /// The widgets that panels were opened for.
    var asked: [String] = []
    /// What went with the messages to extensions.
    var values: [SentValue?] = []
    func openPanel(_ kind: String, from _: NSView?, widget: String?) {
        said.append("panel \(kind)")
        if let widget { asked.append(widget) }
    }
    func openMenu(of app: String) { said.append("menu \(app)") }
    func openSettings(_ page: String) { said.append("settings \(page)") }
    func send(_ message: String, _ value: SentValue?, to widget: String) {
        said.append("send \(message) to \(widget)")
        values.append(value)
    }
    func change(_ change: BarChange) { said.append("change \(change.words)") }
    func runCommand(_ command: String, for widget: String?) { said.append("run \(command)") }
    func note(_ act: NoteAct, _: String?) { said.append("note \(act)") }
    func held(_ act: HeldAct) { said.append("held \(act)") }
    func bar(_ order: BarOrder) { said.append("bar \(order.rawValue)") }
    func icon(_: String, shown _: Bool) {}
    func star(wallpaper name: String) { said.append("star \(name)") }
    func use(pickerLook name: String) { said.append("picker \(name)") }
    func arrange(_ buttons: ButtonOrder) { said.append("buttons " + buttons.list.map { $0 + (buttons.isSmall($0) ? "-" : "") }.joined(separator: " ")) }
    func put(_ key: String, _ literal: String, of widget: String) { said.append("put \(widget).\(key) = \(literal)") }
    func set(volume: Float, of app: String) { said.append("volume \(volume) of \(app)") }
    func calendar(_ change: CalendarChange) { said.append("calendar \(change)") }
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

    @Test func theWallpaperPickerOpensAndIsOfferedForClicks() {
        #expect(Actions.perform("wallpaper.pick", by: .stranger) && notes.said == ["panel wallpapers"])
        #expect(Actions.choices.contains { $0.name == "wallpaper.pick" && $0.title == "Pick a wallpaper" })
    }

    // MARK: actions that need a word more
    /// Another program gets no answer, so instead of nothing the place opens where it can be chosen.
    @Test(arguments: [
        ("volume.set.banana", "panel volume"), ("brightness.set.", "panel brightness"), ("microphone.set.", "panel microphone"),
        ("night_light.warmth.hot", "panel control.screen"), ("sound.output.", "panel volume"), ("sound.input.", "panel microphone"),
        ("bar.use.", "panel bar"), ("bar.save.", "panel bar"), ("bar.use.../../evil", "panel bar"),
    ])
    func whatIsNotClearOpensThePanel(_ words: String, _ said: String) {
        #expect(Actions.perform(words, by: .stranger) && notes.said == [said])
    }
    @Test func strangersUseSavedBarsAndTheShelf() {
        Actions.perform("bar.use.Work", by: .stranger)
        Actions.perform("bar.save. My bar ", by: .stranger)
        Actions.perform("shelf.clear", by: .stranger)
        #expect(notes.said == ["change use.Work", "change save.My bar", "held clear"])
    }
}

@Suite struct ActionsWithAWordMore {
    @Test func aLevelInWords() throws {
        func from(_ now: Float, _ words: String) -> Float? { Actions.level(words).map { ($0(now) * 1000).rounded() / 1000 } }
        #expect(from(0.2, "40") == 0.4 && from(0.2, " 40 % ") == 0.4 && from(0.2, "0") == 0 && from(0.2, "100%") == 1 && from(0.2, "1") == 0.01)
        #expect(from(0.2, "+10") == 0.3 && from(0.2, "-10%") == 0.1 && from(0.95, "+10") == 1 && from(0.05, "-10") == 0)
        for words in ["", "banana", "140", "nan", "inf", "+", "%", "4 0", "0x20"] { #expect(from(0.2, words) == nil, "\(words)") }
    }
    @Test func aFewLettersOfAName() {
        let names = ["MacBook Pro Speakers", "AirPods Pro", "AirPods", "Café TV"]
        func near(_ words: String) -> String? { Actions.near(words, in: names) }
        #expect(near("airpods") == "AirPods" && near("AirPods P") == "AirPods Pro" && near("speak") == "MacBook Pro Speakers" && near("cafe") == "Café TV")
        #expect(near("macbook speakers") == "MacBook Pro Speakers")
        #expect(near("air") == nil && near("pro") == nil && near("") == nil && near("kitchen") == nil)
    }
    @Test func theyAreActionsOfTheirOwn() {
        for name in [
            "volume.set.40", "volume.set.+10", "brightness.set.60%", "night_light.warmth.30", "microphone.set.5", "sound.output.AirPods Pro", "workspace.3",
            "bar.save.Work",
        ] {
            #expect(Actions.isNamed(name), "\(name)")
        }
        for name in ["volume.set.banana", "volume.set.", "volume.set", "workspace.three", "sound.output.", "bar.save.../x"] {
            #expect(!Actions.isNamed(name), "\(name)")
        }
        #expect(Actions.looksMisspelt("workspace.nxt"))
    }
}

/// "bar.position.left" is the main bar, "bar.position.side.left" another one.
@Suite struct BarsByName {
    init() { #expect(Project.ready) }
    @Test(arguments: [
        ("position.left", BarChange.position("left", of: "main")), ("position.side.top", .position("top", of: "side")),
        ("position.left.top", .position("top", of: "left")), ("position.my bar 2.0.right", .position("right", of: "my bar 2.0")), ("toggle.side", .toggle("side")),
        ("toggle.My bar 2.0", .toggle("My bar 2.0")), ("mode.light", .mode("light")),
    ])
    func theWordsSayWhichBar(_ words: String, _ wanted: BarChange) {
        #expect(BarChange(words) == wanted && BarChange(words)?.words == words && Actions.isNamed("bar." + words))
    }
    @Test(arguments: ["position", "position.middle", "position.side.middle", "position..left", "position.side", "toggle", "toggle.a/b", "mode", "mode.auto", "mode.purple"])
    func whatMakesNoSenseIsRefused(_ words: String) { #expect(BarChange(words) == nil) }
    @Test func theirNamesInWords() {
        #expect(["main", "left-bar", "side", "My Dock"].map(Bars.title) == ["Main bar", "Left bar", "Side", "My Dock"])
        #expect(["main", "left-bar", "side"].map(Bars.fullTitle) == ["Main bar", "Left bar", "Side bar"])
    }
    @MainActor @Test func theLauncherHasACommandForEachBar() {
        let home = Home("[bar]\nleft = [\"clock\"]\n")
        func toggles() -> [String: String] {
            SettingsModel(file: home.file).actionCommands(program: "/kalon", icon: "", beside: home.folder).filter { $0.value.contains("\"bar.toggle") }
        }
        let one = toggles()
        #expect(one.count == 1 && one.values.allSatisfy { $0.contains("Hide or show the bar") })
        home.write("[bars.side]\nposition = \"left\"\n")
        let several = toggles()
        #expect(several.count == 3 && Set(one.keys).isSubset(of: several.keys), "\(several.keys)")
        for (action, title) in [("bar.toggle", "Hide or show all bars"), ("bar.toggle.main", "the main bar"), ("bar.toggle.side", "the side bar")] {
            #expect(several.values.contains { $0.contains("\"\(action)\"") && $0.contains(title) }, "\(action)")
        }
    }
}

@MainActor @Suite struct KeysOfOtherLayouts {
    @Test func aLetterIsWhereTheKeyboardHasIt() {
        let french: [CGKeyCode: String] = [0: "q", 12: "a", 18: "&", 41: "m", 46: ","]
        let typed = { Keys.code($0, typed: { french[$0] }) }
        #expect(typed("a") == 12 && typed("q") == 0 && typed("m") == 41)
        #expect(typed("1") == 18 && typed("space") == 49)  // not typed by one key alone, or no letter: the American place
        #expect(Keys.code("a", typed: { _ in nil }) == 0)
    }
}
