import Foundation

/// Meetings and holidays as Kalon sees them, whoever they come from. Nothing of an event is ever written to a log or a file.
struct CalendarInfo: Equatable, Identifiable {
    let id: String, title: String, account: String
    /// "#rrggbb"
    let color: String
    var holidays = false

    /// macOS does not say which calendars hold holidays. They are recognised by their name, and nobody can write into them.
    static func holidays(title: String, writable: Bool) -> Bool {
        let words = ["holiday", "feiertag", "jours fériés", "festiv", "vacances", "dias feriados", "feriados", "helgdag", "helligdag", "feestdagen", "祝日"]
        return !writable && words.contains { title.lowercased().contains($0) }
    }
}

struct CalendarEvent: Equatable {
    var id: String, calendar: String, title: String
    var start: Date, end: Date
    var allDay = false
    var place = "", notes = "", url = ""
    var declined = false, cancelled = false
    /// What the same event has in every calendar it is in.
    var uid = ""
    /// The address that shows it in the calendar app. Empty when there is none.
    var opens = ""
}

/// Whether macOS lets Kalon read the calendars.
enum EventAccess: Equatable { case allowed, notAsked, refused }

/// Titles and places come from strangers: one line, nothing that turns the text around, and not without end.
func calmText(_ text: String, most: Int = 200) -> String {
    let marks = CharacterSet.controlCharacters.union(.newlines).union(CharacterSet(charactersIn: "\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}"))
    let plain = String(String.UnicodeScalarView(text.unicodeScalars.prefix(most * 2).map { marks.contains($0) ? " " : $0 }))
    return String(plain.split(separator: " ").joined(separator: " ").prefix(most))
}

/// One event as it is shown.
struct DayEvent: Identifiable {
    let id: String
    let event: CalendarEvent
    let title: String, color: String, holiday: Bool
    /// Looked for only when somebody asks: the clock and the month have no use for it, and notes can be long.
    var link: MeetingLink? { MeetingLink.find(url: event.url, place: event.place, notes: event.notes) }
    /// All-day ones are never over: there is nothing to come too late to.
    func isOver(_ now: Date) -> Bool { !event.allDay && event.end <= now }
}

/// The events of a stretch of days, sorted once, so that looking at a day costs nothing.
struct EventDays {
    private var days: [Date: [DayEvent]] = [:]
    let calendar: Calendar
    /// As the clock in the bar writes the hour; nil is as the Mac does.
    private let hours: Locale.HourCycle?

    init(
        _ events: [CalendarEvent], _ calendars: [CalendarInfo], leftOut: Set<String>, holidays: Bool, from: Date, count: Int, calendar: Calendar,
        hours: Locale.HourCycle? = nil
    ) {
        (self.calendar, self.hours) = (calendar, hours)
        let first = calendar.startOfDay(for: from)
        guard let last = calendar.date(byAdding: .day, value: count, to: first) else { return }
        for item in Self.shown(events, calendars, leftOut: leftOut, holidays: holidays) where item.event.start < last && item.event.end >= first {
            var day = calendar.startOfDay(for: max(item.event.start, first))
            while day < last && (day < item.event.end || day == calendar.startOfDay(for: item.event.start)) {
                days[day, default: []].append(item)
                // Its start again: where the clock goes forward at midnight, a day begins at one, and the next at twelve.
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = calendar.startOfDay(for: next)
            }
        }
        for (day, list) in days {
            days[day] = list.sorted { a, b in
                let whole = (covers(a.event, day), covers(b.event, day))
                if a.holiday != b.holiday { return a.holiday }
                if whole.0 != whole.1 { return whole.0 }
                if !whole.0, a.event.start != b.event.start { return a.event.start < b.event.start }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        }
    }

    /// What is to be seen: from calendars that are there and wanted, each thing once, without what was declined or called off.
    static func shown(_ events: [CalendarEvent], _ calendars: [CalendarInfo], leftOut: Set<String>, holidays: Bool) -> [DayEvent] {
        let known = Dictionary(calendars.map { ($0.id, $0) }) { first, _ in first }
        let wanted = events.filter { event in known[event.calendar].map { !leftOut.contains($0.id) && (holidays || !$0.holidays) } ?? false }
        /// The same event in another calendar, and not one that only looks like it.
        func same(_ event: CalendarEvent) -> String? { event.uid.isEmpty ? nil : "\(event.uid) \(event.start.timeIntervalSince1970)" }
        // Answering in one calendar counts for the copy in the other.
        let no = Set(wanted.filter { $0.declined || $0.cancelled }.compactMap(same))
        var all: [DayEvent] = [], place: [String: [Int]] = [:]
        /// For each row, what every calendar calls its copy.
        var copies: [Int: [String: String]] = [:]
        // macOS gives them in no fixed order, and which copy stays must not depend on it.
        for event in wanted.sorted(by: { ($0.start, $0.calendar) < ($1.start, $1.calendar) })
        where !event.declined && !event.cancelled && !(same(event).map(no.contains) ?? false) {
            let info = known[event.calendar]!
            let title = calmText(event.title)
            let item = DayEvent(
                id: "\(event.id) \(event.start.timeIntervalSince1970)", event: event, title: title.isEmpty ? "No title" : title, color: info.color,
                holiday: info.holidays)
            let key = "\(title.lowercased())\n\(event.start.timeIntervalSince1970)\n\(event.end.timeIntervalSince1970)\n\(event.allDay)"
            let alike = place[key] ?? []
            // The same name is the same event. Another name is another one only in the same calendar, or where the ways in
            // differ: each account names its copy in its own way. A holiday is one day off.
            let at = alike.first { !event.uid.isEmpty && copies[$0]?.values.contains(event.uid) == true } ?? alike.first { at in
                if all[at].holiday || item.holiday || event.uid.isEmpty { return true }
                if copies[at]?[event.calendar] != nil { return false }
                guard copies[at] != nil, let mine = item.link, let theirs = all[at].link else { return true }
                return mine.url == theirs.url
            }
            if !event.uid.isEmpty { copies[at ?? all.count, default: [:]][event.calendar] = event.uid }
            guard let at else {
                place[key, default: []].append(all.count)
                all.append(item)
                continue
            }
            // A holiday stays a holiday; otherwise the copy that can be joined is kept.
            if !all[at].holiday, item.holiday || (all[at].link == nil && item.link != nil) { all[at] = item }
        }
        return all
    }

    func on(_ day: Date) -> [DayEvent] { days[calendar.startOfDay(for: day)] ?? [] }
    func holiday(_ day: Date) -> String? {
        let names = on(day).filter(\.holiday).map(\.title)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
    /// The colours of the calendars that have something on this day, three at most.
    func dots(_ day: Date) -> [String] {
        var found: [String] = []
        for item in on(day) where !item.holiday && !found.contains(item.color) {
            found.append(item.color)
            if found.count == 3 { break }
        }
        return found
    }

    private func covers(_ event: CalendarEvent, _ day: Date) -> Bool {
        let start = calendar.startOfDay(for: day)
        guard let next = calendar.date(byAdding: .day, value: 1, to: start) else { return event.allDay }
        return event.allDay || (event.start <= start && event.end >= next)
    }
    private func clock(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        var place = Locale.Components(locale: calendar.locale ?? .current)
        if let hours { place.hourCycle = hours }
        style.locale = Locale(components: place)
        return parts.hour == nil ? "" : date.formatted(style)
    }
    /// When it is, as far as this day is concerned.
    func when(_ item: DayEvent, on day: Date) -> String {
        let event = item.event
        if covers(event, day) { return "All day" }
        let start = calendar.startOfDay(for: day)
        let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        if event.start < start { return "until " + clock(event.end) }
        if event.end > next { return "from " + clock(event.start) }
        return event.end > event.start ? clock(event.start) + " – " + clock(event.end) : clock(event.start)
    }
    /// "now" for what is going on, "next" for the first that is still to come. All-day ones are neither.
    func marks(_ now: Date) -> [String: String] {
        var marks: [String: String] = [:], next: Date?
        for item in on(now) where !item.holiday && !covers(item.event, now) {
            if item.event.start <= now {
                if item.event.end > now { marks[item.id] = "now" }
            } else if next == nil || item.event.start == next {
                next = item.event.start
                marks[item.id] = "next"
            }
        }
        return marks
    }
}

/// The meeting that the bar says beside the clock.
struct NextMeeting: Equatable {
    let title: String, start: Date
    /// It stays this long after it began.
    static let stays = 5.0 * 60

    static func of(_ events: [CalendarEvent], _ calendars: [CalendarInfo], leftOut: Set<String>, now: Date, lead: Int) -> NextMeeting? {
        let meetings = EventDays.shown(events, calendars, leftOut: leftOut, holidays: false).filter {
            let event = $0.event
            return !event.allDay && event.end.timeIntervalSince(event.start) < 86400 && event.start > now.addingTimeInterval(-stays)
                && event.start.timeIntervalSince(now) <= Double(lead) * 60 && (event.end > now || event.start > now)
        }.sorted { ($0.event.start, $0.title) < ($1.event.start, $1.title) }
        let found = meetings.first { $0.event.start > now } ?? meetings.last
        return found.map { NextMeeting(title: $0.title, start: $0.event.start) }
    }
    func words(_ now: Date, length: Int) -> String {
        let short = title.count > length ? title.prefix(max(1, length - 1)).trimmingCharacters(in: .whitespaces) + "…" : title
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return short + " now" }
        let hours = minutes / 60, rest = minutes % 60
        return short + " in " + (hours == 0 ? "\(minutes) min" : rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min")
    }
}
