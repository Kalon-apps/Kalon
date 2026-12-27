import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// Small extensions in a settings folder of their own.
extension Home {
    func add(_ id: String, _ more: String = "", name: String? = nil, code: String = "") {
        write("name = \"\(name ?? id.capitalized)\"\nicon = \"star\"\n" + more, to: "extensions/\(id)/extension.toml")
        write(code, to: "extensions/\(id)/main.lua")
    }
}

/// What the settings say about extensions in the control center.
@Suite struct ExtensionsAmongTheButtons {
    let home = Home()
    init() {
        #expect(Project.ready)
        home.add("one")
        home.add("two")
        home.add("wifi")
    }
    private func buttons(_ list: String) throws -> Config { try home.config("[control]\nshortcuts = \(list)\n") }

    @Test func anInstalledExtensionIsAButtonToo() throws {
        let config = try buttons(#"["two", "wifi", "lock", "one"]"#)
        #expect(config.problems.isEmpty, "\(config.problems)")
        #expect(config.inControl.map(\.id) == ["two", "one"], "Kalon's own Wi-Fi comes before an extension of that name")
        #expect(config.list("control", "shortcuts") == ["two", "wifi", "lock", "one"])
        #expect(try home.config("").inControl.isEmpty)
    }
    @Test func aNameNobodyKnowsIsAProblemAndTheRestStays() throws {
        let config = try buttons(#"["wifi", "gone", "one"]"#)
        #expect(config.problems.count == 1 && config.problems.first?.contains("gone") == true && config.problems.first?.contains("shortcuts") == true)
        #expect(config.list("control", "shortcuts") == ["wifi", "one"])
        // With nothing left of it the usual ones are there, as always.
        #expect(try buttons(#"["gone"]"#).list("control", "shortcuts").contains("dark_mode"))
        #expect(try buttons("[]").list("control", "shortcuts").isEmpty, "none at all is a choice")
        #expect(try home.config("[control]\npages = [\"one\"]").problems.count == 1, "only the buttons take extensions")
    }
    /// A settings file from before looks as it did.
    @Test func anOldFileIsAsItWas() throws {
        let config = try home.config("[control]\nshortcuts = [\"wifi\", \"screenshot\"]\nlabels = false\n")
        #expect(config.problems.isEmpty && config.list("control", "shortcuts") == ["wifi", "screenshot"] && !config.flag("control", "labels"))
    }
    @Test func theAuthorSuggestsAPlace() throws {
        home.add("three", "place = \"control\"\n")
        home.add("four", "place = \"moon\"\n")
        #expect(["one", "three", "four"].map { Extension.installed($0, home.folder)?.place } == [.bar, .control, .bar])
        for ext in Extension.list(Project.store.appendingPathComponent("extensions")) { #expect(ext.place == (ext.id == "recorder" ? .control : .bar), "\(ext.id)") }
    }
    @Test func whatAnExtensionSaysAboutItself() {
        let feed = Feed(Data(#"{"text":"4:59","active":true,"running":true}"#.utf8))
        #expect(feed.active && feed.running)
        #expect(!Feed(Data(#"{"text":"x","active":"yes","running":1.5}"#.utf8)).running && !Feed(Data("x".utf8)).active)
    }
}

/// One that is only in the control center, and in the middle of something, is a guest in the bar.
@Suite struct GuestsInTheBar {
    let home = Home()
    init() { home.add("one") }
    private func sides(_ text: String, bar: String = Config.main) throws -> [String] {
        let config = try #require(try home.config(text).hosting(["one"]).bar(bar))
        return ["left", "center", "right"].map { config.groups($0).map { $0.widgets.joined(separator: "+") }.joined(separator: " ") }
    }
    @Test func itStandsBesideTheControlCenter() throws {
        #expect(try sides("[bar]\nleft = [\"clock\"]\ncenter = []\nright = [\"volume\", \"control\", \"battery\"]") == ["clock", "", "volume control one battery"])
        #expect(try sides("[bar]\nleft = [\"control\", \"clock\"]\ncenter = []\nright = []") == ["control one clock", "", ""])
    }
    /// A group may be folded, and then only one of it is seen.
    @Test func besideAGroupAndNeverInIt() throws {
        #expect(try sides("[bar]\nleft = []\ncenter = []\nright = [[\"control\", \"volume\"], \"battery\"]") == ["", "", "control+volume one battery"])
        #expect(try sides("[bar]\nleft = []\ncenter = []\nright = [\"g\"]\n[group.g]\nwidgets = [\"volume\", \"control\"]") == ["", "", "volume+control one"])
    }
    @Test func withoutAControlCenterItIsTheLastOfTheRight() throws {
        #expect(try sides("[bar]\nleft = [\"clock\"]\ncenter = []\nright = [\"battery\"]") == ["clock", "", "battery one"])
    }
    /// In one bar only: the one with the control center, among those that are on.
    @Test func itIsInOneBar() throws {
        let two = "[bar]\nleft = [\"clock\"]\ncenter = []\nright = []\n[bars.side]\nposition = \"left\"\nleft = [\"control\"]\n"
        #expect(try sides(two) == ["clock", "", ""] && sides(two, bar: "side") == ["control one", "", ""])
        #expect(try sides(two + "enabled = false\n") == ["clock", "", "one"])
        #expect(try sides("[bar]\nenabled = false\nright = [\"control\"]\n[bars.side]\nleft = [\"clock\"]\n", bar: "side") == ["clock", "", "one"])
    }
    @Test func theSettingsAreTheSame() throws {
        let config = try home.config("[bar]\nleft = []\ncenter = []\nright = [\"control\"]\n")
        let hosting = config.hosting(["one"])
        #expect(hosting.inUse == ["control", "one"] && config.inUse == ["control"] && config.hosting([]).inUse == ["control"])
        #expect(TomlEdit.literal(hosting.root) == TomlEdit.literal(config.root))
        #expect(hosting.alone.contains("one"), "it draws its own box")
    }
}
