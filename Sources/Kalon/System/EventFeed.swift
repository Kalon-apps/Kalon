import AppKit
import EventKit

/// Where events come from. The real one is macOS; tests and pictures have a made-up one.
protocol EventProvider: AnyObject {
    var access: EventAccess { get }
    /// Shows the question of macOS. Only ever after the person asked for it.
    func ask(_ done: @escaping () -> Void)
    /// Takes a while with many events, so it is never called on the main thread.
    func read(from: Date, to: Date) -> (calendars: [CalendarInfo], events: [CalendarEvent])
    /// Calls on the main thread when something in the calendars changed, for as long as the answer is kept.
    func watch(_ changed: @escaping () -> Void) -> AnyObject?
    /// Lets go of everything that `read` took.
    func forget()
}

/// For every copy that must not look into anybody's calendars.
final class NoEvents: EventProvider {
    let access = EventAccess.notAsked
    func ask(_: @escaping () -> Void) {}
    func read(from _: Date, to _: Date) -> (calendars: [CalendarInfo], events: [CalendarEvent]) { ([], []) }
    func watch(_: @escaping () -> Void) -> AnyObject? { nil }
    func forget() {}
}

enum Events {
    /// Only the installed kind of app, and never a test, a rehearsal or a picture, gets the real one.
    static func mayUseTheMac(bundle: String?, rehearsal: Bool) -> Bool { bundle == "dev.kalon.Kalon" && !rehearsal }
    static var provider: EventProvider = mayUseTheMac(bundle: Bundle.main.bundleIdentifier, rehearsal: Rehearsal.quiet) ? MacEvents() : NoEvents()

    /// Whether switching events on is the moment to ask macOS. It is not when Kalon starts, and not when the panel does the asking.
    static func shouldAsk(wasOn: Bool?, isOn: Bool, access: @autoclosure () -> EventAccess, byPanel: Bool) -> Bool {
        // macOS is not even asked how things stand unless events were just switched on.
        wasOn == false && isOn && !byPanel && access() == .notAsked
    }

    /// Shows one event in the calendar app.
    static func show(_ event: CalendarEvent) {
        guard !Rehearsal.quiet, !Rehearsal.unseen else { return }
        if let url = URL(string: event.opens), url.scheme == "ical", NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Calendar.app"), configuration: .init())
    }
    static func join(_ link: MeetingLink) {
        if !Rehearsal.quiet, !Rehearsal.unseen { NSWorkspace.shared.open(link.url) }
    }
}

/// The calendars of the Mac, which macOS fills from iCloud, Google, Exchange and the others. Kalon only reads.
final class MacEvents: EventProvider {
    private var kept: EKEventStore?
    private let lock = NSLock()
    private var store: EKEventStore {
        lock.lock()
        defer { lock.unlock() }
        if let kept { return kept }
        let new = EKEventStore()
        kept = new
        return new
    }

    var access: EventAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .refused  // also "may only add events", with which nothing can be read
        }
    }
    func ask(_ done: @escaping () -> Void) {
        store.requestFullAccessToEvents { _, _ in
            DispatchQueue.main.async { [self] in
                forget()  // one made before the answer goes on seeing nothing
                done()
            }
        }
    }
    func read(from: Date, to: Date) -> (calendars: [CalendarInfo], events: [CalendarEvent]) {
        guard access == .allowed else { return ([], []) }
        let store = store
        let calendars = store.calendars(for: .event).map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier, title: calmText(calendar.title, most: 80), account: calmText(calendar.source?.title ?? "", most: 80),
                color: Self.hex(calendar.cgColor),
                holidays: calendar.type != .birthday
                    && CalendarInfo.holidays(title: calendar.title, writable: calendar.allowsContentModifications))
        }
        let found = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
        return (calendars, found.compactMap(Self.event))
    }
    private static func event(_ event: EKEvent) -> CalendarEvent? {
        guard let calendar = event.calendar, let start = event.startDate, let end = event.endDate else { return nil }
        let item = event.calendarItemIdentifier
        var made = CalendarEvent(id: event.eventIdentifier ?? item, calendar: calendar.calendarIdentifier, title: event.title ?? "", start: start, end: end)
        made.allDay = event.isAllDay
        made.place = String((event.location ?? "").prefix(2000))
        made.notes = String((event.notes ?? "").prefix(40_000))
        made.url = event.url?.absoluteString ?? ""
        made.cancelled = event.status == .canceled
        made.uid = event.calendarItemExternalIdentifier ?? ""
        made.declined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
        var day = ""
        if event.hasRecurrenceRules {
            // One of a series is found by its day too.
            let format = ISO8601DateFormatter()
            format.formatOptions = [.withYear, .withMonth, .withDay, .withTime]
            day = format.string(from: start) + "Z/"
        }
        made.opens = "ical://ekevent/\(day)\(item.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item)?method=show&options=more"
        return made
    }
    private static func hex(_ color: CGColor?) -> String {
        guard let color, let c = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else { return "#888888" }
        return String(format: "#%02x%02x%02x", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
    func watch(_ changed: @escaping () -> Void) -> AnyObject? {
        Watching(NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in changed() })
    }
    private final class Watching {
        let token: NSObjectProtocol
        init(_ token: NSObjectProtocol) { self.token = token }
        deinit { NotificationCenter.default.removeObserver(token) }
    }
    func forget() {
        lock.lock()
        defer { lock.unlock() }
        kept = nil
    }
}

/// A sync sends a notice for every event it touches. They are gathered, and answered once, half a second after the first.
private func gathered(_ answer: @escaping () -> Void) -> () -> Void {
    var due = false
    return {
        guard !due else { return }
        due = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            due = false
            answer()
        }
    }
}

/// The events of the stretch of days that a calendar on screen shows. Read in the background, and let go with the panel.
final class CalendarSource: Source {
    static let shared = CalendarSource()
    struct Stretch: Equatable {
        let from: Date, to: Date
        var calendars: [CalendarInfo] = [], events: [CalendarEvent] = []
    }
    @Published private(set) var stretch: Stretch?
    /// nil while nothing is shown.
    @Published private(set) var access: EventAccess?
    private var wanted: (from: Date, to: Date)?, watch: AnyObject?, turn = 0
    private let queue = DispatchQueue(label: "calendar", qos: .userInitiated)

    override func start() {
        watch = Events.provider.watch(gathered { [weak self] in if self?.running == true { self?.reload() } })
        reload()
    }
    override func stop() {
        (watch, stretch, wanted, access) = (nil, nil, nil, nil)
        turn += 1
        queue.async { Events.provider.forget() }
    }
    func show(from: Date, to: Date) {
        guard wanted?.from != from || wanted?.to != to else { return }
        wanted = (from, to)
        reload()
    }
    /// What was chosen in the panel that is open. The panel's copy of the settings is from when it opened, and the control
    /// center makes the month anew at every change of page.
    @Published var choice: CalendarSettings?
    func switchOn(_ read: CalendarSettings) {
        var new = choice ?? read
        if !new.on {
            new.on = true
            choice = new
            Bridges.current.calendar(.on)
        }
        ask()
    }
    func leaveOut(_ id: String, of read: CalendarSettings) {
        var new = choice ?? read
        if new.leftOut.remove(id) == nil { new.leftOut.insert(id) }
        choice = new
        Bridges.current.calendar(.leftOut(new.leftOut.sorted()))
    }
    func ask() {
        Events.provider.ask { [weak self] in
            self?.reload()
            // The bar has no other way to hear of it, and may have a meeting to say now.
            Bridges.current.calendar(.answered)
        }
    }
    func reload() {
        access = Events.provider.access
        turn += 1
        guard running, access == .allowed, let wanted else {
            stretch = nil
            return
        }
        let now = turn
        let provider = Events.provider
        queue.async { [weak self] in
            let found = provider.read(from: wanted.from, to: wanted.to)
            DispatchQueue.main.async {
                guard let self, now == self.turn else { return }  // another month was asked for meanwhile
                self.stretch = Stretch(from: wanted.from, to: wanted.to, calendars: found.calendars, events: found.events)
            }
        }
    }
}

/// Today and tomorrow, for the meeting beside the clock. It has no timer of its own: the clock ticks each minute anyway,
/// and it reads again when the calendars change, after sleep, at midnight and when the clock is set.
final class NextMeetingSource: Source {
    static let shared = NextMeetingSource()
    private(set) var calendars: [CalendarInfo] = [], events: [CalendarEvent] = []
    private var watch: AnyObject?, wake: WorkspaceWatch?, moved: [NSObjectProtocol] = [], turn = 0
    /// Whether it has, or is about to have, what there is.
    private var reading = false
    private let queue = DispatchQueue(label: "next meeting", qos: .utility)

    override func start() {
        watch = Events.provider.watch(gathered { [weak self] in if self?.running == true { self?.reload() } })
        wake = WorkspaceWatch(NSWorkspace.didWakeNotification) { [weak self] _ in self?.reload() }
        moved = [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.reload() }
        }
        reload()
    }
    override func stop() {
        (watch, wake, calendars, events, reading) = (nil, nil, [], [], false)
        moved.forEach(NotificationCenter.default.removeObserver)
        moved = []
        turn += 1
        queue.async { Events.provider.forget() }
    }
    /// Nothing tells when the permission is given in System Settings, so the clock has a look at each tick.
    func look() {
        if running, !reading, Events.provider.access == .allowed { reload() }
    }
    func reload() {
        turn += 1
        let now = turn, provider = Events.provider
        reading = running && provider.access == .allowed
        guard reading else {
            (calendars, events) = ([], [])
            changed()
            return
        }
        let from = Date().addingTimeInterval(-3600)
        queue.async { [weak self] in
            let found = provider.read(from: from, to: from.addingTimeInterval(49 * 3600))
            DispatchQueue.main.async {
                guard let self, now == self.turn else { return }
                (self.calendars, self.events) = found
                self.changed()
            }
        }
    }
}
