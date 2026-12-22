import Foundation
import Testing

@testable import dbar

@MainActor @Suite(.serialized) struct Notes {
    private func note(_ title: String, _ app: String = "Mail") -> Note { Note(app: app, title: title, body: "") }
    private let source = NoteSource.shared
    init() {
        #expect(Project.ready)
        source.load(.init(notes: [], unread: 0, quiet: false))
        Notifications.shared.show = { _ in }
    }

    /// The names inside both windows, as macOS 26 gave them for a real banner and for the opened Notification Centre.
    @Test func aMomentMayHavePartsOfASecond() {
        #expect(MusicSource.time("2026-01-01T00:00:00Z") == MusicSource.time("2026-01-01T00:00:00.000Z") && MusicSource.time("now") == nil)
    }
    @Test func aBannerIsNotTheNotificationCentre() {
        let banner = ["381941CE-9BC6-4C3D-BFC4-879BD3644651", "title", "subtitle", "body", "widgets-overlay-view"]
        let center = ["AXNotificationListItems", "title", "body", "widget-editor-button", "xmark", "widgets-overlay-view"]
        #expect(!(banner + ["AXNotificationListItems"]).contains(where: AppleBanners.marksTheCenter))  // two at once stand in a list
        #expect(!banner.contains(where: AppleBanners.marksTheCenter) && center.contains(where: AppleBanners.marksTheCenter))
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
            Note(app: "Mail", title: "Ünï", body: "two\nlines", buttons: ["Reply"]), .init(bar: .init(x: 1, y: 2, width: 3, height: 4), edge: "top"))
        let line = Wire.line(sent)
        #expect(!line.contains(10))
        guard case .toast(let note, let place)? = Wire.read(PanelOrder.self, line) else {
            Issue.record("lost")
            return
        }
        #expect(note.body == "two\nlines" && note.buttons == ["Reply"] && place.bar.width == 3)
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
