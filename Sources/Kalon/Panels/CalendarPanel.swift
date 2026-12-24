import SwiftUI

/// One month at a time, and what is on a day of it.
enum CalendarPanel: PanelKind {
    static let name = "calendar", width: CGFloat? = nil
    /// "panel.calendar.choose" opens it on the list of calendars.
    static func view(_ request: PanelRequest) -> some View { Month(choosing: request.page == "choose") }

    /// The colour of a calendar. Ink on paper has no colours.
    static func tint(_ hex: String) -> Color {
        Skin.config.flag("theme", "eink") ? ink("on_surface") : Color(nsColor: Theme.hex(hex) ?? .gray)
    }

    struct Month: View {
        /// Uses all the room there is.
        var wide = false
        @State var choosing = false
        @State private var offset = 0
        @State var picked: Date?
        @State private var settings = CalendarSettings(Skin.config)
        @State private var sorted = Sorted()
        @ObservedObject private var source = CalendarSource.shared
        private let calendar = Calendar.current
        /// Tests and pictures have their own day.
        var clock: () -> Date = Date.init
        /// How long the panel is at least, when there is something under the month.
        private static let narrow: CGFloat = 280

        /// Sorting the events of a month is done once, not at every look.
        private final class Sorted {
            var key: (CalendarSource.Stretch, CalendarSettings)?, days: EventDays?
        }
        private var today: Date { clock() }
        private var first: Date { calendar.date(byAdding: .month, value: offset, to: calendar.dateInterval(of: .month, for: today)!.start)! }
        private var days: [Date] {
            let before = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
            return (0..<42).map { calendar.date(byAdding: .day, value: $0 - before, to: first)! }
        }
        private var weekdays: [String] { (0..<7).map { calendar.veryShortStandaloneWeekdaySymbols[($0 + calendar.firstWeekday - 1) % 7] } }
        private var chosen: Date { picked ?? (offset == 0 ? calendar.startOfDay(for: today) : first) }
        /// Known at once, so the panel does not show a question for a moment while the calendars are still being opened.
        private var access: EventAccess { source.access ?? Events.provider.access }
        private var allowed: Bool { settings.on && access == .allowed }
        /// Nothing under the month once the person has switched events off.
        private var more: Bool { settings.on || !settings.refused }

        private var events: EventDays? {
            guard allowed, let stretch = source.stretch else { return nil }
            if let key = sorted.key, key.0 == stretch, key.1 == settings { return sorted.days }
            let count = calendar.dateComponents([.day], from: stretch.from, to: stretch.to).day ?? 42
            sorted.days = EventDays(
                stretch.events, stretch.calendars, leftOut: settings.leftOut, holidays: settings.holidays, from: stretch.from, count: count, calendar: calendar)
            sorted.key = (stretch, settings)
            return sorted.days
        }

        var body: some View {
            let days = days
            let events = events
            return VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(first.formatted(.dateTime.month(.wide).year())).font(face(15, .semibold))
                        Text("Today is " + today.formatted(.dateTime.weekday(.wide).day().month())).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                    }
                    Spacer()
                    step("chevron.left", 12, "Previous month") { turn(to: offset - 1) }
                    step("circle.fill", 6, "This month") { turn(to: 0) }
                    step("chevron.right", 12, "Next month") { turn(to: offset + 1) }
                }
                Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                    GridRow {
                        ForEach(Array(weekdays.enumerated()), id: \.offset) {
                            Text($1).font(face(11, .medium)).foregroundStyle(ink("on_surface_variant")).frame(maxWidth: wide || more ? .infinity : nil).frame(
                                height: 20)
                        }
                    }
                    ForEach(0..<6, id: \.self) { week in GridRow { ForEach(days[week * 7..<week * 7 + 7], id: \.self) { day($0, events) } } }
                }
                if more {
                    Rectangle().fill(ink("outline_variant")).frame(height: 1)
                    under(events)
                }
            }
            .frame(width: wide || !more ? nil : Self.narrow)
            .background { if settings.on { Live([source]) { Color.clear } } }
            .onChange(of: settings.on, initial: true) { load() }
            .onChange(of: offset) { load() }
        }
        private func load() {
            guard settings.on, let from = days.first, let last = days.last, let to = calendar.date(byAdding: .day, value: 1, to: last) else { return }
            source.show(from: from, to: to)
        }
        private func turn(to month: Int) {
            offset = month
            picked = nil
        }

        @ViewBuilder private func under(_ events: EventDays?) -> some View {
            if !settings.on {
                offer("Your meetings and holidays can show here.", "Show my events") { showEvents() }
            } else if access == .notAsked {
                offer("macOS has not let Kalon read your calendars yet.", "Show my events") { showEvents() }
            } else if access == .refused {
                offer("Kalon may not read your calendars.", "Open System Settings…") { Actions.perform("calendar.access") }
            } else {
                // Always this tall, so the panel stays still from day to day.
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(choosing ? "Calendars" : chosen.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(face(12, .semibold))
                        Spacer()
                        step(choosing ? "xmark" : "line.3.horizontal.decrease", 11, choosing ? "Back to the day" : "Which calendars show") { choosing.toggle() }
                    }
                    if choosing {
                        CalendarChoosing(calendars: source.stretch?.calendars ?? [], holidays: settings.holidays, leftOut: settings.leftOut, turn: leaveOut)
                    } else if let events {
                        TimelineView(.everyMinute) { _ in DayList(days: events, day: chosen, now: clock()).id(chosen) }
                    } else {
                        Spacer()
                    }
                }.frame(height: wide ? 240 : 196, alignment: .top)
            }
        }
        private func offer(_ words: String, _ button: String, _ press: @escaping () -> Void) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(words).font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                LinkRow(button, icon: "calendar.badge.clock", press)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        private func showEvents() {
            if !settings.on {
                settings.on = true
                Bridges.current.calendar(.on)
            }
            source.ask()
        }
        private func leaveOut(_ id: String) {
            if settings.leftOut.remove(id) == nil { settings.leftOut.insert(id) }
            Bridges.current.calendar(.leftOut(settings.leftOut.sorted()))
        }

        @ViewBuilder private func day(_ day: Date, _ events: EventDays?) -> some View {
            let isToday = calendar.isDate(day, inSameDayAs: today)
            let inside = calendar.isDate(day, equalTo: first, toGranularity: .month)
            let holiday = events?.holiday(day)
            let dots = events?.dots(day) ?? []
            let selected = events != nil && calendar.isDate(day, inSameDayAs: chosen)
            let cell = Text("\(calendar.component(.day, from: day))").monospacedDigit().fontWeight(isToday || holiday != nil ? .bold : .regular)
                .frame(minWidth: 32, maxWidth: wide || more ? .infinity : 32, minHeight: wide ? 34 : allowed ? 30 : 28)
                .foregroundStyle(isToday ? ink("on_primary") : ink(holiday != nil ? "primary" : "on_surface").opacity(inside ? 1 : 0.3))
                .background(isToday ? ink("primary") : selected ? ink("on_surface/0.12") : .clear, in: RoundedRectangle(cornerRadius: 8))
                // A ring says holiday also where there are no colours.
                .overlay {
                    if holiday != nil {
                        // Around today's filled box, so it shows there too.
                        RoundedRectangle(cornerRadius: isToday ? 10 : 8).strokeBorder(ink("primary").opacity(inside ? 0.8 : 0.3), lineWidth: 1.2)
                            .padding(isToday ? -2 : 0)
                    }
                }
                .overlay(alignment: .bottom) {
                    if !dots.isEmpty {
                        HStack(spacing: 2) { ForEach(dots, id: \.self) { Circle().fill(CalendarPanel.tint($0)).frame(width: 4, height: 4) } }
                            // On today's filled box they get ground of their own.
                            .padding(.horizontal, 2).padding(.vertical, 1).background(isToday ? ink("surface") : .clear, in: Capsule()).padding(.bottom, 1)
                            .opacity(inside ? 1 : 0.4)
                    }
                }
            if events != nil {
                Button {
                    picked = calendar.startOfDay(for: day)
                    choosing = false
                } label: {
                    cell.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(
                        [day.formatted(.dateTime.day().month(.wide)), holiday ?? "", dots.isEmpty ? "" : "has events"].filter { !$0.isEmpty }.joined(
                            separator: ", "))
                    .accessibilityAddTraits(selected ? .isSelected : [])
            } else {
                cell
            }
        }
        private func step(_ icon: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
            Button(action: action) { Symbol(name: icon, size: size).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain)
                .accessibilityLabel(label).help(label)
        }
    }
}
