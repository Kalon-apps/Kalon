import Foundation
import Testing

@testable import Kalon

@Suite struct BarsKeptUnderAName {
    static let top = """
        # my settings

        # the bar on top
        [bar]
        position = "top"  # an edge
        left = ["clock"]
        start_at_login = true
        wm_room = true

        [theme]
        source = "nord"

        [widget.clock]
        size = 15

        # not about the bar
        [weather]
        town = "Pune"

        """
    let home = Home(Self.top)
    var bars: SavedBars { SavedBars(SettingsFile(home.file)) }
    func now() throws -> Table { try Toml.parse(home.text() ?? "") }
    init() { #expect(Project.ready) }

    @Test func aSavedBarHoldsOnlyTheBar() throws {
        try bars.save("Work")
        let kept = try #require(home.text("bars/Work.toml"))
        #expect(kept.contains("# an edge") && kept.contains("# the bar on top"))
        #expect(!kept.contains("weather") && !kept.contains("nord") && !kept.contains("start_at_login") && !kept.contains("wm_room"))
        #expect(bars.names == ["Work"] && bars.current == "Work" && !bars.changed)
    }
    @Test func switchingBringsBackEverythingAboutTheBarAndNothingElse() throws {
        try bars.save("Work")
        try bars.settings.put("bar", "position", "left")
        try bars.settings.put("widget.music", "size", 20.0)
        try bars.save("Side")
        try bars.settings.put("theme", "source", "dracula")
        try bars.settings.put("bar", "start_at_login", false)
        try bars.use("Work")
        let table = try now()
        #expect(table.get(["bar", "position"]) as? String == "top" && table.get(["widget", "music"]) == nil)
        #expect(table.get(["theme", "source"]) as? String == "dracula" && table.get(["bar", "start_at_login"]) as? Bool == false)
        #expect(table.get(["bar", "wm_room"]) as? Bool == true && table.get(["weather", "town"]) as? String == "Pune")
        #expect(home.text()?.hasPrefix("# my settings\n") == true && home.text()?.contains("# not about the bar") == true)
        #expect(bars.current == "Work" && bars.names == ["Side", "Work"])  // nothing was unsaved, so no copy
        try bars.use("Side")
        #expect(try now().get(["widget", "music", "size"]) as? Double == 20)
    }
    @Test func goingBackAndForthLeavesTheFileAsItWas() throws {
        try bars.save("Work")
        try bars.settings.put("bar", "position", "left")
        try bars.save("Side")
        try bars.use("Work")
        let first = home.text()
        for _ in 0..<3 {
            try bars.use("Side")
            try bars.use("Work")
        }
        #expect(home.text() == first)
    }
    @Test func unsavedChangesAreKept() throws {
        try bars.save("Work")
        try bars.settings.put("bar", "position", "left")
        try bars.save("Side")
        try bars.settings.put("bar", "gap", 9.0)
        #expect(bars.changed)
        try bars.use("Work")
        #expect(bars.names == ["Side", "Side (unsaved)", "Work"])
        try bars.use("Side (unsaved)")
        #expect(try now().get(["bar", "gap"]) as? Double == 9)
    }
    @Test func aBarNeverSavedIsKeptToo() throws {
        home.write("[bar]\nposition = \"left\"\n", to: "bars/Side.toml")
        try bars.use("Side")
        #expect(bars.names == ["Side", "Unsaved"])
    }
    @Test func settingsWrittenWithoutASectionWorkAsWell() throws {
        home.write("bar.position = \"top\"\ntheme.source = \"nord\"\nstyle = { size = 12 }\n")
        try bars.save("Short")
        try bars.settings.put("bar", "position", "left")
        try bars.settings.put("style", "size", 14.0)
        try bars.save("Side")
        try bars.use("Short")
        let table = try now()
        #expect(table.get(["bar", "position"]) as? String == "top" && table.get(["style", "size"]) as? Double == 12)
        #expect(table.get(["theme", "source"]) as? String == "nord")
    }
    @Test func brokenFilesAndBadNamesChangeNothing() throws {
        home.write("[bar\n", to: "bars/Broken.toml")
        #expect(throws: (any Error).self) { try bars.use("Broken") }
        #expect(throws: (any Error).self) { try bars.use("Gone") }
        for name in ["", "../out", ".hidden", "a/b"] { #expect(throws: (any Error).self) { try bars.save(name) } }
        #expect(home.text() == Self.top)
    }
    @Test func aNewNameFollowsTheBarInUse() throws {
        try bars.save("Work")
        try bars.rename("Work", "Desk")
        #expect(bars.names == ["Desk"] && bars.current == "Desk" && !bars.changed)
        try bars.settings.put("bar", "position", "left")
        try bars.save("Side")
        #expect(throws: (any Error).self) { try bars.rename("Side", "Desk") }
        #expect(bars.names == ["Desk", "Side"])
    }
    @Test func theNextOneComesRound() throws {
        #expect(bars.next == nil)
        try bars.save("Work")
        try bars.settings.put("bar", "position", "left")
        try bars.save("Side")
        #expect(bars.next == "Work")
        try bars.use("Work")
        #expect(bars.next == "Side")
        #expect(Actions.isNamed("bar.use.Work") && Actions.isNamed("bar.next") && BarChange("use.../x") == nil)
        #expect(BarChange("use.My bar 2.0")?.words == "use.My bar 2.0")
        #expect(try home.config(home.text()!).problems == [])
    }
    /// With several bars all of them are kept, in their order and on their screens.
    @Test func allBarsAreKeptTogether() throws {
        try bars.save("One")
        home.write(home.text()! + "\n# at the side\n[bars.side]\nposition = \"left\"  # near the hand\nscreens = \"Dell\"\nleft = [\"clock\"]\n\n[bars.low]\nposition = \"bottom\"\n")
        #expect(bars.changed)
        try bars.save("Three")
        #expect(home.text("bars/Three.toml")?.contains("# near the hand") == true)
        let three = home.text()
        try bars.use("One")
        #expect(try now().get(["bars"]) == nil && now().get(["weather", "town"]) as? String == "Pune", "an older file knows one bar")
        #expect(bars.names == ["One", "Three"])
        try bars.use("Three")
        let config = try Config(file: SettingsFile(home.file))
        #expect(config.problems == [] && config.names == ["main", "side", "low"] && config.bar("side")?.root.get(["bar", "screens"]) as? String == "Dell")
        try bars.use("One")
        try bars.use("Three")
        #expect(try NSDictionary(dictionary: now()).isEqual(to: Toml.parse(three!)))
    }
}
