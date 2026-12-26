import AppKit
import Testing

@testable import Kalon

@MainActor @Suite(.serialized) struct Notes {
    private func note(_ title: String, _ app: String = "Mail") -> Note { Note(app: app, title: title, body: "") }
    private let source = NoteSource.shared
    init() {
        #expect(Project.ready)
        source.load(.init(notes: [], unread: 0, quiet: false))
        Notifications.shared.show = { _ in }
    }

    /// The names inside both windows, as macOS 26 gave them for a real banner and for the opened Notification Centre.
    @Test func aBannerIsNotTheNotificationCentre() {
        let banner = ["381941CE-9BC6-4C3D-BFC4-879BD3644651", "title", "subtitle", "body", "widgets-overlay-view"]
        let center = ["AXNotificationListItems", "title", "body", "widget-editor-button", "xmark", "widgets-overlay-view"]
        #expect(!(banner + ["AXNotificationListItems"]).contains(where: AppleBanners.marksTheCenter))  // two at once stand in a list
        #expect(!banner.contains(where: AppleBanners.marksTheCenter) && center.contains(where: AppleBanners.marksTheCenter))
    }
    /// The button of a banner long gone opens the app, as a click on the note does. While a note is listed its banner is kept.
    @Test func anOldNoteStillDoesSomething() {
        let notifications = Notifications.shared, usual = notifications.open
        defer { notifications.open = usual }
        var opened: [String] = []
        notifications.open = { opened.append($0) }
        func banner(_ title: String, age: TimeInterval) -> AppleBanners.Banner {
            var note = note(title)
            (note.at, note.path, note.buttons) = (Date() - age, "/made-up/\(title).app", ["Reply"])
            return .init(note: note, element: AXUIElementCreateApplication(-1))  // macOS has taken it away
        }
        let old = banner("old", age: 3600)
        notifications.take(old)
        notifications.take(banner("new", age: 0))
        #expect(notifications.waits(old.note.id))
        notifications.perform(.press("Reply"), on: old.note.id)
        #expect(opened == ["/made-up/old.app"] && !source.notes.contains { $0.id == old.note.id })
        notifications.perform(.clear, on: nil)
        #expect(!notifications.waits(old.note.id))
    }
    @Test func newOnesComeFirstAndOldOnesFallOut() {
        for number in 1...70 { source.add(note("\(number)")) }
        #expect(source.notes.count == NoteSource.most && source.notes[0].title == "70" && source.unread == 70)
        source.seen()
        #expect(source.unread == 0)
        source.remove(source.notes[0].id)
        #expect(source.notes[0].title == "69")
        source.remove(nil)
        #expect(source.notes.isEmpty)
    }
    @Test func doNotDisturbCollectsWithoutShowing() {
        var shown: [String] = []
        Notifications.shared.show = { shown.append($0.title) }
        Notifications.shared.deliver(note("a"))
        Notifications.shared.perform(.quiet(true), on: nil)
        Notifications.shared.deliver(note("b"))
        #expect(shown == ["a"] && source.notes.map(\.title) == ["b", "a"])
        Notifications.shared.perform(.clear, on: nil)
        #expect(source.notes.isEmpty)
    }
    @Test func theAppIsReadFromWhatMacOSSpeaks() {
        #expect(AppleBanners.appName("Messages, Ada, Are you there?", before: "Ada") == "Messages")
        #expect(AppleBanners.appName("Tom, Dick & Co, Hello, world", before: "Hello, world") == "Tom, Dick & Co" && AppleBanners.appName("", before: "x") == "")
        #expect(AppleBanners.title("Name:Mark as Read\nTarget:0x0\nSelector:(null)") == "Mark as Read" && AppleBanners.title("AXPress") == nil)
    }
    @Test func itTravelsToThePanelProgramAndBack() throws {
        let sent = PanelOrder.toast(
            Note(app: "Mail", title: "Ünï", body: "two\nlines", buttons: ["Reply"]), .init(
                screen: .init(x: 0, y: 0, width: 9, height: 9), bars: [Standing(frame: .init(x: 1, y: 2, width: 3, height: 4), edge: "top")]))
        let line = Wire.line(sent)
        #expect(!line.contains(10))
        guard case .toast(let note, let place)? = Wire.read(PanelOrder.self, line) else {
            Issue.record("lost")
            return
        }
        #expect(note.body == "two\nlines" && note.buttons == ["Reply"] && place.bars[0].frame.width == 3 && place.screen.width == 9)
        guard case .note(.press("Reply"), "7")? = Wire.read(PanelReply.self, Wire.line(PanelReply.note(.press("Reply"), "7"))) else {
            Issue.record("lost")
            return
        }
    }
}

@MainActor @Suite struct Signs {
    init() { #expect(Project.ready) }
    @Test func theKeysAreRead() {
        #expect(
            MediaKeys.read(0x000A00)! == (.volumeUp, true) && MediaKeys.read(0x010B00)! == (.volumeDown, false) && MediaKeys.read(0x070A00)! == (.mute, true)
                && MediaKeys.read(0x030A01)! == (.brightnessDown, true))
        #expect(MediaKeys.read(0x100A00) == nil)  // play and pause stay with macOS
    }
    @Test func theSettingsListAndTheCodeNameTheSameThings() {
        #expect(Set(SettingsList.of("popups").first { $0.key == "show" }!.options) == Set(PopUpKind.all.map(\.name)))
    }
    @Test func scriptsCanNotify() {
        guard case .notify("Done", "All 12 files")? = Command(["notify", "Done", "All 12 files"]), case .notify("Done", "")? = Command(["notify", "Done"])
        else {
            Issue.record("not understood")
            return
        }
        #expect(Command(["notify"]) == nil)
    }
}

@MainActor @Suite struct Playing {
    private func facts(_ app: String?, at second: Double = 0, since: Double = 0) -> Table {
        var facts: Table = ["title": "A", "artist": "B", "playing": true, "durationMicros": 200_000_000.0]
        facts["elapsedTimeMicros"] = second * 1e6
        facts["timestampEpochMicros"] = since * 1e6
        facts["bundleIdentifier"] = app
        return facts
    }
    @Test func thePositionIsExactToPartsOfASecond() {
        let song = Song(facts("x", at: 63.094, since: 1000.59))
        #expect(abs(song.position(at: Date(timeIntervalSince1970: 1002.09)) - 64.594) < 0.001 && song.length == 200)
    }
    /// With made-up answers in place of Spotify and the internet.
    @Test(arguments: [
        ("https://i.scdn.co/image/ab67616d0000b273abc", 64, "https://i.scdn.co/image/ab67616d00004851abc"),
        ("https://i.scdn.co/image/ab67616d0000b273abc", 240, "https://i.scdn.co/image/ab67616d00001e02abc"),
        ("https://i.scdn.co/image/ab6765630000ba8a1", 64, "https://i.scdn.co/image/ab6765630000ba8a1"),  // a podcast has other names
        ("https://example.com/image/1", 64, ""), ("file:///etc/passwd", 64, ""), ("", 64, ""),
    ]) func theCoverComesFromSpotifyInTheRightSize(_ given: String, _ pixels: Int, _ asked: String) async {
        let script = MusicSource.coverScript(pixels: pixels)
        #expect(script.contains("/usr/bin/osascript") && script.contains("/usr/bin/curl"))
        let stand = "say() { echo '\(given)'; }; get() { for last; do :; done; echo \"$last\"; }\n"
        let harmless = script.replacingOccurrences(of: "/usr/bin/osascript", with: "say").replacingOccurrences(of: "exec /usr/bin/curl", with: "get")
        let said = await withCheckedContinuation { done in _ = run("/bin/sh", ["-c", stand + harmless]) { done.resume(returning: $0) } }
        #expect(String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == asked)
    }
    /// macOS tells of a jump inside a song, Spotify does not. What other apps play in the meantime is nobody's business.
    @Test func onlyTheChosenPlayerIsHeard() {
        let spotify = MusicSource.spotify
        #expect(MusicSource.concerns(facts(spotify), spotify) && !MusicSource.concerns(facts("iina"), spotify))
        #expect(!MusicSource.concerns([:], spotify))  // another app ended; Spotify says itself when it does
        #expect(MusicSource.concerns([:], "org.videolan.vlc") && MusicSource.concerns(facts("iina"), MusicSource.any))
    }
    @Test func macOSIsListenedToOnlyWhenNeeded() {
        #expect(!MusicSource.listens(to: MusicSource.spotify, following: false) && MusicSource.listens(to: MusicSource.spotify, following: true))
        #expect(MusicSource.listens(to: MusicSource.any, following: false) && MusicSource.listens(to: "org.videolan.vlc", following: false))
    }
}

@MainActor @Suite struct BluetoothSign {
    @Test func itNamesTheOneThatCameOrWent() {
        var news = BluetoothNews()
        func said(_ connected: [String], on: Bool = true, battery: Int? = nil) -> String {
            news.words(
                on: on,
                devices: ["AirPods", "MX Master", "WH-1000XM4"].map { BluetoothDevice(id: $0, name: $0, connected: connected.contains($0), battery: battery) })
        }
        #expect(said(["MX Master"]) == "Bluetooth on")
        #expect(said(["MX Master", "WH-1000XM4"]) == "WH-1000XM4")
        #expect(said(["MX Master", "WH-1000XM4"], battery: 40) == "WH-1000XM4")  // nothing came or went, so no new sign
        #expect(said(["AirPods", "MX Master"]) == "AirPods")
        #expect(said(["MX Master"]) == "AirPods disconnected")
        #expect(said([]) == "MX Master disconnected")
        #expect(said([], on: false) == "Bluetooth off")
        #expect(said([]) == "Bluetooth on")
    }
}
