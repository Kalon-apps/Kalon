import AppKit
import Testing

@testable import Kalon

/// An extension's data folder is in the home folder, so these take turns with the tests that move it.
extension UsingTheHomeFolder {
    /// The bar's side of the recorder, with a program that only pretends: nothing looks at the screen.
    @Suite(.serialized) @MainActor struct TheBarAndTheRecorder {
        let home = Home()
        let recorder = Recorder()

        init() throws {
            _ = Project.ready
            home.write(
                """
                #!/bin/sh
                echo "$@" > '\(home.folder.path)/asked'
                echo 'fix microphone.access'
                echo 'count 2'
                echo 'recording /tmp/a b.mov'
                while read line; do echo "$line" >> '\(home.folder.path)/heard'; [ "$line" = stop ] && break; done
                echo 'saved /tmp/a b.mov'
                """, to: "record")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.folder.appendingPathComponent("record").path)
            Recorder.program = home.folder.appendingPathComponent("record")
        }
        func install(_ permissions: String = "[\"recording\"]", id: String = "test-recorder", approve: Bool = true) throws -> Config {
            home.write(
                "name = \"Rec\"\npermissions = \(permissions)\n[[setting]]\nkey = \"resolution\"\nname = \"R\"\ntype = \"choice\"\noptions = [\"original\", \"720p\"]\ndefault = \"original\"\n[[setting]]\nkey = \"pointer\"\nname = \"P\"\ntype = \"switch\"\ndefault = true\n",
                to: "extensions/\(id)/extension.toml")
            home.write("", to: "extensions/\(id)/main.lua")
            let ext = try #require(Extension.installed(id, home.folder))
            if approve { ext.approve() } else { ext.forgetApproval() }
            return try home.config("[bar]\nright=[\"\(id)\"]\n[widget.\(id)]\nresolution = \"720p\"\n")
        }

        @Test func itStartsWithTheSettingsAndStops() async throws {
            let config = try install()
            defer { Extension.installed("test-recorder", home.folder)?.forgetApproval() }
            var told: [String] = []
            recorder.told = { told.append($1) }
            recorder.obey("toggle", config)
            #expect(await wait { recorder.phase == "recording" })
            let asked = try #require(home.text("asked"))
            #expect(asked.hasPrefix("screen ") && asked.contains("resolution=720p") && asked.contains("pointer=true") && asked.contains("remember="))
            #expect(recorder.message["phase"] as? String == "recording" && recorder.message["file"] == nil)
            #expect(recorder.message["what"] as? String == "screen" && recorder.message["fix"] as? String == "microphone.access")
            #expect(Widget.mustShow == ["test-recorder"])
            #expect((recorder.message["seconds"] as? Double ?? -1) >= 0)
            recorder.obey("window", config)  // one at a time
            recorder.obey("toggle", config)
            #expect(await wait { recorder.phase == "idle" })
            #expect(recorder.message["file"] as? String == "a b.mov")
            #expect(home.text("heard") == "stop\n" && recorder.last?.path == "/tmp/a b.mov" && home.text("asked") == asked)
            #expect(told == ["Saved a b.mov in /tmp."] && Widget.mustShow.isEmpty)
        }
        /// What the recorder was started with.
        private func start(_ config: Config, _ how: (() -> Void) -> Void = { $0() }) async -> String {
            try? FileManager.default.removeItem(at: home.folder.appendingPathComponent("asked"))
            how { recorder.obey("screen", config) }
            #expect(await wait { recorder.phase == "recording" })
            let asked = home.text("asked") ?? ""
            recorder.obey("stop", config)
            #expect(await wait { recorder.phase == "idle" })
            return asked
        }
        @Test func whatNobodyWouldSeeIsAnnounced() async throws {
            let config = try install()
            defer { Extension.installed("test-recorder", home.folder)?.forgetApproval() }
            recorder.told = { _, _ in }
            let outside = await start(config) { recorder.fromOutside($0) }
            #expect(outside.contains(" announce=outside ") && !outside.contains("without="))
            let own = await start(config)
            #expect(own.hasPrefix("screen ") && !own.contains("announce="))  // the start after it is its own again
            recorder.panels = { 4321 }
            var asked: [String] = []
            recorder.seen = {
                asked.append($0)
                return false
            }
            let hidden = await start(config)
            #expect(hidden.contains(" announce=unseen ") && hidden.contains(" without=4321 ") && asked == ["test-recorder"])
        }
        @Test func takingItOffTheBarStopsTheRecording() async throws {
            let config = try install()
            defer { Extension.installed("test-recorder", home.folder)?.forgetApproval() }
            recorder.told = { _, _ in }
            recorder.obey("screen", config)
            #expect(await wait { recorder.phase == "recording" })
            recorder.follow(config)
            #expect(recorder.phase == "recording")
            recorder.follow(try home.config("[bar]\nright=[]\n"))
            #expect(await wait { recorder.phase == "idle" })
            #expect(home.text("heard") == "stop\n")
        }
        /// The red dot and the way to stop it are the extension's. Without one nothing is recorded.
        @Test(arguments: ["off", "not allowed", "other"]) func nothingIsRecordedUnseen(_ why: String) async throws {
            var config = try install(why == "other" ? "[]" : "[\"recording\"]", approve: why != "not allowed")
            if why == "off" { config = try home.config("[bar]\nright=[]\n") }
            defer { Extension.installed("test-recorder", home.folder)?.forgetApproval() }
            var told: [String] = []
            recorder.told = { told.append($1) }
            recorder.obey("screen", config)
            try await Task.sleep(for: .milliseconds(300))
            #expect(recorder.phase == "idle" && home.text("asked") == nil && told.count == 1 && told[0].contains("Screen Capture"))
        }
        @Test func whatGoesWrongIsSaid() async throws {
            let config = try install()
            defer { Extension.installed("test-recorder", home.folder)?.forgetApproval() }
            home.write("#!/bin/sh\necho 'problem Allow Kalon first.'\nexit 1\n", to: "record")
            var told: [String] = []
            recorder.told = { told.append($1) }
            recorder.obey("screen", config)
            #expect(await wait { recorder.phase == "idle" && !told.isEmpty })
            #expect(told == ["Allow Kalon first."] && recorder.message["problem"] as? String == "Allow Kalon first.")
            // And one that just dies.
            home.write("#!/bin/sh\nexit 9\n", to: "record")
            recorder.obey("screen", config)
            #expect(await wait { recorder.phase == "idle" && told.count == 2 })
        }
    }
}

@Suite(.serialized) @MainActor struct WhoMayRecord {
    /// A click in an extension's panel counts as a stranger's: only one that was allowed to may start a recording.
    @Test func anExtensionNeedsTheRightToRecord() throws {
        _ = Project.ready
        let home = Home()
        let book = Notebook()
        let before = Bridges.current
        Bridges.current = book
        defer { Bridges.current = before }
        home.write("name = \"A\"\npermissions = [\"recording\"]\n", to: "extensions/test-may/extension.toml")
        home.write("name = \"B\"\n", to: "extensions/test-maynot/extension.toml")
        let may = try #require(Extension.installed("test-may", home.folder))
        may.approve()
        defer { may.forgetApproval() }
        let starts = ["record.screen", "record.region", "record.window", "record.toggle", "shot.screen", "shot.region", "shot.window"]
        for action in starts + ["record.open", "record.show", "record.copy", "record.shrink", "shot.open", "shot.show", "shot.copy"] {
            #expect(!Actions.perform(action, by: .stranger, widget: "test-maynot"), "\(action)")
            #expect(Actions.perform(action, by: .stranger, widget: "test-may"), "\(action)")
            // A command for the launcher comes like this. Only starting is offered there: not what hands films and pictures around.
            #expect(Actions.perform(action, by: .stranger) == starts.contains(action), "\(action)")
            #expect(Actions.perform(action))
        }
        for order in ["bar shotScreen", "bar shotRegion", "bar shotWindow"] { #expect(book.said.filter { $0 == order }.count == 3, "\(order)") }
        #expect(book.said.filter { $0 == "bar shotOpen" }.count == 2)
        #expect(Actions.perform("record.stop", by: .stranger, widget: "test-maynot"), "anyone may stop")
        #expect(book.said.filter { $0 == "bar recordScreen" }.count == 3 && book.said.last == "bar recordStop")
    }
    /// An extension's panel may change the extension's own settings, and only to what its settings page offers too.
    @Test func aPanelMayOnlyChooseAmongItsOwnOptions() throws {
        let home = Home("[bar]\nright = [\"test-choice\"]\n")
        let book = Notebook()
        let (before, worn) = (Bridges.current, Skin.config)
        Bridges.current = book
        defer {
            Bridges.current = before
            if let worn { Skin.use(worn) }
        }
        Skin.use(try Config(file: SettingsFile(home.file)))
        home.write(
            "name = \"A\"\n[[setting]]\nkey = \"sound\"\ntype = \"choice\"\noptions = [\"Mac\", \"both\"]\n[[setting]]\nkey = \"folder\"\ntype = \"text\"\n",
            to: "extensions/test-choice/extension.toml")
        func choose(_ key: String, _ value: String, _ widget: String? = "test-choice") -> Bool {
            Actions.perform("setting." + key, by: .stranger, widget: widget, value: .text(value))
        }
        #expect(choose("sound", "both") && book.said == ["put test-choice.sound = \"both\""])
        #expect(!choose("sound", "loud") && !choose("folder", "/") && !choose("gone", "both") && !choose("sound", "both", nil) && !choose("sound", "both", "other"))
        #expect(book.said.count == 1)
    }
    @Test func aClickOnTheWidgetCanBeNamed() {
        let feed = Feed(Data(#"{"text":"0:05","click":"record.stop"}"#.utf8))
        #expect(feed.click == "record.stop")
        #expect(Feed(Data(#"{"text":"x","click":"link.https://a.example"}"#.utf8), links: false).click == nil)
        #expect(Feed(Data(#"{"text":"x","click":""}"#.utf8)).click == nil)
        let row = #"{"panel":[{"type":"buttons","items":[{"text":"a","action":"link.https://a.example"},{"text":"b","action":"record.stop"}]}]}"#
        func items(_ links: Bool) -> Int? { (Feed(Data(row.utf8), links: links).panel.first?["items"] as? [Table])?.count }
        #expect(items(false) == 1 && items(true) == 2, "a link among several buttons needs the internet too")
    }
    @Test func theyAreActionsWithNames() {
        for name in ["record.screen", "record.region", "record.window", "record.toggle", "record.stop", "shot.screen", "shot.region", "shot.window"] {
            #expect(Actions.choice(name) != nil, "\(name)")
        }
        let commands = Set(Actions.all.filter(\.launcher).map(\.name).filter { $0.hasPrefix("record.") })
        #expect(commands == ["record.region", "record.window", "record.stop"])  // the whole screen is kalon-record.lua
        #expect(Set(Actions.all.filter(\.launcher).map(\.name).filter { $0.hasPrefix("shot.") }) == ["shot.screen", "shot.region", "shot.window"])
        #expect(["shot.open", "shot.show", "shot.copy"].allSatisfy { Actions.choice($0) == nil })
    }
}
