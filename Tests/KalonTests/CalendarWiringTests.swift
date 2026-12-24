import Foundation
import Testing

@testable import Kalon

/// A made-up source of events, so that no test ever looks into anybody's calendars.
final class MadeEvents: EventProvider {
    var access = EventAccess.allowed
    var calendars = Made.all, events: [CalendarEvent] = []
    private(set) var reads = 0, asks = 0, forgot = 0
    var changed: (() -> Void)?
    private final class Token {
        weak var from: MadeEvents?
        init(_ from: MadeEvents) { self.from = from }
        deinit { from?.changed = nil }
    }
    func ask(_ done: @escaping () -> Void) {
        asks += 1
        access = .allowed
        done()
    }
    func read(from: Date, to: Date) -> (calendars: [CalendarInfo], events: [CalendarEvent]) {
        reads += 1
        return (calendars, events.filter { $0.start < to && $0.end >= from })
    }
    func watch(_ changed: @escaping () -> Void) -> AnyObject? {
        self.changed = changed
        return Token(self)
    }
    func forget() { forgot += 1 }
}

@MainActor @Suite(.serialized) struct CalendarWiring {
    let home = Home("")
    init() { #expect(Project.ready) }

    /// The safety rule: a test, a rehearsal or a picture never gets the Mac's own calendars.
    @Test func onlyTheRealAppMayReadTheCalendars() {
        #expect(!Events.mayUseTheMac(bundle: "dev.kalon.Kalon", rehearsal: true))
        for bundle in [nil, "com.apple.dt.xctest.tool", "dev.kalon.Settings", "dev.kalon.quiet"] as [String?] {
            #expect(!Events.mayUseTheMac(bundle: bundle, rehearsal: false), "\(bundle ?? "none")")
        }
        #expect(Events.mayUseTheMac(bundle: "dev.kalon.Kalon", rehearsal: false))
        #expect(!Events.mayUseTheMac(bundle: Bundle.main.bundleIdentifier, rehearsal: false))
    }
    @Test func everythingStartsOff() throws {
        let settings = CalendarSettings(try home.config(""))
        #expect(!settings.on && !settings.next && !settings.refused && settings.holidays && settings.lead == 15 && settings.length == 24)
        #expect(CalendarSettings(try home.config("[calendar]\nevents = false")).refused)
        #expect(!CalendarSettings(try home.config("[calendar]\nnext = true")).next)  // nothing to show without events
        #expect(try home.config("[calendar]\nevents = true\nleft_out = [\"a\"]").problems.isEmpty)
    }
    @Test func macOSIsAskedOnlyWhenThePersonSwitchesOn() {
        #expect(Events.shouldAsk(wasOn: false, isOn: true, access: .notAsked, byPanel: false))
        #expect(!Events.shouldAsk(wasOn: nil, isOn: true, access: .notAsked, byPanel: false), "at the start")
        #expect(!Events.shouldAsk(wasOn: true, isOn: true, access: .notAsked, byPanel: false), "another setting changed, after a new build")
        #expect(!Events.shouldAsk(wasOn: false, isOn: true, access: .notAsked, byPanel: true))
        #expect(!Events.shouldAsk(wasOn: false, isOn: true, access: .refused, byPanel: false))
        #expect(!Events.shouldAsk(wasOn: false, isOn: false, access: .notAsked, byPanel: false))
    }
    @Test func theClockNeedsEventsOnlyWhenItShowsTheNextOne() throws {
        #expect(!ClockKind.needs("clock", try home.config("")).contains { $0 === NextMeetingSource.shared })
        #expect(!ClockKind.needs("clock", try home.config("[calendar]\nevents = true")).contains { $0 === NextMeetingSource.shared })
        #expect(ClockKind.needs("clock", try home.config("[calendar]\nevents = true\nnext = true")).contains { $0 === NextMeetingSource.shared })
    }
    private func with(_ made: MadeEvents, _ body: () async throws -> Void) async rethrows {
        let before = Events.provider
        Events.provider = made
        try await body()
        Events.provider = before
    }
    @Test func theClockSaysTheNextMeeting() async throws {
        let made = MadeEvents()
        let start = Date().addingTimeInterval(9 * 60 + 30)
        made.events = [CalendarEvent(id: "1", calendar: "work", title: "Standup", start: start, end: start.addingTimeInterval(900))]
        try await with(made) {
            let config = try home.config("[calendar]\nevents = true\nnext = true\n[widget.clock]\nformat = \"HH:mm\"")
            var keep: Keep? = Keep([NextMeetingSource.shared])
            #expect(await wait { !NextMeetingSource.shared.events.isEmpty })
            let content = ClockKind.content(Style(name: "clock", look: Look(config: config, theme: Theme(config: config), vertical: false, thickness: 32)))
            #expect(content?.text.hasSuffix(" · Standup in 10 min") == true, "\(content?.text ?? "")")
            #expect(content?.hint == "Standup")
            keep = nil
            _ = keep
            #expect(await wait { !NextMeetingSource.shared.running && made.changed == nil })
            #expect(NextMeetingSource.shared.events.isEmpty, "kept although nothing shows it")
        }
    }
    @Test func aMonthIsReadOnlyWhileOpenAndOnChanges() async {
        let made = MadeEvents()
        made.events = [Made.event("One", "2026-03-02 09:00", "2026-03-02 10:00")]
        await with(made) {
            let source = CalendarSource.shared
            source.show(from: Made.at("2026-03-01"), to: Made.at("2026-04-12"))
            #expect(made.reads == 0, "read with nothing on screen")
            source.turn(on: true)
            #expect(await wait { source.stretch?.events.count == 1 })
            try? await Task.sleep(for: .milliseconds(150))
            #expect(made.reads == 1, "asked again without a change")
            made.events = []
            made.changed?()
            #expect(await wait { source.stretch?.events.isEmpty == true })
            made.calendars = []  // taken away while open
            made.changed?()
            #expect(await wait { source.stretch?.calendars.isEmpty == true })
            source.turn(on: false)
            #expect(source.stretch == nil && made.changed == nil)
            #expect(await wait { made.forgot == 1 })
        }
    }
    @Test func withoutPermissionNothingIsRead() async {
        let made = MadeEvents()
        made.access = .refused
        await with(made) {
            let source = CalendarSource.shared
            source.turn(on: true)
            source.show(from: Made.at("2026-03-01"), to: Made.at("2026-04-12"))
            try? await Task.sleep(for: .milliseconds(100))
            #expect(made.reads == 0 && source.stretch == nil && source.access == .refused)
            made.access = .notAsked
            source.ask()
            #expect(await wait { source.stretch != nil })
            source.turn(on: false)
        }
    }
    @Test func theChoiceMadeInThePanelReachesTheBar() {
        for change in [CalendarChange.on, .answered, .leftOut(["a", "b"])] {
            guard case .calendar(let back)? = Wire.read(PanelReply.self, Wire.line(PanelReply.calendar(change))) else {
                Issue.record("not read")
                return
            }
            #expect(back == change)
        }
    }
}
