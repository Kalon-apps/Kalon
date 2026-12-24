import Foundation
import Testing

@testable import Kalon

/// Everything about meetings and holidays that needs neither a screen nor the person's calendars. All of it is made up.
enum Made {
    static func zone(_ name: String = "Europe/Berlin") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: name)!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }
    /// "2026-03-29 09:30"
    static func at(_ text: String, _ calendar: Calendar = zone()) -> Date {
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = text.count > 10 ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"
        return format.date(from: text)!
    }
    static let work = CalendarInfo(id: "work", title: "Work", account: "Made up", color: "#3366cc")
    static let home = CalendarInfo(id: "home", title: "Home", account: "Made up", color: "#cc6633")
    static let more = CalendarInfo(id: "more", title: "More", account: "Made up", color: "#33aa66")
    static let club = CalendarInfo(id: "club", title: "Club", account: "Made up", color: "#aa33aa")
    static let feasts = CalendarInfo(id: "feasts", title: "Holidays in Nowhere", account: "Made up", color: "#888888", holidays: true)
    static let all = [work, home, more, club, feasts]
    static func event(_ title: String, _ from: String, _ to: String, in calendar: String = "work", _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
        var event = CalendarEvent(id: title + from, calendar: calendar, title: title, start: at(from), end: at(to))
        change(&event)
        return event
    }
    static func allDay(_ title: String, _ day: String, _ last: String? = nil, in calendar: String = "work") -> CalendarEvent {
        // As macOS gives them: from midnight to the last second of the last day.
        event(title, day + " 00:00", (last ?? day) + " 23:59", in: calendar) { $0.allDay = true }
    }
}

@Suite struct DaysOfEvents {
    private let calendar = Made.zone()
    private func days(_ events: [CalendarEvent], left: Set<String> = [], holidays: Bool = true, from: String = "2026-03-01", count: Int = 42) -> EventDays {
        EventDays(events, Made.all, leftOut: left, holidays: holidays, from: Made.at(from), count: count, calendar: calendar)
    }
    private func titles(_ days: EventDays, _ day: String) -> [String] { days.on(Made.at(day)).map(\.event.title) }

    @Test func allDayOnesComeFirstThenByTime() {
        let found = days([
            Made.event("Late", "2026-03-02 15:00", "2026-03-02 16:00"), Made.event("Early", "2026-03-02 09:00", "2026-03-02 10:00"),
            Made.allDay("Birthday", "2026-03-02"),
        ])
        #expect(titles(found, "2026-03-02") == ["Birthday", "Early", "Late"])
        #expect(titles(found, "2026-03-03") == [])
    }
    @Test func severalDaysAreOnEachOfThemAndNoMore() {
        let found = days([Made.allDay("Trip", "2026-03-02", "2026-03-04"), Made.event("Night", "2026-03-06 22:00", "2026-03-07 02:00")])
        for day in ["2026-03-02", "2026-03-03", "2026-03-04"] { #expect(titles(found, day) == ["Trip"]) }
        #expect(titles(found, "2026-03-01") == [] && titles(found, "2026-03-05") == [])
        #expect(titles(found, "2026-03-06") == ["Night"] && titles(found, "2026-03-07") == ["Night"])
    }
    /// An event that ends at midnight is not on the day that begins then, and one without length is on its day.
    @Test func theEndsOfADay() {
        let found = days([Made.event("Till midnight", "2026-03-02 22:00", "2026-03-03 00:00"), Made.event("Point", "2026-03-05 00:00", "2026-03-05 00:00")])
        #expect(titles(found, "2026-03-03") == [])
        #expect(titles(found, "2026-03-05") == ["Point"])
    }
    /// 29 March 2026 has 23 hours in Berlin, 25 October 25.
    @Test func summerTimeLosesNoDay() {
        let spring = days([Made.event("After", "2026-03-30 00:30", "2026-03-30 01:00"), Made.allDay("Short", "2026-03-29")])
        #expect(titles(spring, "2026-03-29") == ["Short"] && titles(spring, "2026-03-30") == ["After"])
        let autumn = days([Made.event("Late", "2026-10-25 23:30", "2026-10-25 23:45")], from: "2026-10-01")
        #expect(titles(autumn, "2026-10-25") == ["Late"] && titles(autumn, "2026-10-26") == [])
    }
    @Test func anotherTimeZoneMovesTheDay() {
        let tokyo = Made.zone("Asia/Tokyo")
        let event = Made.event("Call", "2026-03-02 20:00", "2026-03-02 21:00")  // Berlin, 04:00 the next day in Tokyo
        let found = EventDays([event], Made.all, leftOut: [], holidays: true, from: Made.at("2026-03-01", tokyo), count: 7, calendar: tokyo)
        #expect(found.on(Made.at("2026-03-03", tokyo)).count == 1 && found.on(Made.at("2026-03-02", tokyo)).isEmpty)
    }
    @Test func declinedAndCancelledAreNotThere() {
        let found = days([
            Made.event("No", "2026-03-02 09:00", "2026-03-02 10:00") { $0.declined = true },
            Made.event("Off", "2026-03-02 11:00", "2026-03-02 12:00") { $0.cancelled = true },
        ])
        #expect(titles(found, "2026-03-02") == [])
    }
    @Test func theSameInTwoCalendarsIsThereOnce() {
        let found = days([
            Made.event("Standup", "2026-03-02 09:00", "2026-03-02 09:15"),
            Made.event("standup ", "2026-03-02 09:00", "2026-03-02 09:15", in: "home") { $0.place = "https://meet.google.com/abc-defg-hij" },
        ])
        #expect(found.on(Made.at("2026-03-02")).count == 1)
        #expect(found.on(Made.at("2026-03-02")).first?.link != nil)  // the copy that says more is kept
        #expect(found.dots(Made.at("2026-03-02")).count == 1)
    }
    @Test func aDeclinedCopyHidesTheOther() {
        let found = days([
            Made.event("Party", "2026-03-02 19:00", "2026-03-02 20:00") { $0.uid = "one" },
            Made.event("Party", "2026-03-02 19:00", "2026-03-02 20:00", in: "home") { $0.uid = "one"; $0.declined = true },
        ])
        #expect(titles(found, "2026-03-02") == [])
    }
    /// Two meetings that only look alike: saying no to one must not take the other away.
    @Test func decliningALookalikeKeepsTheOther() {
        let found = days([
            Made.event("Interview", "2026-03-02 10:00", "2026-03-02 11:00") { $0.uid = "one" },
            Made.event("Interview", "2026-03-02 10:00", "2026-03-02 11:00", in: "home") { $0.uid = "two"; $0.declined = true },
        ])
        #expect(titles(found, "2026-03-02") == ["Interview"])
    }
    /// Two meetings that only look alike keep their two ways in. A holiday from two calendars is still one day off.
    @Test func twoMeetingsOfOneNameAreTwo() {
        let found = days([
            Made.event("Sync", "2026-03-02 10:00", "2026-03-02 11:00") { $0.uid = "one"; $0.url = "https://zoom.us/j/1" },
            Made.event("Sync", "2026-03-02 10:00", "2026-03-02 11:00", in: "home") { $0.uid = "two"; $0.url = "https://zoom.us/j/2" },
            Made.event("Sync", "2026-03-02 10:00", "2026-03-02 11:00", in: "more"),  // says nothing about which it is
            Made.event("Sync", "2026-03-02 10:00", "2026-03-02 11:00", in: "club") { $0.uid = "two" },
        ])
        #expect(found.on(Made.at("2026-03-02")).map { $0.link?.url.lastPathComponent }.sorted { ($0 ?? "") < ($1 ?? "") } == ["1", "2"])
        let feast = days([
            Made.event("Feast", "2026-03-02 00:00", "2026-03-02 23:59", in: "feasts") { $0.allDay = true; $0.uid = "a" },
            Made.event("Feast", "2026-03-02 00:00", "2026-03-02 23:59", in: "home") { $0.allDay = true; $0.uid = "b" },
        ])
        #expect(feast.on(Made.at("2026-03-02")).count == 1)
    }
    /// Each account names its copy in its own way, so another name alone does not make another meeting.
    @Test func oneMeetingFromTwoAccountsIsOne() {
        let link = "https://zoom.us/j/1"
        func pair(_ first: String, _ second: String, in calendar: String) -> [CalendarEvent] {
            [
                Made.event("Review", "2026-03-02 10:00", "2026-03-02 11:00") { $0.uid = "one"; $0.url = first },
                Made.event("Review", "2026-03-02 10:00", "2026-03-02 11:00", in: calendar) { $0.uid = "two"; $0.url = second },
            ]
        }
        func rows(_ events: [CalendarEvent]) -> [String?] { days(events).on(Made.at("2026-03-02")).map { $0.link?.url.absoluteString } }
        for events in [pair(link, link, in: "home"), pair(link, "", in: "home"), pair("", link, in: "home")] {
            #expect(rows(events) == [link])
            #expect(rows(events.reversed()) == [link])
        }
        #expect(rows(pair("", "", in: "home")).count == 1)
        // Two ways in, or two entries in one calendar, are two meetings.
        #expect(rows(pair(link, "https://zoom.us/j/2", in: "home")).count == 2)
        #expect(rows(pair("", "", in: "work")).count == 2)
        // Two in one calendar stay two when a copy of one of them comes from another.
        let copy = Made.event("Review", "2026-03-02 10:00", "2026-03-02 11:00", in: "club") { $0.uid = "three" }
        #expect(rows(pair("", "", in: "work") + [copy]).count == 2)
        let birthday = ["work", "home"].map { place in Made.event("Birthday", "2026-03-02 00:00", "2026-03-02 23:59", in: place) { $0.allDay = true; $0.uid = place } }
        #expect(days(birthday).on(Made.at("2026-03-02")).count == 1)
    }
    @Test func aHolidayStaysOneWhateverComesFirst() {
        let pair = [Made.allDay("Feast", "2026-03-02", in: "home"), Made.allDay("Feast", "2026-03-02", in: "feasts")]
        for events in [pair, pair.reversed()] {
            #expect(days(events).holiday(Made.at("2026-03-02")) == "Feast")
            #expect(days(events).on(Made.at("2026-03-02")).count == 1)
        }
        // With holidays off the person's own entry is still there.
        #expect(titles(days(pair, holidays: false), "2026-03-02") == ["Feast"])
    }
    @Test func whatHasEndedIsOverOnWhateverDay() {
        let found = days([Made.event("Talk", "2026-03-02 09:00", "2026-03-02 10:00"), Made.allDay("Whole", "2026-03-02")])
        let items = found.on(Made.at("2026-03-02"))
        #expect(items.map { $0.isOver(Made.at("2026-03-05 12:00")) } == [false, true])
        #expect(items.map { $0.isOver(Made.at("2026-03-02 09:30")) } == [false, false])
    }
    /// In Chile the clock goes forward at midnight, so that day begins at one.
    @Test func aDayThatBeginsAtOneLosesNothing() {
        let chile = Made.zone("America/Santiago")
        let event = CalendarEvent(id: "1", calendar: "work", title: "Trip", start: Made.at("2026-09-05 00:00", chile), end: Made.at("2026-09-08 23:59", chile), allDay: true)
        let found = EventDays([event], Made.all, leftOut: [], holidays: true, from: Made.at("2026-09-01 12:00", chile), count: 14, calendar: chile)
        for day in 5...8 { #expect(found.on(Made.at("2026-09-0\(day) 12:00", chile)).count == 1, "\(day)") }
    }
    @Test func atMostThreeDotsOfDifferentColours() {
        let found = days(
            ["work", "work", "home", "more", "club"].enumerated().map { Made.event("E\($0)", "2026-03-02 0\($0):00", "2026-03-02 0\($0):30", in: $1) })
        #expect(found.dots(Made.at("2026-03-02")) == ["#3366cc", "#cc6633", "#33aa66"])
        #expect(found.dots(Made.at("2026-03-03")).isEmpty)
    }
    @Test func holidaysAreNamedAndHaveNoDot() {
        let events = [Made.allDay("Spring Day", "2026-03-02", in: "feasts")]
        #expect(days(events).holiday(Made.at("2026-03-02")) == "Spring Day")
        #expect(days(events).dots(Made.at("2026-03-02")).isEmpty)
        #expect(days(events, holidays: false).on(Made.at("2026-03-02")).isEmpty)
        #expect(days(events, holidays: false).holiday(Made.at("2026-03-02")) == nil)
    }
    /// A calendar that was left out or is gone does not matter.
    @Test func aCalendarLeftOutOrTakenAwayShowsNothing() {
        let events = [Made.event("Mine", "2026-03-02 09:00", "2026-03-02 10:00"), Made.event("Gone", "2026-03-02 11:00", "2026-03-02 12:00", in: "nowhere")]
        #expect(titles(days(events), "2026-03-02") == ["Mine"])
        #expect(titles(days(events, left: ["work", "never there"]), "2026-03-02") == [])
    }
    @Test func theTimeSaysWhatIsTrueOnThatDay() {
        let found = days([Made.event("Night", "2026-03-06 22:00", "2026-03-08 02:00"), Made.event("Talk", "2026-03-09 09:00", "2026-03-09 10:30")])
        func when(_ day: String) -> String? { found.on(Made.at(day)).first.map { found.when($0, on: Made.at(day)) } }
        #expect(when("2026-03-06") == "from 22:00")
        #expect(when("2026-03-07") == "All day")
        #expect(when("2026-03-08") == "until 2:00")
        #expect(when("2026-03-09") == "9:00 – 10:30")
    }
    /// A Mac set to am and pm, and a bar that counts to 24: the meetings go with the bar, and the other way round.
    @Test func theHoursAreWrittenAsInTheBar() {
        var india = Made.zone("Asia/Kolkata")
        india.locale = Locale(identifier: "en_IN")
        let talk = Made.event("Talk", "2026-03-09 13:00", "2026-03-09 18:30") {
            $0.start = Made.at("2026-03-09 13:00", india)
            $0.end = Made.at("2026-03-09 18:30", india)
        }
        func when(_ hours: Locale.HourCycle?, _ calendar: Calendar) -> String {
            let day = Made.at("2026-03-09", calendar)
            let days = EventDays([talk], Made.all, leftOut: [], holidays: true, from: day, count: 1, calendar: calendar, hours: hours)
            return days.on(day).first.map { days.when($0, on: day) }?.replacingOccurrences(of: "\u{202F}", with: " ") ?? ""
        }
        #expect(when(.zeroToTwentyThree, india) == "13:00 – 18:30")
        #expect(when(nil, india).lowercased() == "1:00 pm – 6:30 pm")
        india.locale = Locale(identifier: "en_GB")
        #expect(when(.oneToTwelve, india).lowercased() == "1:00 pm – 6:30 pm")
    }
    @Test func nowAndNextAreMarked() {
        let found = days([
            Made.event("Done", "2026-03-02 08:00", "2026-03-02 09:00"), Made.event("Running", "2026-03-02 09:30", "2026-03-02 11:00"),
            Made.event("Soon", "2026-03-02 12:00", "2026-03-02 13:00"), Made.event("Later", "2026-03-02 15:00", "2026-03-02 16:00"),
            Made.allDay("Whole", "2026-03-02"),
        ])
        let marks = found.marks(Made.at("2026-03-02 10:00"))
        let named = Dictionary(uniqueKeysWithValues: found.on(Made.at("2026-03-02")).compactMap { item in marks[item.id].map { (item.event.title, $0) } })
        #expect(named == ["Running": "now", "Soon": "next"])
    }
    @Test func thousandsOfEventsAreQuick() {
        let events = (0..<5000).map { number in
            var event = Made.event("Meeting \(number)", "2026-03-02 09:00", "2026-03-02 10:00")
            event.start += Double(number % 40) * 86400
            event.end += Double(number % 40) * 86400
            return event
        }
        let start = Date()
        let found = days(events)
        #expect(found.on(Made.at("2026-03-02")).count == 125)
        #expect(Date().timeIntervalSince(start) < 1)
    }
    @Test func textFromStrangersIsMadeCalm() {
        let found = days([Made.event("A\nB\u{202E}C\t" + String(repeating: "x", count: 900), "2026-03-02 09:00", "2026-03-02 10:00")])
        let title = found.on(Made.at("2026-03-02")).first?.title ?? ""
        #expect(title.hasPrefix("A B C x") && title.count <= 200)
        #expect(days([Made.event("  ", "2026-03-02 09:00", "2026-03-02 10:00")]).on(Made.at("2026-03-02")).first?.title == "No title")
    }
}

@Suite struct LinksToJoin {
    private func found(_ text: String) -> String? { MeetingLink.find(url: "", place: "", notes: text)?.url.absoluteString }

    @Test func theKnownServices() {
        for link in [
            "https://meet.google.com/abc-defg-hij", "https://zoom.us/j/123456?pwd=aB1", "https://us02web.zoom.us/j/9", "https://acme.zoom.us/my/ada",
            "https://teams.microsoft.com/l/meetup-join/19%3ameeting_x%40thread.v2/0?context=%7b%22Tid%22%3a%221%22%7d",
            "https://teams.live.com/meet/912345", "https://acme.webex.com/meet/ada", "https://acme.webex.com/acme/j.php?MTID=m12",
        ] {
            #expect(found("Join here: \(link) see you") == link, "\(link)")
        }
    }
    @Test func nothingElseIsEverOpened() {
        for link in [
            "http://zoom.us/j/1", "https://zoom.us.evil.example/j/1", "https://evilzoom.us/j/1", "https://evil.example/?u=https%3A%2F%2Fzoom.us%2Fj%2F1",
            "https://zoom.us@evil.example/j/1", "https://user:pw@zoom.us/j/1", "https://zoom.us:8443/j/1", "https://evil.example\\@zoom.us/j/1",
            "https://zооm.us/j/1", "https://meet.google.com.evil.example/abc-defg-hij", "https://meet.google.com/", "https://zoom.us/",
            "https://zoom.us/download", "https://teams.microsoft.com/l/channel/x", "file:///Applications/zoom.us", "zoommtg://zoom.us/join?confno=1",
            "https://google.com/url?q=https://evil.example", "https://zoom.us/j/../../download",
        ] {
            #expect(found("see \(link) now") == nil, "\(link)")
        }
    }
    @Test func fromTheLinkThePlaceOrTheNotes() {
        let zoom = "https://zoom.us/j/1", meet = "https://meet.google.com/abc-defg-hij"
        #expect(MeetingLink.find(url: meet, place: zoom, notes: "")?.url.absoluteString == meet)
        #expect(MeetingLink.find(url: "https://evil.example", place: zoom, notes: meet)?.url.absoluteString == zoom)
        #expect(MeetingLink.find(url: "", place: "Room 1", notes: "<a href=\"\(meet)\">Join</a>")?.url.absoluteString == meet)
        #expect(found("(\(zoom)).") == zoom)
        #expect(found("<\(zoom)?pwd=a&amp;b=2>") == zoom + "?pwd=a&b=2")
    }
    /// Google's invitations do the same with theirs.
    @Test func unwrappedFromGooglesAddress() {
        let wrapped = "https://www.google.com/url?q=https%3A%2F%2Fzoom.us%2Fj%2F1&sa=D"
        #expect(found(wrapped) == "https://zoom.us/j/1")
        for other in [
            wrapped.replacingOccurrences(of: "zoom.us", with: "evil.example"), wrapped.replacingOccurrences(of: "www.google.com", with: "google.com.evil.example"),
            wrapped.replacingOccurrences(of: "www.google.com", with: "sites.google.com"), wrapped.replacingOccurrences(of: "/url?", with: "/urls?"),
            "https://www.google.com/url?q=" + wrapped.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!,
            "https://www.google.com/url?q=http%3A%2F%2Fzoom.us%2Fj%2F1",
        ] {
            #expect(found(other) == nil, "\(other)")
        }
    }
    /// Outlook wraps links in an address of its own.
    @Test func unwrappedFromOutlooksSafeLinks() {
        let wrapped = "https://nam01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fzoom.us%2Fj%2F1&data=x"
        #expect(found(wrapped) == "https://zoom.us/j/1")
        #expect(found(wrapped.replacingOccurrences(of: "zoom.us", with: "evil.example")) == nil)
    }
}

@Suite struct TheNextMeeting {
    private let calendar = Made.zone()
    private func words(_ events: [CalendarEvent], _ now: String, lead: Int = 15, length: Int = 24, left: Set<String> = []) -> String? {
        NextMeeting.of(events, Made.all, leftOut: left, now: Made.at(now), lead: lead)?.words(Made.at(now), length: length)
    }
    private let standup = Made.event("Standup", "2026-03-02 10:00", "2026-03-02 10:30")

    @Test func shownFromTheLeadTimeUntilFiveMinutesIn() {
        #expect(words([standup], "2026-03-02 09:44") == nil)
        #expect(words([standup], "2026-03-02 09:45") == "Standup in 15 min")
        #expect(words([standup], "2026-03-02 09:50") == "Standup in 10 min")
        #expect(words([standup], "2026-03-02 10:00") == "Standup now")
        #expect(words([standup], "2026-03-02 10:04") == "Standup now")
        #expect(words([standup], "2026-03-02 10:05") == nil)
        #expect(words([standup], "2026-03-02 08:55", lead: 90) == "Standup in 1 h 5 min")
    }
    @Test func theOneAboutToStartGoesBeforeTheOneJustStarted() {
        let next = Made.event("Review", "2026-03-02 10:10", "2026-03-02 11:00")
        #expect(words([standup, next], "2026-03-02 10:01") == "Review in 9 min")
        #expect(words([next, standup], "2026-03-02 09:55") == "Standup in 5 min")
    }
    @Test func onlyRealMeetings() {
        let no: [CalendarEvent] = [
            Made.allDay("Birthday", "2026-03-02"), Made.event("No", "2026-03-02 10:00", "2026-03-02 11:00") { $0.declined = true },
            Made.event("Off", "2026-03-02 10:00", "2026-03-02 11:00") { $0.cancelled = true },
            Made.event("Away", "2026-03-02 10:00", "2026-03-05 11:00"), Made.event("Feast", "2026-03-02 10:00", "2026-03-02 11:00", in: "feasts"),
            Made.event("Gone", "2026-03-02 10:00", "2026-03-02 11:00", in: "nowhere"),
        ]
        #expect(words(no, "2026-03-02 09:55") == nil)
        #expect(words([standup], "2026-03-02 09:55", left: ["work"]) == nil)
    }
    @Test func aLongTitleIsCut() {
        let long = Made.event("Quarterly planning with everyone", "2026-03-02 10:00", "2026-03-02 11:00")
        #expect(words([long], "2026-03-02 09:55", length: 12) == "Quarterly p… in 5 min")
    }
}
