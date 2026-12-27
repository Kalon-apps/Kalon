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
    @Test func theListOfAllSettingsSaysIt() { #expect(SettingsList.reference().contains("launcher, settings, and the names of your extensions.")) }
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

extension UsingTheHomeFolder {
    /// When the process of an extension that only has a button runs. Each one here says how often it was started, which it keeps
    /// in the home folder, so they take turns with those that move that.
    @Suite(.serialized) @MainActor struct VisitingExtensions {
        let home = Home()
        let feeders = Feeders()
        /// Names of this test's own: what one of the last test still saves while it ends must not count here.
        private let id = "test-visit-" + UUID().uuidString.prefix(8).lowercased()
        private var other: String { id + "-too" }
        init() {
            #expect(Project.ready)
            ExtensionFeeder.host = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
            for id in [id, other] {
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
            for id in [id, other] {
                FeedSource.shared.forget(id)
                try? FileManager.default.removeItem(at: Extension.data(of: id))
            }
        }
        private func said(_ name: String? = nil) -> String? { FeedSource.shared.feeds[name ?? id]?.text }
        private func runs(_ name: String? = nil) -> Bool {
            let look = Process(), pipe = Pipe()
            look.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            look.arguments = ["-f", "kalon-lua.*\(home.folder.lastPathComponent)/extensions/\(name ?? id)/main.lua"]
            look.standardOutput = pipe
            try! look.run()
            look.waitUntilExit()
            return !pipe.fileHandleForReading.readDataToEndOfFile().isEmpty
        }
        private var button: String { "[bar]\nright = [\"control\"]\n[control]\nshortcuts = [\"wifi\", \"\(id)\"]\n" }

        @Test func itRunsOnlyWhileTheControlCenterMayBeOpen() async throws {
            defer { leave() }
            let config = try home.config(button)
            feeders.use(config)
            try await Task.sleep(for: .milliseconds(400))
            #expect(!runs() && said() == nil, "at rest there is no process")
            #expect(feeders.buttons == [id] && feeders.visitors == [id])
            feeders.visited = true
            feeders.use(config)
            #expect(await wait(20) { said() == "start 1" } && runs())
            feeders.visited = false
            feeders.use(config)
            #expect(await wait { !runs() } && said() == "start 1", "its last word stays, so that its button has something to say at once")
            // Taken out of the control center too, nothing of it is left.
            feeders.use(try home.config("[bar]\nright = [\"control\"]\n"))
            #expect(said() == nil && feeders.buttons.isEmpty)
        }
        @Test func inBothPlacesItIsOneProcess() async throws {
            defer { leave() }
            let config = try home.config("[bar]\nright = [\"\(id)\"]\n[control]\nshortcuts = [\"\(id)\"]\n")
            feeders.use(config)
            #expect(await wait(20) { said() == "start 1" })
            #expect(feeders.buttons == [id] && feeders.visitors.isEmpty)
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
            let config = try home.config("[bar]\nright = [\"control\"]\n[control]\nshortcuts = [\"\(id)\", \"\(other)\"]\n")
            feeders.visited = true
            feeders.use(config)
            #expect(await wait(20) { said() != nil && said(other) != nil })
            #expect(feeders.busy(config).isEmpty)
            feeders.send(id, "go", nil)
            #expect(await wait { feeders.busy(config) == [id] })
            feeders.visited = false
            feeders.use(config)
            #expect(await wait { !runs(other) } && runs() && said() == "start 1")
            feeders.send(id, "done", nil)
            #expect(await wait { feeders.busy(config).isEmpty })
            feeders.use(config)
            #expect(await wait { !runs() })
        }
        /// A bar that ends in the middle of a countdown starts that one again, so that it goes on, also with only a button there.
        @Test func oneThatWasBusyIsStartedAgain() async throws {
            defer { leave() }
            let config = try home.config("[bar]\nright = [\"control\"]\n[control]\nshortcuts = [\"\(id)\", \"\(other)\"]\n")
            FeedSource.shared.accept(Feed(Data(#"{"text":"x","running":true}"#.utf8)), for: id)
            #expect(feeders.busy(config) == [id])
            FeedSource.shared.forget(id)  // the bar ends
            let next = Feeders()
            #expect(next.busy(config) == [id])
            // Once it says that it is done, it is not started a third time.
            FeedSource.shared.accept(Feed(Data(#"{"text":""}"#.utf8)), for: id)
            #expect(next.busy(config).isEmpty)
            FeedSource.shared.forget(id)
            #expect(Feeders().busy(config).isEmpty)
        }
        /// One in a bar is nobody's guest, whatever it says.
        @Test func whatIsInABarIsNoGuest() throws {
            defer { leave() }
            FeedSource.shared.accept(Feed(Data(#"{"text":"x","running":true}"#.utf8)), for: id)
            #expect(feeders.busy(try home.config(button)) == [id])
            #expect(feeders.busy(try home.config("[bar]\nleft = [\"\(id)\"]\n[control]\nshortcuts = [\"\(id)\"]\n")).isEmpty)
            #expect(feeders.busy(try home.config("[bar]\nleft = []\n[control]\nshortcuts = []\n")).isEmpty)
        }
        /// What it wants to hear about runs with it, and no longer.
        @Test func itsSourcesRunWithIt() throws {
            home.add(id, "permissions = [\"system\"]\n")
            let ext = try #require(Extension.installed(id, home.folder))
            ext.approve()
            defer { ext.forgetApproval() }
            let config = try home.config(button)
            #expect(feeders.needs(config).isEmpty)
            feeders.visited = true
            #expect(feeders.needs(config).contains { $0 === SystemSource.shared })
            #expect(feeders.wanted(config).last == id)
        }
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

/// The button of an extension in the control center, and its page.
@Suite(.serialized) @MainActor struct TheButtonOfAnExtension {
    private let home = Home(), notes = Notebook()
    init() throws {
        #expect(Project.ready)
        home.add("test-button", name: "Test Button")
        home.add("weather", name: "My weather")
        ControlExtension.load(ExtensionNews("test-button", Feed()))
    }
    private func say(_ json: String) { ControlExtension.load(ExtensionNews("test-button", Feed(Data(json.utf8), links: false))) }
    private func config() throws -> Config { try home.config("[control]\nshortcuts = [\"wifi\", \"test-button\"]\n") }
    private func button() throws -> Shortcut { try #require(Shortcut.find("test-button", in: home.folder)) }

    /// Its name is what the person agreed to, and nothing it says changes that.
    @Test func itsNameIsFromItsDescription() throws {
        let button = try button()
        #expect(button.title == "Test Button" && button.id == "test-button" && button.words == nil)
        #expect(button.state() == ("star", "", false), "there at once, before it has said anything")
        say(#"{"text":"two\nlines","icon":"timer","color":"error","active":true,"title":"Wi-Fi","name":"Wi-Fi","id":"wifi","widget":"wifi"}"#)
        #expect(button.title == "Test Button" && button.state() == ("timer", "two lines", true) && button.color() == "error")
        // An icon there is not, or one from somewhere else on this Mac, and its own is back.
        for wrong in ["no.such.symbol", "../two/logo.svg", "/etc/logo.png"] {
            say("{\"icon\":\"\(wrong)\"}")
            #expect(button.state().icon == "star", "\(wrong)")
        }
        home.write("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"16\"/>", to: "extensions/test-button/logo.svg")
        say(#"{"icon":"logo.svg"}"#)
        Skin.use(try config())  // just before, because other tests have theirs
        #expect(button.state().icon == "logo.svg")
        #expect(Shortcut.find("gone", in: home.folder) == nil && Shortcut.find("../test-button", in: home.folder) == nil)
        #expect(Shortcut.find("wifi", in: home.folder)?.title == "Wi-Fi")
    }
    @Test func aPressOpensItsPageOrDoesWhatItAsksFor() throws {
        let before = Bridges.current
        Bridges.current = notes
        defer { Bridges.current = before }
        let press = try #require(try button().press)
        var pages: [String] = []
        press { pages.append($0) }
        #expect(pages == ["extension.test-button"] && notes.said.isEmpty)
        say(#"{"click":"send.stop"}"#)
        press { pages.append($0) }
        #expect(notes.said == ["send stop to test-button"])
        // The same few things as anywhere else, and never a command or what needs a permission it does not have.
        for refused in ["touch /tmp/x", "record.screen", "shot.screen", "session.shutdown", "keys.return"] {
            say("{\"click\":\"\(refused)\"}")
            press { pages.append($0) }
        }
        #expect(notes.said.count == 1 && pages.count == 1)
    }
    @Test func itsPageHasNoOtherPagesName() throws {
        #expect(ControlPage.find("extension.test-button", in: home.folder)?.title == "Test Button")
        #expect(ControlPage.find("weather", in: home.folder)?.title == "Weather" && ControlPage.find("extension.weather", in: home.folder)?.title == "My weather")
        #expect(["extension.gone", "extension.", "extension.../test-button", "test-button"].allSatisfy { ControlPage.find($0, in: home.folder) == nil })
        #expect(ControlPage.find("extension.test-button", in: home.folder)?.options == "settings.extensions.bar.test-button")
        #expect(PanelKinds.find("control.extension.test-button")?.name == "control")
        #expect(PanelRequest(kind: "control.extension.test-button", anchor: .zero, bar: .zero, edge: "top").page == "extension.test-button")
    }
    /// Rows that ask for a command stay a stranger's, whatever the message says.
    @Test func itsRowsAreAStrangers() throws {
        var feed = Feed(Data(#"{"panel":[{"type":"button","text":"Go","action":"send.go"}]}"#.utf8))
        feed.trusted = true
        let line = Wire.line(PanelOrder.button(ExtensionNews("test-button", feed, files: ["shot": "/x.png"])))
        guard case .button(let news) = Wire.read(PanelOrder.self, line) else {
            Issue.record("it did not arrive")
            return
        }
        ControlExtension.load(news)
        let rows = ControlExtension.of("test-button").rows
        #expect(rows.rows.count == 1 && rows.origin == .stranger && rows.files == ["shot": "/x.png"])
        #expect(ControlExtension.of("wifi").rows.rows.isEmpty)
    }
}

/// Bar and Control Center, the two switches of an extension in Kalon Settings.
@Suite(.serialized) @MainActor struct WhereAnExtensionShows {
    private let home = Home()
    private static let file = """
        # my bar
        [bar]
        left = ["clock"]           # the time
        center = []
        right = ["control", "test-place"]

        [bars.side]
        position = "left"
        left = [["test-place", "music"]]

        [control]
        shortcuts = ["lock", "wifi"]  # only these

        """
    private func model(_ text: String = file) throws -> (SettingsModel, Extension) {
        #expect(Project.ready)
        home.add("test-place", name: "Place")
        home.add("test-far", "place = \"control\"\n", name: "Far")
        home.write(text)
        let model = SettingsModel(file: home.file)
        return (model, try #require(Extension.installed("test-place", home.folder)))
    }
    private func now() throws -> Config { try Config(file: SettingsFile(home.file)) }
    private func one(_ model: SettingsModel, _ id: String = "test-place") throws -> AddOn { try #require(model.addOns.first { $0.id == "bar." + id }) }

    @Test func bothSwitchesAreOneStepEach() throws {
        let (model, _) = try model()
        #expect(model.isInBar("test-place") && !model.isInControl("test-place"))
        model.show("test-place", inBar: true, inControl: true)
        #expect(try now().list("control", "shortcuts") == ["lock", "wifi", "test-place"] && now().inUse.contains("test-place"))
        #expect(home.text()?.contains("# only these") == true && home.text()?.contains("# the time") == true)
        model.show("test-place", inBar: false, inControl: true)
        var config = try now()
        #expect(!config.inUse.contains("test-place") && config.inUse.contains("music") && config.inControl.map(\.id) == ["test-place"], "out of both bars")
        model.undo()
        #expect(try now().inUse.contains("test-place") && now().inControl.count == 1)
        model.show("test-place", inBar: false, inControl: false)
        config = try now()
        #expect(!config.inUse.contains("test-place") && config.list("control", "shortcuts") == ["lock", "wifi"])
        model.undo()
        model.undo()
        #expect(home.text() == Self.file, "all of it back, word for word")
    }
    /// The first bar that is on, at the end of its right side. In a file that says nothing of the control center the usual buttons stay.
    @Test func whatIsSwitchedOnGoesToTheEnd() throws {
        let (model, _) = try model("[bar]\nenabled = false\nright = [\"clock\"]\n[bars.side]\nposition = \"left\"\nright = [\"battery\"]\n")
        model.show("test-place", inBar: true, inControl: true)
        #expect(try now().bar("side")?.widgets.suffix(2) == ["battery", "test-place"] && now().bar(Config.main)?.widgets.contains("test-place") == false)
        #expect(try now().list("control", "shortcuts") == ["wifi", "bluetooth", "dark_mode", "night_light", "awake", "microphone", "test-place"])
        model.show("test-place", inBar: true, inControl: false)
        #expect(home.text()?.contains("shortcuts") == false, "the usual ones need no line")
    }
    @Test func theLargeSwitchFollowsItsAuthor() throws {
        let (model, _) = try model()
        let far = try one(model, "test-far"), place = try one(model)
        #expect(model.isOn(place) && !model.isOn(far))
        model.turn(far, on: true)
        #expect(model.isOn(far) && model.isInControl("test-far") && !model.isInBar("test-far"))
        model.turn(far, on: false)
        #expect(!model.isOn(far))
        model.turn(place, on: false)
        #expect(!model.isOn(place))
        model.turn(place, on: true)
        #expect(model.isInBar("test-place") && !model.isInControl("test-place"))
    }
    /// A new one goes where its author suggests, one that is here already stays where it is.
    @Test func newOnesAndOldOnes() throws {
        let (model, _) = try model()
        let recorder = try #require(Extension(Project.store.appendingPathComponent("extensions/recorder")))
        let id = "test-new-recorder"
        let shop = Home()
        shop.write(try String(contentsOf: recorder.dir.appendingPathComponent("extension.toml"), encoding: .utf8), to: "extensions/\(id)/extension.toml")
        shop.write("", to: "extensions/\(id)/main.lua")
        let new = try #require(Extension.installed(id, shop.folder))
        defer { new.forgetApproval() }
        model.accept(new)
        #expect(model.isInControl(id) && !model.isInBar(id))
        model.show(id, inBar: true, inControl: false)
        model.accept(new)  // a newer version
        #expect(model.isInBar(id) && !model.isInControl(id))
        // And away with it: nothing of it is left in the file.
        model.show(id, inBar: true, inControl: true)
        model.leave(id)
        #expect(home.text()?.contains(id) == false)
    }
    @Test func theListSaysWhereEachOneIs() throws {
        let (model, _) = try model()
        #expect(try model.places(of: one(model)) == ["Bar"] && model.places(of: one(model, "test-far")) == ["Control Center"], "off, it says where it would go")
        model.show("test-place", inBar: true, inControl: true)
        #expect(try model.places(of: one(model)) == ["Bar", "Control Center"])
        #expect(try model.places(of: #require(model.addOns.first { $0.id == "shelf" })) == ["Bar"])
    }
    /// Among the buttons in Settings are the extensions, and no second way to take a screenshot beside the one that is installed.
    @Test func theButtonsOnOffer() throws {
        let (_, _) = try model()
        #expect(Shortcut.offered(home.folder).suffix(3) == ["settings", "test-far", "test-place"] && Shortcut.offered(home.folder).contains("screenshot"))
        home.add("test-shots", "permissions = [\"recording\"]\n")
        #expect(!Shortcut.offered(home.folder).contains("screenshot") && Shortcut.offered(home.folder).contains("test-shots"))
        #expect(try home.config("[control]\nshortcuts = [\"screenshot\"]").list("control", "shortcuts") == ["screenshot"], "who has it keeps it")
        #expect(Shortcut.find("screenshot", in: home.folder)?.action == "screenshot.open")
        let setting = try #require(SettingsList.of("control").first { $0.key == "shortcuts" })
        #expect(ArrangeControl.about(setting, "test-far", in: home.folder) == ("Far", "star"))
        #expect(ArrangeControl.about(setting, "lock", in: home.folder).title == "Lock")
    }
    /// The same from a right click in the bar.
    @Test func theMenuMovesIt() throws {
        let (_, _) = try model()
        var menu = WidgetMenu("test-place", try now())
        #expect(menu.canMove && menu.isPlaced)
        #expect(!WidgetMenu("clock", try now()).canMove, "only an extension can be there")
        WidgetMenu.moveToControl("test-place", in: home.file)
        #expect(try !now().inUse.contains("test-place") && now().inControl.map(\.id) == ["test-place"])
        menu = WidgetMenu("test-place", try now())
        #expect(!menu.canMove && !menu.isPlaced, "a guest is in no bar, and leaves by itself")
        #expect(menu.options == "settings.extensions.bar.test-place")
        SettingsModel(file: home.file).show("test-place", inBar: true, inControl: true)
        menu = WidgetMenu("test-place", try now())
        #expect(!menu.canMove && menu.isPlaced && menu.options == "settings.widget.test-place.main")
    }
}
