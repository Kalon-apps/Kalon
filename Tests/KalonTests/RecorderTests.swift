import AppKit
import Testing

@testable import Kalon

/// The bar's side of the recorder, with a program that only pretends: nothing looks at the screen.
@Suite(.serialized) @MainActor struct TheBarAndTheRecorder {
    private let home = Home()
    private let recorder = Recorder()
    private var heard: URL { home.folder.appendingPathComponent("heard") }

    init() throws {
        _ = Project.ready
        home.write(
            """
            #!/bin/sh
            echo "$@" > '\(home.folder.path)/asked'
            echo 'count 2'
            echo 'recording /tmp/a b.mov'
            while read line; do echo "$line" >> '\(home.folder.path)/heard'; [ "$line" = stop ] && break; done
            echo 'saved /tmp/a b.mov'
            """, to: "record")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.folder.appendingPathComponent("record").path)
        Recorder.program = home.folder.appendingPathComponent("record")
    }
    private func install(_ permissions: String = "[\"recording\"]", id: String = "test-recorder", approve: Bool = true) throws -> Config {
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
        recorder.told = { told.append($0) }
        recorder.obey("toggle", config)
        #expect(await wait { recorder.phase == "recording" })
        let asked = try #require(home.text("asked"))
        #expect(asked.hasPrefix("screen ") && asked.contains("resolution=720p") && asked.contains("pointer=true") && asked.contains("remember="))
        #expect(recorder.message["phase"] as? String == "recording" && recorder.message["file"] == nil)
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
        recorder.told = { _ in }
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
        recorder.told = { _ in }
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
        recorder.told = { told.append($0) }
        recorder.obey("screen", config)
        try await Task.sleep(for: .milliseconds(300))
        #expect(recorder.phase == "idle" && home.text("asked") == nil && told.count == 1 && told[0].contains("Screen recorder"))
    }
    @Test func whatGoesWrongIsSaid() async throws {
        let config = try install()
        defer { Extension.installed("test-recorder", home.folder)?.forgetApproval() }
        home.write("#!/bin/sh\necho 'problem Allow Kalon first.'\nexit 1\n", to: "record")
        var told: [String] = []
        recorder.told = { told.append($0) }
        recorder.obey("screen", config)
        #expect(await wait { recorder.phase == "idle" && !told.isEmpty })
        #expect(told == ["Allow Kalon first."] && recorder.message["problem"] as? String == "Allow Kalon first.")
        // And one that just dies.
        home.write("#!/bin/sh\nexit 9\n", to: "record")
        recorder.obey("screen", config)
        #expect(await wait { recorder.phase == "idle" && told.count == 2 })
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
        for action in ["record.screen", "record.region", "record.window", "record.toggle", "record.open", "record.show", "record.copy", "record.shrink"] {
            #expect(!Actions.perform(action, by: .stranger, widget: "test-maynot"), "\(action)")
            #expect(Actions.perform(action, by: .stranger, widget: "test-may"), "\(action)")
            // A command for the launcher comes like this. Only starting is offered there: not what hands the film around.
            let starts = ["record.screen", "record.region", "record.window", "record.toggle"].contains(action)
            #expect(Actions.perform(action, by: .stranger) == starts, "\(action)")
            #expect(Actions.perform(action))
        }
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
    }
    @Test func theyAreActionsWithNames() {
        for name in ["record.screen", "record.region", "record.window", "record.toggle", "record.stop"] {
            #expect(Actions.choice(name) != nil, "\(name)")
        }
        let commands = Set(Actions.all.filter(\.launcher).map(\.name).filter { $0.hasPrefix("record.") })
        #expect(commands == ["record.region", "record.window", "record.stop"])  // the whole screen is kalon-record.lua
    }
}

/// The extension from the store, run as it is, with what the bar would tell it.
@Suite(.serialized) struct TheRecorderInTheBar {
    private func shown(_ told: [String]) throws -> [Feed] {
        _ = Project.ready
        let process = Process()
        let output = Pipe(), input = Pipe()
        process.executableURL = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
        process.arguments = [Project.store.appendingPathComponent("extensions/recorder/main.lua").path]
        process.environment = ["KALON_SETTINGS": #"{"sound":"both"}"#]
        process.standardOutput = output
        process.standardInput = input
        try process.run()
        for value in told { input.fileHandleForWriting.write(Data("{\"name\":\"recording\",\"value\":\(value)}\n".utf8)) }
        try input.fileHandleForWriting.close()  // it ends when the bar has gone
        let all = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return all.split(separator: 10).map { Feed(Data($0)) }
    }
    private func actions(_ feed: Feed) -> [String] { feed.panel.compactMap { $0["action"] as? String } }

    @Test func theButtonTheRedDotAndWhatComesAfter() throws {
        let rest = try #require(try shown([]).last)
        #expect(rest.icon == "record.circle" && rest.text.isEmpty && rest.click == nil)
        #expect(actions(rest) == ["setting.sound", "record.screen", "record.region", "record.window"])
        // What is recorded is chosen where the recording begins.
        let sound = try #require(rest.panel.first)
        #expect(sound["type"] as? String == "choice" && sound["value"] as? String == "both")
        #expect(sound["options"] as? [String] == ["none", "Mac", "microphone", "both"])
        let running = try #require(try shown([#"{"phase":"recording","seconds":65}"#]).last)
        #expect(running.icon == "record.circle.fill" && running.color == "error" && running.text == "1:05")
        // A click on the red dot shows the panel, so that a recording never ends by accident.
        #expect(running.click == nil && actions(running) == ["record.stop"])
        #expect(running.panel.contains { $0["text"] as? String == "Sound" && $0["detail"] as? String == "Mac and microphone" })
        let counting = try #require(try shown([#"{"phase":"starting","count":3}"#]).last)
        #expect(counting.text == "3" && counting.click == "record.stop")
        let done = try #require(try shown([#"{"phase":"recording","seconds":1}"#, #"{"phase":"idle","file":"a.mov"}"#]).last)
        #expect(done.click == nil && done.color == nil && done.text.isEmpty)
        #expect(actions(done) == ["setting.sound", "record.screen", "record.region", "record.window", "record.open", "record.show", "record.copy", "record.shrink"])
        let wrong = try #require(try shown([#"{"phase":"idle","problem":"Allow Kalon first."}"#]).last)
        #expect(wrong.panel.contains { $0["text"] as? String == "Allow Kalon first." })
    }
}
