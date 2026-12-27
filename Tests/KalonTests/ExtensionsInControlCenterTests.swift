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
        #expect(config.files.contains(home.folder.appendingPathComponent("extensions/two/main.lua")), "a changed one starts again")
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

/// When the process of an extension that only has a button runs. Each one here says how often it was started.
@Suite(.serialized) @MainActor struct VisitingExtensions {
    let home = Home()
    let feeders = Feeders()
    init() {
        #expect(Project.ready)
        ExtensionFeeder.host = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
        for id in ["test-visit", "test-visit-too"] {
            home.add(
                id, code: """
                    local data = kalon.load(); data.starts = (data.starts or 0) + 1; kalon.save(data)
                    local function show(running) kalon.show { text = "start " .. data.starts, running = running } end
                    kalon.on("go", function() show(true) end)
                    kalon.on("done", function() show(false) end)
                    show(false)
                    """)
        }
    }
    private func leave() {
        feeders.stop()
        for id in ["test-visit", "test-visit-too"] {
            FeedSource.shared.forget(id)
            try? FileManager.default.removeItem(at: Extension.data(of: id))
        }
    }
    private func said(_ id: String = "test-visit") -> String? { FeedSource.shared.feeds[id]?.text }
    private func runs(_ id: String = "test-visit") -> Bool {
        let look = Process(), pipe = Pipe()
        look.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        look.arguments = ["-f", "kalon-lua.*\(home.folder.lastPathComponent)/extensions/\(id)/main.lua"]
        look.standardOutput = pipe
        try! look.run()
        look.waitUntilExit()
        return !pipe.fileHandleForReading.readDataToEndOfFile().isEmpty
    }
    private let button = "[bar]\nright = [\"control\"]\n[control]\nshortcuts = [\"wifi\", \"test-visit\"]\n"

    @Test func itRunsOnlyWhileTheControlCenterMayBeOpen() async throws {
        defer { leave() }
        let config = try home.config(button)
        feeders.use(config)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!runs() && said() == nil, "at rest there is no process")
        #expect(feeders.buttons == ["test-visit"] && feeders.visitors == ["test-visit"])
        feeders.visited = true
        feeders.use(config)
        #expect(await wait { said() == "start 1" } && runs())
        feeders.visited = false
        feeders.use(config)
        #expect(await wait { !runs() } && said() == "start 1", "its last word stays, so that its button has something to say at once")
        // Taken out of the control center too, nothing of it is left.
        feeders.use(try home.config("[bar]\nright = [\"control\"]\n"))
        #expect(said() == nil && feeders.buttons.isEmpty)
    }
    @Test func inBothPlacesItIsOneProcess() async throws {
        defer { leave() }
        let config = try home.config("[bar]\nright = [\"test-visit\"]\n[control]\nshortcuts = [\"test-visit\"]\n")
        feeders.use(config)
        #expect(await wait { said() == "start 1" })
        #expect(feeders.buttons == ["test-visit"] && feeders.visitors.isEmpty)
        for on in [true, false, true] {
            feeders.visited = on
            feeders.use(config)
        }
        try await Task.sleep(for: .milliseconds(400))
        #expect(runs() && said() == "start 1")
    }
    /// A countdown goes on when the control center closes, and is over when it says so.
    @Test func oneThatIsBusyGoesOn() async throws {
        defer { leave() }
        let config = try home.config("[bar]\nright = [\"control\"]\n[control]\nshortcuts = [\"test-visit\", \"test-visit-too\"]\n")
        feeders.visited = true
        feeders.use(config)
        #expect(await wait { said() != nil && said("test-visit-too") != nil })
        #expect(feeders.busy(config).isEmpty)
        feeders.send("test-visit", "go", nil)
        #expect(await wait { feeders.busy(config) == ["test-visit"] })
        feeders.visited = false
        feeders.use(config)
        #expect(await wait { !runs("test-visit-too") } && runs() && said() == "start 1")
        feeders.send("test-visit", "done", nil)
        #expect(await wait { feeders.busy(config).isEmpty })
        feeders.use(config)
        #expect(await wait { !runs() })
    }
    /// One in a bar is nobody's guest, whatever it says.
    @Test func whatIsInABarIsNoGuest() throws {
        defer { leave() }
        FeedSource.shared.accept(Feed(Data(#"{"text":"x","running":true}"#.utf8)), for: "test-visit")
        #expect(feeders.busy(try home.config(button)) == ["test-visit"])
        #expect(feeders.busy(try home.config("[bar]\nleft = [\"test-visit\"]\n[control]\nshortcuts = [\"test-visit\"]\n")).isEmpty)
        #expect(feeders.busy(try home.config("[bar]\nleft = []\n[control]\nshortcuts = []\n")).isEmpty)
    }
    /// What it wants to hear about runs with it, and no longer.
    @Test func itsSourcesRunWithIt() throws {
        home.add("test-visit", "permissions = [\"system\"]\n")
        let ext = try #require(Extension.installed("test-visit", home.folder))
        ext.approve()
        defer { ext.forgetApproval() }
        let config = try home.config(button)
        #expect(feeders.needs(config).isEmpty)
        feeders.visited = true
        #expect(feeders.needs(config).contains { $0 === SystemSource.shared })
        #expect(feeders.wanted(config).last == "test-visit")
    }
}

extension UsingTheHomeFolder.TheBarAndTheRecorder {
    private func inControl(_ more: String = "") throws -> Config {
        _ = try install()
        return try home.config("[bar]\nright = [\"control\"]\n[control]\nshortcuts = [\"test-recorder\"]\n" + more)
    }
    private func forget() { Extension.installed("test-recorder", home.folder)?.forgetApproval() }

    /// The red dot comes into the bar for as long as it records, so the extension need not be placed there.
    @Test func aButtonInTheControlCenterIsEnough() async throws {
        let config = try inControl()
        defer { forget() }
        recorder.told = { _, _ in }
        // The dot is asked for before it is asked whether anybody can see it.
        var phases: [String] = []
        recorder.seen = { [recorder] _ in
            phases.append(recorder.phase + (recorder.isInSight ? " dot" : ""))
            return true
        }
        #expect(!recorder.isInSight)
        recorder.obey("screen", config)
        #expect(await wait { recorder.phase == "recording" } && recorder.isInSight && phases == ["starting dot"])
        #expect(home.text("asked")?.contains("resolution=original") == true)
        // Out of the bar it never was in, or into the bar as well: it goes on.
        recorder.follow(config)
        recorder.follow(try home.config("[bar]\nright = [\"test-recorder\"]\n[control]\nshortcuts = []\n"))
        #expect(recorder.phase == "recording")
        recorder.follow(try home.config("[bar]\nright = []\n[control]\nshortcuts = []\n"))
        #expect(await wait { recorder.phase == "idle" } && !recorder.isInSight && home.text("heard") == "stop\n")
    }
    /// A button is no permission.
    @Test func aButtonMayNotRecordByItself() async throws {
        _ = try install("[]")
        defer { forget() }
        let config = try home.config("[bar]\nright = []\n[control]\nshortcuts = [\"test-recorder\"]\n")
        var told: [String] = []
        recorder.told = { told.append($1) }
        recorder.obey("screen", config)
        try await Task.sleep(for: .milliseconds(200))
        #expect(recorder.phase == "idle" && home.text("asked") == nil && told.count == 1)
        #expect(!Extension.mayRecord("test-recorder"))
    }
    /// It says whether it records, and is not asked: only Kalon knows.
    @Test func theDotIsNotUpToTheExtension() throws {
        let config = try inControl()
        defer {
            forget()
            FeedSource.shared.forget("test-recorder")
        }
        FeedSource.shared.accept(Feed(Data(#"{"text":"0:05","running":true}"#.utf8)), for: "test-recorder")
        #expect(Feeders().busy(config).isEmpty)
    }
    /// The countdown of a screenshot is in sight, and gone before the picture is taken.
    @Test func aScreenshotShowsOnlyItsCountdown() async throws {
        let config = try inControl()
        defer { forget() }
        recorder.told = { _, _ in }
        var seen: [Bool] = []
        for (count, shows) in [("5", true), ("2", true), ("1", false)] {
            home.write("#!/bin/sh\necho 'count \(count)'\nread line\necho cancelled\n", to: "record")
            recorder.obey("screen", config, shot: true)
            #expect(!recorder.isInSight)
            #expect(await wait { recorder.message["count"] as? Int == Int(count) })
            seen.append(recorder.isInSight == shows)
            recorder.obey("stop", config)
            #expect(await wait { recorder.phase == "idle" })
        }
        #expect(seen == [true, true, true])
    }
}
