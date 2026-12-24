import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// The calendar with made-up events, in windows nobody sees. `KALON_CALENDAR_PICTURES=FOLDER` saves what it looks like there.
/// Part of the suite that takes turns with the made-up source of events.
extension CalendarWiring {
    private nonisolated static let folder = ProcessInfo.processInfo.environment["KALON_CALENDAR_PICTURES"].map { URL(fileURLWithPath: $0) }
    private static let calendar = Calendar.current
    private static func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private static let now = at(14, 10, 40)

    private func made() -> MadeEvents {
        let made = MadeEvents()
        made.calendars = [
            CalendarInfo(id: "work", title: "Work", account: "ada@example.com", color: "#3b82f6"),
            CalendarInfo(id: "home", title: "Home", account: "ada@example.com", color: "#f97316"),
            CalendarInfo(id: "club", title: "Sailing club", account: "iCloud", color: "#10b981"),
            CalendarInfo(id: "born", title: "Birthdays", account: "Other", color: "#a855f7"),
            CalendarInfo(id: "feasts", title: "Holidays in Nowhere", account: "Other", color: "#888888", holidays: true),
        ]
        var number = 0
        func add(_ title: String, _ calendar: String, _ day: Int, _ from: Int, _ to: Int, _ change: (inout CalendarEvent) -> Void = { _ in }) {
            number += 1
            var event = CalendarEvent(
                id: "\(number)", calendar: calendar, title: title, start: Self.at(day, from / 100, from % 100), end: Self.at(day, to / 100, to % 100))
            change(&event)
            made.events.append(event)
        }
        func whole(_ title: String, _ calendar: String, _ day: Int) { add(title, calendar, day, 0, 2359) { $0.allDay = true } }
        // A full day.
        whole("Ada’s birthday", "born", 14)
        add("Standup", "work", 14, 900, 915)
        add("Design review of the new engine", "work", 14, 1030, 1130) {
            $0.place = "Room Babbage"
            $0.url = "https://meet.google.com/abc-defg-hij"
        }
        add("Lunch with Grace", "home", 14, 1230, 1330) { $0.place = "Café Lovelace" }
        add("Quarterly planning with everybody from all three floors and the people who join from home", "work", 14, 1400, 1530) {
            $0.notes = "https://acme.zoom.us/j/123456"
            $0.place = "https://acme.zoom.us/j/123456"
        }
        add("Dentist", "home", 14, 1600, 1630)
        add("Sailing", "club", 14, 1800, 2000) { $0.place = "North pier" }
        for day in [2, 3, 7, 8, 9, 15, 16, 21, 22] { add("Standup", "work", day, 900, 915) }
        for day in [3, 9, 15, 21] { add("Dinner", "home", day, 1900, 2100) }
        for day in [5, 9, 19] { add("Practice", "club", day, 1700, 1900) }
        whole("Winter Day", "feasts", 24)
        whole("Boxing Day", "feasts", 26)
        whole("Founding Day", "feasts", 14)
        return made
    }
    private func config(_ theme: String, _ more: String = "[calendar]\nevents = true") throws -> Config {
        try home.config("[theme]\nmode = \"\(theme == "dark" ? "dark" : "light")\"\neink = \(theme == "eink")\ncolors = \"\(home.folder.path)/none.json\"\n" + more)
    }
    private func save(_ view: NSView, _ name: String) throws -> Int {
        view.layoutSubtreeIfNeeded()
        let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: map)
        if let folder = Self.folder {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try map.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        }
        return Int(view.bounds.height)
    }
    /// The panel as it stands below the bar, in its own size.
    private func show<V: View>(_ config: Config, _ content: @autoclosure () -> V, _ name: String) async throws -> Int {
        // Colours and settings are shared by all tests, and others change them while this one waits.
        Skin.use(config)
        let height = try await draw(content(), name)
        // Closed, the calendars are let go again.
        #expect(await wait(3) { !CalendarSource.shared.running }, "\(name): still reading after the calendar closed")
        #expect(CalendarSource.shared.stretch == nil)
        return height
    }
    private func draw<V: View>(_ content: V, _ name: String) async throws -> Int {
        Rehearsal.unseen = true
        let host = NSHostingView(rootView: content.font(face(13)).foregroundStyle(ink("on_surface")).padding(14).background(ink("surface")).fixedSize())
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 600, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.appearance = NSAppearance(named: Skin.theme.dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(350))
        #expect(await wait { !CalendarSource.shared.running || CalendarSource.shared.access != .allowed || CalendarSource.shared.stretch != nil })
        try await Task.sleep(for: .milliseconds(150))
        window.setContentSize(host.fittingSize)
        try await Task.sleep(for: .milliseconds(150))
        let height = try save(host, name)
        window.contentView = nil
        window.close()
        return height
    }
    private func month(wide: Bool = false, choosing: Bool = false, on day: Int? = nil) -> CalendarPanel.Month {
        var month = CalendarPanel.Month(wide: wide, choosing: choosing, picked: day.map { Self.at($0) })
        month.clock = { Self.now }
        return month
    }

    @Test func thePanelAsItLooks() async throws {
        let before = Events.provider
        let made = made()
        Events.provider = made
        defer { Events.provider = before }
        // All three only when pictures are wanted: the other tests wait for this one's windows.
        for theme in Self.folder == nil ? ["light"] : ["light", "dark", "eink"] {
            var shown = try config(theme)
            let full = try await show(shown, month(), "full-day-\(theme)")
            let empty = try await show(shown, month(on: 11), "empty-day-\(theme)")
            let holiday = try await show(shown, month(on: 24), "holiday-\(theme)")
            #expect(full == empty && empty == holiday, "the panel jumps from day to day: \(full), \(empty), \(holiday)")
            _ = try await show(shown, month(choosing: true), "which-calendars-\(theme)")
            _ = try await show(shown, PanelCard { month(wide: true) }.frame(width: 440), "control-center-\(theme)")
            made.access = .refused
            let refused = try await show(shown, month(), "permission-refused-\(theme)")
            made.access = .notAsked
            _ = try await show(shown, month(), "permission-not-asked-\(theme)")
            made.access = .allowed
            #expect(refused < full)
            shown = try config(theme, "")
            _ = try await show(shown, month(), "not-switched-on-\(theme)")
            shown = try config(theme, "[calendar]\nevents = false")
            _ = try await show(shown, month(), "switched-off-\(theme)")
        }
        #expect(made.asks == 0, "a look at the calendar asked macOS")
        let few = MadeEvents()
        few.calendars = made.calendars
        few.events = Array(made.events.filter { $0.calendar == "club" }.prefix(2))
        Events.provider = few
        _ = try await show(try config("light"), month(), "few-events-light")
    }
    @Test func theClockAsItLooks() async throws {
        let before = Events.provider
        let made = MadeEvents()
        let start = Date().addingTimeInterval(9 * 60 + 30)
        made.events = [CalendarEvent(id: "1", calendar: "work", title: "Design review of the new engine", start: start, end: start.addingTimeInterval(900))]
        Events.provider = made
        defer { Events.provider = before }
        let keep = Keep([NextMeetingSource.shared])
        #expect(await wait { !NextMeetingSource.shared.events.isEmpty })
        for theme in ["light", "dark", "eink"] {
            let config = try config(theme, "[calendar]\nevents = true\nnext = true")
            Skin.use(config)
            let widget = ClockKind.view(Style(name: "clock", look: Look(config: config, theme: Theme(config: config), vertical: false, thickness: 32)))
            widget.refresh()
            widget.frame = CGRect(x: 8, y: 0, width: widget.length, height: 32)
            #expect(widget.length > 150)
            let back = NSView(frame: CGRect(x: 0, y: 0, width: widget.length + 16, height: 32))
            back.wantsLayer = true
            back.layer?.backgroundColor = Skin.theme.color("surface").cgColor
            back.addSubview(widget)
            _ = try save(back, "clock-\(theme)")
        }
        withExtendedLifetime(keep) {}
    }
}
