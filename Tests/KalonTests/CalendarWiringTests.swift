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
        #expect(settings.hours == .zeroToTwentyThree)  // the clock shows HH:mm from the start
        func hours(_ format: String) throws -> Locale.HourCycle? { CalendarSettings(try home.config("[widget.clock]\nformat = \"\(format)\"")).hours }
        #expect(try hours("EEE d|h:mm a") == .oneToTwelve)
        #expect(try hours("EEE 'the' d") == nil)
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
            // What is read aloud: the time, and what the bar says, with the title in full.
            #expect(content?.hint?.contains("Standup in 10 min") == true && content?.hint != "Standup", "\(content?.hint ?? "")")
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
    /// A sync sends one notice for each event it touches.
    @Test func manyNoticesAtOnceAreReadOnce() async {
        let made = MadeEvents()
        await with(made) {
            let source = CalendarSource.shared
            source.turn(on: true)
            source.show(from: Made.at("2026-03-01"), to: Made.at("2026-04-12"))
            #expect(await wait { source.stretch != nil })
            let before = made.reads
            made.events = [Made.event("New", "2026-03-02 09:00", "2026-03-02 10:00")]
            for _ in 0..<50 { made.changed?() }
            #expect(await wait { source.stretch?.events.count == 1 })
            try? await Task.sleep(for: .milliseconds(700))
            #expect(made.reads - before == 1)
            made.changed?()
            source.turn(on: false)  // closed while a read is still waiting
            try? await Task.sleep(for: .milliseconds(700))
            #expect(made.reads - before == 1 && source.stretch == nil && source.access == nil)
        }
        let other = MadeEvents()
        await with(other) {
            var keep: Keep? = Keep([NextMeetingSource.shared])
            #expect(await wait { other.reads == 1 })
            for _ in 0..<50 { other.changed?() }
            try? await Task.sleep(for: .milliseconds(900))
            #expect(other.reads == 2)
            keep = nil
            _ = keep
            #expect(await wait { !NextMeetingSource.shared.running })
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
    /// The control center makes the month anew at every change of page. What was chosen must still be there.
    @Test func choicesStayWhileThePanelIsOpen() throws {
        let source = CalendarSource.shared
        defer { source.choice = nil }
        let read = CalendarSettings(try home.config("[calendar]\nevents = true"))
        source.leaveOut("a", of: read)
        source.leaveOut("b", of: read)
        #expect(source.choice?.leftOut == ["a", "b"])
        source.leaveOut("a", of: read)
        #expect(source.choice?.leftOut == ["b"])
        source.choice = nil
        source.switchOn(CalendarSettings(try home.config("")))
        #expect(source.choice?.on == true)
    }
    @Test func aPermissionGivenElsewhereIsNoticedAtTheNextTick() async {
        let made = MadeEvents()
        made.access = .refused
        made.events = [CalendarEvent(id: "1", calendar: "work", title: "Standup", start: Date().addingTimeInterval(300), end: Date().addingTimeInterval(900))]
        await with(made) {
            let keep = Keep([NextMeetingSource.shared])
            #expect(made.reads == 0)
            made.access = .allowed  // in System Settings, of which nothing tells
            NextMeetingSource.shared.look()
            NextMeetingSource.shared.look()
            #expect(await wait { !NextMeetingSource.shared.events.isEmpty })
            #expect(made.reads == 1)
            NextMeetingSource.shared.look()
            try? await Task.sleep(for: .milliseconds(100))
            #expect(made.reads == 1, "read again at every tick")
            withExtendedLifetime(keep) {}
        }
        #expect(await wait { !NextMeetingSource.shared.running })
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
