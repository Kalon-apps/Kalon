import AppKit
import Testing

@testable import Kalon

@MainActor @Suite(.serialized) struct AWidgetsMenu {
    init() { #expect(Project.ready) }

    /// What a right click on this widget asks for.
    private func rightClick(_ name: String, _ text: String) throws -> Notebook {
        let config = try Home().config(text)
        #expect(config.problems.isEmpty, "\(config.problems)")
        let look = Look(config: config, theme: Theme(config: config), vertical: false, thickness: 30)
        let widget = WidgetKinds.find(config.type(name)).view(Style(name: name, look: look))
        let notes = Notebook()
        let before = Bridges.current
        defer { Bridges.current = before }  // other suites listen there too
        Bridges.current = notes
        widget.rightMouseDown(
            with: try #require(
                NSEvent.mouseEvent(
                    with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 1)))
        return notes
    }

    @Test(arguments: ["wifi", "bluetooth", "volume", "music", "notifications", "clock", "battery"])
    func theMenuTakesThePlaceOfABuiltInRightClick(_ name: String) throws {
        let notes = try rightClick(name, "")
        #expect(notes.said == ["panel widget"] && notes.asked == [name])
    }
    @Test func whatTheOldRightClicksDidIsInTheMenu() throws {
        let config = try Home().config("")
        for (name, action) in [
            ("wifi", "wifi.settings"), ("bluetooth", "bluetooth.settings"), ("volume", "volume.mute"), ("music", "music.next"),
            ("notifications", "notifications.quiet"),
        ] {
            #expect(WidgetMenu(name, config).actions.map(\.name) == [action] && !WidgetMenu(name, config).actions[0].title.isEmpty)
        }
    }
    @Test(arguments: [
        "[widget.volume]\nright_click = \"volume.mute\"", "[group.g]\nwidgets = [\"volume\"]\nright_click = \"volume.mute\"\n[bar]\nright = [\"g\"]",
        "[style]\nright_click = \"volume.mute\"",
    ])
    func thePersonsOwnRightClickWins(_ text: String) throws {
        let config = try Home().config(text)
        #expect(config.style("volume", "right_click") as? String == "volume.mute")
        let look = Look(config: config, theme: Theme(config: config), vertical: false, thickness: 30)
        #expect(WidgetKinds.find("volume").view(Style(name: "volume", look: look)).rightClick == "volume.mute")
    }
    @Test func nothingChosenAsTheRightClickStaysNothing() throws {
        #expect(try rightClick("clock", "[widget.clock]\nright_click = \"none\"").said.isEmpty)
    }
    @Test func everyKindOfWidgetHasAMenu() throws {
        let home = Home()
        for kind in WidgetKinds.all {
            let name = WidgetKinds.builtIn.contains(kind.name) ? kind.name : "mine"
            let config = try home.config("[widget.\(name)]\n" + (name == "mine" ? "type = \"\(kind.name)\"" : ""))
            let menu = WidgetMenu(name, config)
            #expect(!menu.title.isEmpty && !menu.icon.isEmpty && menu.entries.count <= WidgetMenu.most, "\(kind.name)")
            for entry in menu.entries {
                #expect(
                    ["switch", "choice", "number"].contains(entry.setting.type) && entry.setting.problem(entry.value) == nil,
                    "\(kind.name) \(entry.setting.key)")
            }
            #expect(Set(menu.entries.map(\.setting.key)).count == menu.entries.count, "\(kind.name)")
            for action in kind.menu { #expect(Actions.isNamed(action) && menu.actions.contains { $0.name == action }, "\(kind.name) \(action)") }
        }
    }
    @Test func aWidgetOffersItsOwnSettingsFirst() throws {
        let config = try Home().config("[widget.music]\nartist = \"before\"")
        let menu = WidgetMenu("music", config)
        #expect(menu.entries.map(\.setting.key) == ["player", "art", "art_size", "artist", "hide_when"])
        #expect(menu.entries.first { $0.setting.key == "artist" }?.value as? String == "before")
    }
    @Test func nothingIsOfferedThatWouldMakeAWidgetVanish() throws {
        let config = try Home().config("")
        for name in ["clock", "control", "session"] {
            let keys = WidgetMenu(name, config).entries.map(\.setting.key)
            #expect(!keys.contains("show_icon") && !keys.contains("text"), "\(name) \(keys)")
            #expect(name != "clock" || !keys.contains("icon_size"))
        }
    }
    @Test func anExtensionsSettingsAppear() throws {
        let home = Home()
        let pet = home.folder.appendingPathComponent("extensions/pet")
        try FileManager.default.createDirectory(at: pet.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Project.store.appendingPathComponent("extensions/pet"), to: pet)
        let menu = WidgetMenu("pet", try home.config("[bar]\nright = [\"pet\"]"))
        #expect(menu.title == "Pet" && menu.entries.first?.setting.key == "animal" && menu.entries.first?.value as? String == "cat")
    }
    @Test func aChangeLandsInTheWidgetsOwnTable() throws {
        let home = Home("# mine\n[widget.music]\nart = true  # keep\n")
        let file = SettingsFile(home.file)
        try WidgetMenu.write(TomlEdit.literal(false), to: "art", of: "music", in: file)
        try WidgetMenu.write(TomlEdit.literal("before"), to: "artist", of: "music", in: file)
        try WidgetMenu.write(TomlEdit.literal(15.0), to: "size", of: "clock", in: file)
        let config = try Config(file: file)
        #expect(config.problems.isEmpty && config.own("music", "art") as? Bool == false && config.own("music", "artist") as? String == "before")
        #expect(config.own("clock", "size") as? Double == 15 && home.text()?.contains("[widget.clock]") == true)
        #expect(home.text()?.contains("art = false  # keep") == true && home.text()?.hasPrefix("# mine") == true)
    }
    @Test func theChangeReachesTheBar() throws {
        let sent = Wire.line(PanelReply.put(widget: "music", key: "art", literal: "false"))
        guard case .put("music", "art", "false") = try #require(Wire.read(PanelReply.self, sent)) else {
            Issue.record("changed on the way")
            return
        }
        #expect(PanelKinds.find("widget") != nil)
    }
    @Test func hidingTakesItOutOfTheBar() throws {
        let home = Home("[bar]\nleft = [\"clock\", \"music\"]\ncenter = []\nright = [\"g\"]\n[group.g]\nwidgets = [\"volume\", \"wifi\"]\n")
        for name in ["music", "wifi"] { WidgetMenu.hide(name, from: "main", in: home.file) }
        #expect(try Config(file: SettingsFile(home.file)).widgets == ["clock", "volume"])
    }
}
