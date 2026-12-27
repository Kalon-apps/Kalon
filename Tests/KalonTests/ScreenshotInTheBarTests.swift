import AppKit
import Testing

@testable import Kalon

/// Screenshots, with the same pretend program: nothing looks at the screen. In that suite, because the two would get in each other's way.
extension UsingTheHomeFolder.TheBarAndTheRecorder {
    private static let shotSettings = """

        [[setting]]
        key = "after"
        type = "choice"
        options = ["copy and save", "copy", "save"]
        default = "copy and save"
        [[setting]]
        key = "delay"
        type = "choice"
        options = ["none", "5 seconds", "10 seconds"]
        default = "none"
        [[setting]]
        key = "shots"
        type = "folder"
        default = "~/Desktop"
        """
    /// Switched on, with these settings of its own.
    private func capture(_ settings: String = "") throws -> Config {
        _ = try install()
        let file = "extensions/test-recorder/extension.toml"
        home.write((home.text(file) ?? "") + Self.shotSettings, to: file)
        return try home.config("[bar]\nright=[\"test-recorder\"]\n[widget.test-recorder]\n\(settings)\n")
    }
    private func done() {
        Extension.installed("test-recorder", home.folder)?.forgetApproval()
        if let thumb { try? FileManager.default.removeItem(at: URL(fileURLWithPath: thumb).deletingLastPathComponent()) }
    }
    /// Where the program was told to leave the small picture.
    private var thumb: String? { home.text("thumb").map { String($0.dropFirst("thumb=".count).dropLast()) } }
    /// The program says this and ends. "thumb" stands for making the small picture.
    private func says(_ lines: String..., status: Int = 0) { says(lines, status: status) }
    private func says(_ lines: [String], status: Int = 0) {
        let folder = home.folder.path
        let start = [
            "#!/bin/sh", "echo \"$@\" > '\(folder)/asked'",
            "for word; do case \"$word\" in thumb=*) echo \"$word\" > '\(folder)/thumb'; t=\"${word#thumb=}\";; esac; done",
        ]
        home.write((start + lines.map { $0 == "thumb" ? "echo x > \"$t\"" : "echo '\($0)'" } + ["exit \(status)"]).joined(separator: "\n"), to: "record")
    }
    private func words(_ asked: String?) -> [String] { asked?.split(whereSeparator: \.isWhitespace).map(String.init) ?? [] }

    @Test(arguments: [
        ("", ["delay=0", "copy=yes", "save=yes", "folder=~/Desktop"]),
        ("after = \"copy\"\ndelay = \"5 seconds\"", ["delay=5", "copy=yes", "save=no"]),
        ("after = \"save\"\ndelay = \"10 seconds\"\nshots = \"~/Shots\"", ["delay=10", "copy=no", "save=yes", "folder=~/Shots"]),
    ])
    func theSettingsBecomeTheProgramsWords(_ settings: String, _ wanted: [String]) async throws {
        let config = try capture(settings)
        defer { done() }
        recorder.told = { _, _ in }
        says("cancelled")
        recorder.panels = { 4321 }
        recorder.obey("window", config, shot: true)
        #expect(recorder.phase == "starting" && recorder.message["kind"] as? String == "shot" && recorder.message["what"] as? String == "window")
        #expect(await wait { recorder.phase == "idle" })
        let asked = words(home.text("asked"))
        #expect(asked.first == "window" && Set(wanted + ["shot=yes", "without=4321"]).isSubset(of: asked), "\(asked)")
        #expect(thumb?.hasSuffix("/Library/Application Support/Kalon/test-recorder/last-shot.png") == true)
        #expect(!asked.contains { $0.hasPrefix("resolution=") || $0.hasPrefix("sound=") || $0.hasPrefix("after=") || $0.hasPrefix("shots=") }, "\(asked)")
    }
    @Test func aFilmHearsNothingOfScreenshots() async throws {
        let config = try capture("delay = \"5 seconds\"")
        defer { done() }
        recorder.told = { _, _ in }
        says("cancelled")
        recorder.obey("screen", config)
        #expect(await wait { recorder.phase == "idle" })
        let asked = words(home.text("asked"))
        #expect(asked.contains("resolution=original") && thumb?.hasSuffix("/test-recorder/last-film.png") == true)
        #expect(!asked.contains { word in ["delay=", "after=", "shots=", "shot="].contains { word.hasPrefix($0) } }, "\(asked)")
        #expect(recorder.message["kind"] as? String == "film")
    }
    @Test func aScreenshotIsToldOnceAndRemembered() async throws {
        let config = try capture()
        defer { done() }
        var told: [String] = []
        recorder.told = { told.append("\($0): \($1)") }
        #expect(recorder.message["shot"] == nil && recorder.message["kind"] == nil)
        for (lines, text, file) in [
            (["copied", "saved \(NSHomeDirectory())/Desktop/A b.png"], "Copied, and saved in ~/Desktop.", "A b.png" as String?),
            (["copied"], "Copied to the clipboard.", nil), (["saved /tmp/c.png"], "Saved in /tmp.", "c.png"),
        ] {
            told = []
            says(["thumb"] + lines)
            recorder.obey("screen", config, shot: true)
            #expect(await wait { recorder.phase == "idle" })
            #expect(told == ["Screenshot: " + text])
            let shot = try #require(recorder.message["shot"] as? Table)
            #expect(shot["file"] as? String == file && shot["copied"] as? Bool == lines.contains("copied") && shot["picture"] as? String == "last-shot.png")
            #expect(recorder.message["file"] == nil && JSON.data(recorder.message) != nil, "a film is something else")
        }
    }
    @Test func leavingChangesAndSaysNothing() async throws {
        let config = try capture()
        defer { done() }
        var told: [String] = []
        recorder.told = { told.append($1) }
        says("copied")
        recorder.obey("region", config, shot: true)
        #expect(await wait { recorder.phase == "idle" && told.count == 1 })
        says("cancelled")
        recorder.obey("region", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(told.count == 1 && recorder.message["problem"] == nil && (recorder.message["shot"] as? Table)?["copied"] as? Bool == true)
        #expect((recorder.message["shot"] as? Table)?["picture"] == nil, "none was made")
    }
    /// What did work is remembered, and told together with the problem.
    @Test func aProblemIsToldWithWhatDidWork() async throws {
        let config = try capture()
        defer { done() }
        var told: [String] = []
        recorder.told = { told.append("\($0): \($1)") }
        says("fix screen_recording.access", "copied", "problem It cannot be saved.", status: 1)
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(told == ["Screenshot: Copied to the clipboard. It cannot be saved."] && recorder.message["fix"] as? String == "screen_recording.access")
        #expect((recorder.message["shot"] as? Table)?["copied"] as? Bool == true && recorder.message["kind"] as? String == "shot")
        // With nothing done there is only the problem, and the one before stays the last.
        says("problem Allow Kalon first.", status: 1)
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(told.count == 2 && told.last == "Screenshot: Allow Kalon first." && recorder.message["shot"] != nil)
        says(status: 9)
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(told.count == 3 && told.last == "Screenshot: The screenshot stopped without a reason.")
    }
    /// While the delay runs it can be left, as a film can.
    @Test func theDelayIsHeardAndCanBeStopped() async throws {
        let config = try capture()
        defer { done() }
        recorder.told = { _, _ in }
        home.write("#!/bin/sh\necho 'count 5'\nread line\necho \"$line\" > '\(home.folder.path)/heard'\necho cancelled\n", to: "record")
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.message["count"] as? Int == 5 } && recorder.phase == "starting")
        recorder.obey("stop", config)
        #expect(await wait { recorder.phase == "idle" } && home.text("heard") == "stop\n" && recorder.message["count"] == nil)
    }
    @Test func notWhileAFilmRuns() async throws {
        let config = try capture()
        defer { done() }
        var told: [String] = []
        recorder.told = { told.append("\($0): \($1)") }
        recorder.obey("screen", config)
        #expect(await wait { recorder.phase == "recording" })
        let asked = home.text("asked")
        recorder.obey("screen", config, shot: true)
        #expect(told == ["Screenshot: The screen is being recorded. Stop that first."] && recorder.phase == "recording" && home.text("asked") == asked)
        #expect(recorder.message["kind"] as? String == "film")
        recorder.obey("stop", config)
        #expect(await wait { recorder.phase == "idle" })
        #expect(told.last == "Screen recording: Saved a b.mov in /tmp." && recorder.message["shot"] == nil)
    }
    @Test func theLastOneCanBeCopiedAgain() async throws {
        let config = try capture()
        defer { done() }
        var told: [String] = []
        recorder.told = { told.append($1) }
        recorder.board = NSPasteboard(name: .init("kalon-test-\(UUID().uuidString)"))
        defer { recorder.board.releaseGlobally() }
        recorder.obey("copy", config, shot: true)
        #expect(told == ["There is no saved screenshot to do that with."])
        let file = home.folder.appendingPathComponent("shot.png")
        home.write("the picture", to: "shot.png")
        says("saved \(file.path)")
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        told = []
        recorder.obey("copy", config, shot: true)
        #expect(told.isEmpty && recorder.board.data(forType: .png) == Data("the picture".utf8))
        try FileManager.default.removeItem(at: file)
        recorder.obey("open", config, shot: true)
        #expect(told == ["There is no saved screenshot to do that with."])
    }
    /// Where the files are is said to the panel, and only for an extension that may record. The extension itself hears a name at most.
    @Test func thePanelHearsWhereTheLastOnesAre() async throws {
        let config = try capture("after = \"copy\"")
        defer { done() }
        recorder.told = { _, _ in }
        #expect(recorder.files(for: "test-recorder").isEmpty)
        recorder.obey("screen", config)
        #expect(await wait { recorder.phase == "recording" })
        recorder.obey("stop", config)
        #expect(await wait { recorder.phase == "idle" })
        #expect(recorder.files(for: "test-recorder") == ["film": "/tmp/a b.mov"])
        says("copied", "kept /tmp/own/Screenshot 1.png")
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(words(home.text("asked")).contains { $0.hasPrefix("keep=") } && home.text("asked")?.contains("/Library/Application Support/Kalon/test-recorder ") == true)
        #expect(recorder.files(for: "test-recorder") == ["film": "/tmp/a b.mov", "shot": "/tmp/own/Screenshot 1.png"])
        #expect((recorder.message["shot"] as? Table)?["file"] == nil && !String(decoding: JSON.data(recorder.message)!, as: UTF8.self).contains("own"))
        says("copied", "saved /tmp/Screenshot 2.png")
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(recorder.files(for: "test-recorder")["shot"] == "/tmp/Screenshot 2.png")
        says("copied")
        recorder.obey("screen", config, shot: true)
        #expect(await wait { recorder.phase == "idle" })
        #expect(recorder.files(for: "test-recorder")["shot"] == nil, "one that could not be kept is not the one before")
        _ = try install("[\"system\"]", id: "test-other")
        #expect(recorder.files(for: "test-other").isEmpty && recorder.files(for: "nobody").isEmpty)
        Extension.installed("test-other", home.folder)?.forgetApproval()
    }
    @Test func thePermissionSaysBoth() {
        #expect(Extension.explain("recording") == "Take screenshots and record your screen when you click")
    }
}
