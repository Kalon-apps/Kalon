import AppKit
import Testing

@testable import Kalon

/// The extension "Screen Capture" from the store, run as it is, with what the bar would tell it.
enum ScreenCapture {
    /// What it shows after each message. `folder` is where it remembers things: the same one again is the same person again.
    static func shown(_ told: [(name: String, value: String)], _ settings: [String: String] = [:], in folder: Home = Home()) throws -> [Feed] {
        folder.write("", to: "unused")
        let process = Process()
        let output = Pipe(), input = Pipe()
        process.executableURL = Project.folder.appendingPathComponent(".build/debug/kalon-lua")
        process.arguments = [Project.store.appendingPathComponent("extensions/recorder/main.lua").path]
        process.environment = ["KALON_SETTINGS": String(decoding: try JSONEncoder().encode(settings), as: UTF8.self), "KALON_DATA": folder.folder.path]
        process.standardOutput = output
        process.standardInput = input
        try process.run()
        for (name, value) in told { input.fileHandleForWriting.write(Data("{\"name\":\"\(name)\",\"value\":\(value)}\n".utf8)) }
        try input.fileHandleForWriting.close()  // it ends when the bar has gone
        let all = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return all.split(separator: 10).map { Feed(Data($0)) }
    }
    /// One tab, with what the bar says about the screen.
    static func tab(_ tab: String, _ told: String..., settings: [String: String] = [:]) throws -> Feed {
        try #require(try shown([("tab", "\"\(tab)\"")] + told.map { ("recording", $0) }, settings).last)
    }
    static let rest = #"{"phase":"idle","microphone":"Desk Mic"}"#
}

extension Feed {
    fileprivate var actions: [String] { panel.flatMap { [$0] + ($0["items"] as? [Table] ?? []) }.compactMap { $0["action"] as? String } }
    fileprivate func row(_ text: String) -> Table? { panel.first { $0["text"] as? String == text } }
    fileprivate var types: [String] { panel.compactMap { $0["type"] as? String } }
}

/// The tab Screenshot, and which tab is in front.
@Suite(.serialized) struct TheScreenshotTab {
    private func tab(_ feed: Feed?) -> String? { feed?.panel.first { $0["action"] as? String == "send.tab" }?["value"] as? String }

    @Test func itBeginsThere() throws {
        let first = try #require(try ScreenCapture.shown([("recording", ScreenCapture.rest)]).last)
        #expect(first.icon == "camera.viewfinder" && first.color == nil && first.text.isEmpty && first.click == nil)
        #expect(first.types == ["choice", "buttons", "switch", "switch", "choice"] && tab(first) == "shot")
        let tabs = try #require(first.panel.first?["items"] as? [Table])
        #expect(tabs.map { $0["text"] as? String } == ["Screenshot", "Record"] && tabs.map { $0["choice"] as? String } == ["shot", "film"])
        #expect(first.panel.first?["text"] == nil, "tabs have no words beside them")
        #expect(first.actions == ["send.tab", "shot.screen", "shot.window", "shot.region", "setting.after", "setting.after", "setting.delay"])
        #expect((first.panel[1]["items"] as? [Table])?.map { $0["text"] as? String } == ["Full Screen", "Window", "Region"])
    }
    /// A changed setting starts the extension again.
    @Test func theTabIsRemembered() throws {
        let person = Home()
        let rest = ("recording", ScreenCapture.rest)
        #expect(tab(try ScreenCapture.shown([rest], in: person).last) == "shot" && person.text("data.json") == nil)
        #expect(tab(try ScreenCapture.shown([rest, ("tab", "\"film\"")], in: person).last) == "film")
        let again = try ScreenCapture.shown([rest], ["sound": "none"], in: person)
        #expect(!again.isEmpty && again.allSatisfy { tab($0) == "film" }, "not even for a moment the other one")
        #expect(tab(try ScreenCapture.shown([rest, ("tab", "\"nonsense\"")], in: person).last) == "film")
        #expect(tab(try ScreenCapture.shown([("tab", "\"shot\"")], in: person).last) == "shot")
        #expect(tab(try ScreenCapture.shown([rest], in: person).last) == "shot")
        person.write("{ broken", to: "data.json")
        #expect(tab(try ScreenCapture.shown([rest], in: person).last) == "shot")
    }
    /// One setting behind two switches, and one of them is always on.
    @Test(arguments: [("copy and save", true, true, "save", "copy"), ("copy", true, false, "save", "copy and save"), ("save", false, true, "copy and save", "copy")])
    func whereItGoes(_ after: String, _ copies: Bool, _ saves: Bool, _ copy: String, _ save: String) throws {
        let feed = try ScreenCapture.tab("shot", ScreenCapture.rest, settings: ["after": after, "shots": "~/Pictures/Shots"])
        let (first, second) = (try #require(feed.row("Copy to Clipboard")), try #require(feed.row("Save to Folder")))
        #expect(first["choice"] as? String == copy && second["choice"] as? String == save)
        #expect([first, second].map { $0["value"] as? Double } == [copies ? 1 : 0, saves ? 1 : 0])
        #expect(first["note"] == nil && second["note"] as? String == "~/Pictures/Shots")
    }
    @Test func withoutSettingsItIsAsTheyStart() throws {
        let feed = try ScreenCapture.tab("shot", ScreenCapture.rest)
        #expect(feed.panel.compactMap { $0["value"] as? Double } == [1, 1] && feed.row("Save to Folder")?["note"] as? String == "~/Desktop")
        #expect(feed.row("Delay")?["value"] as? String == "none")
    }
    @Test func theDelay() throws {
        let row = try #require(try ScreenCapture.tab("shot", ScreenCapture.rest, settings: ["delay": "5 seconds"]).row("Delay"))
        let items = try #require(row["items"] as? [Table])
        #expect(items.map { $0["text"] as? String } == ["None", "5 s", "10 s"] && items.map { $0["choice"] as? String } == ["none", "5 seconds", "10 seconds"])
        #expect(row["value"] as? String == "5 seconds" && row["action"] as? String == "setting.delay")
    }
    @Test func theLastOne() throws {
        let saved = try ScreenCapture.tab("shot", #"{"phase":"idle","kind":"shot","shot":{"file":"Screenshot 1.png","copied":true,"picture":"last-shot.png"}}"#)
        let head = try #require(saved.panel.firstIndex { $0["text"] as? String == "Last screenshot" && $0["type"] as? String == "text" })
        let picture = saved.panel[head + 1]
        #expect(picture["type"] as? String == "picture" && picture["name"] as? String == "last-shot.png" && picture["action"] as? String == "shot.open")
        #expect((picture["text"] as? String)?.isEmpty == false, "words for VoiceOver")
        #expect(picture["drag"] as? String == "shot", "the screenshot itself is dragged, not this small picture")
        #expect(saved.actions.suffix(3) == ["shot.open", "shot.show", "shot.copy"] && saved.panel.last?["small"] as? Bool == true)
        // Without a thumb the rest is still there, and a film's own things are not.
        let bare = try ScreenCapture.tab("shot", #"{"phase":"idle","file":"a.mov","picture":"last-film.png","shot":{"file":"b.png","copied":false}}"#)
        #expect(!bare.types.contains("picture") && bare.actions.suffix(3) == ["shot.open", "shot.show", "shot.copy"])
        #expect(bare.row("a.mov") == nil && bare.row("Last recording") == nil)
    }
    /// One that was only copied is no file: nothing to open or to show.
    @Test func oneThatWasOnlyCopied() throws {
        let copied = try ScreenCapture.tab("shot", #"{"phase":"idle","kind":"shot","shot":{"copied":true,"picture":"last-shot.png"}}"#)
        #expect(copied.types.contains("picture") && copied.row("Copied to Clipboard")?["align"] as? String == "center", "under a picture in the middle")
        let picture = copied.panel.first { $0["type"] as? String == "picture" }
        #expect(picture?["action"] == nil && picture?["drag"] as? String == "shot")
        #expect(!copied.actions.contains { ["shot.open", "shot.show", "shot.copy"].contains($0) })
    }
    /// Each tab says only what went wrong with its own kind.
    @Test func aProblem() throws {
        let told = #"{"phase":"idle","kind":"shot","problem":"Allow Kalon first.","fix":"screen_recording.access"}"#
        let feed = try ScreenCapture.tab("shot", told)
        #expect(feed.types.prefix(4) == ["choice", "buttons", "note", "button"] && feed.row("Allow Kalon first.") != nil)
        #expect(feed.row("Open System Settings")?["action"] as? String == "screen_recording.access")
        #expect(try ScreenCapture.tab("film", told).row("Allow Kalon first.") == nil)
        let film = #"{"phase":"idle","kind":"film","problem":"No microphone.","fix":"microphone.access"}"#
        #expect(try ScreenCapture.tab("shot", film).types == ["choice", "buttons", "switch", "switch", "choice"])
    }
    /// The red dot is for films only.
    @Test func countingDownForOne() throws {
        for tab in ["shot", "film"] {
            let feed = try ScreenCapture.tab(tab, #"{"phase":"starting","kind":"shot","count":5}"#)
            #expect(feed.icon == "camera.viewfinder" && feed.color == nil && feed.text == "5" && feed.click == "record.stop")
            #expect(feed.types == ["button"] && feed.row("Cancel")?["action"] as? String == "record.stop")
        }
        #expect(try ScreenCapture.tab("shot", #"{"phase":"starting","kind":"shot"}"#).text.isEmpty)
    }
}

/// The recorder as the owner likes it: everything it said before there were tabs, word for word.
@Suite(.serialized) struct TheRecordTab {
    /// What version 1.1.0 of the extension said, with the sound of both.
    private static let before: [(told: String, says: String)] = [
        (
            ScreenCapture.rest,
            #"{"panel":[{"items":[{"action":"record.screen","text":"Full Screen","icon":"display"},{"action":"record.window","text":"Window","icon":"macwindow"},{"action":"record.region","text":"Region","icon":"rectangle.dashed"}],"type":"buttons"},{"type":"switch","action":"setting.sound","note":"Desk Mic","choice":"Mac","value":1,"text":"Microphone","icon":"mic"},{"type":"switch","action":"setting.sound","choice":"microphone","value":1,"text":"System Sound","icon":"speaker.wave.2"}],"icon":"record.circle","text":""}"#
        ),
        (
            #"{"phase":"idle","microphone":"Desk Mic","file":"a.mov","problem":"No.","fix":"microphone.access"}"#,
            #"{"panel":[{"items":[{"action":"record.screen","text":"Full Screen","icon":"display"},{"action":"record.window","text":"Window","icon":"macwindow"},{"action":"record.region","text":"Region","icon":"rectangle.dashed"}],"type":"buttons"},{"text":"No.","type":"note"},{"action":"microphone.access","text":"Open System Settings","type":"button"},{"action":"setting.sound","text":"Microphone","type":"switch","note":"Desk Mic","value":1,"icon":"mic","choice":"Mac"},{"text":"System Sound","type":"switch","action":"setting.sound","value":1,"icon":"speaker.wave.2","choice":"microphone"},{"icon":"film","strong":true,"text":"Last recording","type":"text"},{"text":"a.mov","type":"note"},{"small":true,"items":[{"action":"record.open","text":"Open","icon":"play.fill"},{"action":"record.show","text":"Show in Folder","icon":"folder"},{"action":"record.copy","text":"Copy","icon":"doc.on.doc"},{"action":"record.shrink","text":"Make Smaller","icon":"arrow.down.right.and.arrow.up.left"}],"type":"buttons"}],"icon":"record.circle","text":""}"#
        ),
        (
            #"{"phase":"starting"}"#,
            #"{"text":"","icon":"record.circle","panel":[{"text":"Cancel","action":"record.stop","type":"button"}],"color":"error","click":"record.stop"}"#
        ),
        (
            #"{"phase":"starting","count":3}"#,
            #"{"color":"error","click":"record.stop","panel":[{"action":"record.stop","text":"Cancel","type":"button"}],"icon":"record.circle","text":"3"}"#
        ),
        (#"{"phase":"saving"}"#, #"{"icon":"record.circle","panel":[{"text":"Saving","type":"note"}],"text":"…"}"#),
        (
            #"{"phase":"recording","seconds":65,"what":"window"}"#,
            #"{"color":"error","panel":[{"strong":true,"detail":"1:05","text":"Recording","type":"text"},{"detail":"Window","text":"Picture","type":"text"},{"detail":"System sound and microphone","text":"Sound","type":"text"},{"items":[{"color":"error","action":"record.stop","text":"Stop","icon":"stop.fill"}],"type":"buttons"}],"text":"1:05","icon":"record.circle.fill"}"#
        ),
    ]
    @Test(arguments: [false, true]) func everyRowIsAsItWas(_ named: Bool) throws {
        for (told, says) in Self.before {
            let was = Feed(Data(says.utf8)), rests = told.contains("idle")
            // The bar says "kind" and names a picture now.
            let now = try ScreenCapture.tab(
                "film", named ? told.replacingOccurrences(of: #""phase""#, with: #""kind":"film","picture":"last-film.png","phase""#) : told, settings: ["sound": "both"])
            var rows = now.panel
            if rests { #expect(rows.removeFirst()["action"] as? String == "send.tab", "the tabs, and then all as before") }
            let picture = rows.firstIndex { $0["type"] as? String == "picture" }
            #expect((picture != nil) == (named && told.contains("a.mov")))
            if let picture {
                #expect(rows[picture - 1]["text"] as? String == "Last recording" && rows[picture]["name"] as? String == "last-film.png")
                #expect(rows[picture]["drag"] as? String == "film" && rows.remove(at: picture)["action"] as? String == "record.open")
            }
            #expect(rows as NSArray == was.panel as NSArray, "\(told)")
            #expect(now.text == was.text && now.color == was.color && now.click == was.click && now.icon == (rests ? "camera.viewfinder" : was.icon))
            #expect(now.active == told.contains("recording") && !now.running, "its button is lit, and whether it records is Kalon's to say")
        }
    }
    @Test func aRecordingShowsWhateverTheTab() throws {
        let running = try ScreenCapture.tab("shot", #"{"phase":"recording","kind":"film","seconds":65,"what":"window"}"#)
        // A click on the red dot shows the panel, so that a recording never ends by accident.
        #expect(running.click == nil && running.actions == ["record.stop"] && running.icon == "record.circle.fill")
        let done = try ScreenCapture.tab("film", #"{"phase":"recording","seconds":1}"#, #"{"phase":"idle","file":"a.mov"}"#)
        #expect(done.click == nil && done.color == nil && done.text.isEmpty && done.actions.suffix(4) == ["record.open", "record.show", "record.copy", "record.shrink"])
    }
    /// One setting behind two switches: each says what the sound would be after a press.
    @Test(arguments: [("none", "microphone", "Mac"), ("Mac", "both", "none"), ("microphone", "none", "both"), ("both", "Mac", "microphone")])
    func theTwoSwitches(_ sound: String, _ microphone: String, _ mac: String) throws {
        let rows = try ScreenCapture.tab("film", ScreenCapture.rest, settings: ["sound": sound]).panel.filter { $0["type"] as? String == "switch" }
        #expect(rows.map { $0["text"] as? String } == ["Microphone", "System Sound"] && rows.map { $0["choice"] as? String } == [microphone, mac])
        #expect(rows.map { ($0["value"] as? Double ?? 0) > 0 } == [["microphone", "both"].contains(sound), ["Mac", "both"].contains(sound)])
        #expect(rows.first?["note"] as? String == "Desk Mic")
    }
}

/// What it is called and what can be set.
@Suite struct TheSettingsOfScreenCapture {
    private func ext() throws -> Extension { try #require(Extension(Project.store.appendingPathComponent("extensions/recorder"))) }

    @Test func itKeepsItsPlaceAndItsRight() throws {
        let ext = try ext()
        #expect(ext.id == "recorder" && ext.permissions == ["recording"] && ext.name == "Screen Capture" && ext.version == "1.4.0" && ext.icon == "camera.viewfinder")
        // What somebody has set for the recorder still counts.
        let was: Set = ["resolution", "quality", "frames", "sound", "format", "bitrate", "folder", "pointer", "countdown"]
        #expect(Set(ext.settings.map(\.key)) == was.union(["after", "delay", "shots"]))
    }
    /// A panel may only change choices.
    @Test func thePanelsOwnAreChoices() throws {
        let all = Dictionary(uniqueKeysWithValues: try ext().settings.map { ($0.key, $0) })
        #expect(all["after"]?.options == ["copy and save", "copy", "save"] && all["after"]?.fallback as? String == "copy and save")
        #expect(all["delay"]?.options == ["none", "5 seconds", "10 seconds"] && all["delay"]?.fallback as? String == "none")
        #expect(all["after"]?.type == "choice" && all["delay"]?.type == "choice" && all["shots"]?.fallback as? String == "~/Desktop")
        for key in ["after", "delay"] {
            let row = try ScreenCapture.tab("shot", ScreenCapture.rest).panel.filter { $0["action"] as? String == "setting." + key }
            let sent = row.flatMap { [$0] + ($0["items"] as? [Table] ?? []) }.compactMap { $0["choice"] as? String }
            #expect(!sent.isEmpty && sent.allSatisfy { all[key]!.options.contains($0) }, "\(key)")
        }
    }
    /// Screenshots together, films together, and the short menu of a right click as it was.
    @Test @MainActor func thePageIsCalm() throws {
        let home = Home("[bar]\nright = [\"recorder\"]\n")
        home.write("", to: "extensions/unused")
        try FileManager.default.copyItem(at: try ext().dir, to: home.folder.appendingPathComponent("extensions/recorder"))
        let model = SettingsModel(file: home.file)
        func shown() -> [SettingGroup] { model.groups(model.ownSettings("recorder"), .widget("recorder")) }
        #expect(shown().map(\.title) == ["Screenshots", "Recordings"])
        #expect(shown().map { $0.first.map(\.key) } == [["after", "delay", "shots"], ["resolution", "quality", "frames", "sound"]] && shown().last?.more == 5)
        let menu = WidgetMenu("recorder", try home.config("[bar]\nright = [\"recorder\"]\n"))
        #expect(menu.entries.map(\.setting.key).prefix(4) == ["resolution", "quality", "frames", "sound"])
        // Nothing is saved, so no folder is asked for.
        home.write("[bar]\nright = [\"recorder\"]\n[widget.recorder]\nafter = \"copy\"\n")
        #expect(SettingsModel(file: home.file).groups(model.ownSettings("recorder"), .widget("recorder")).first?.first.map(\.key) == ["after", "delay"])
    }
}
