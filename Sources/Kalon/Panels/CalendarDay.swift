import SwiftUI

/// Under the month: what is on the chosen day, or which calendars show.
struct DayList: View {
    let days: EventDays, day: Date, now: Date
    var body: some View {
        let items = days.on(day)
        let marks = days.calendar.isDate(day, inSameDayAs: now) ? days.marks(now) : [:]
        let meetings = items.filter { !$0.holiday }
        VStack(alignment: .leading, spacing: 2) {
            // Named right under the date, and it stays there while the rest scrolls.
            ForEach(items.filter(\.holiday)) { holiday($0) }
            list(meetings, marks)
        }
    }
    private func list(_ meetings: [DayEvent], _ marks: [String: String]) -> some View {
        ScrollViewReader { reader in
            Scroller {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(meetings) { item in row(item, mark: marks[item.id]).id(item.id) }
                    if meetings.isEmpty {
                        Text("Nothing planned").font(face(12)).foregroundStyle(ink("on_surface_variant")).frame(maxWidth: .infinity).padding(.top, 18)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            // What is going on, or comes next, is in sight when the day opens.
            // One before it stays, so it is plain that there is something above.
            .onAppear {
                if let first = meetings.firstIndex(where: { marks[$0.id] != nil }), first > 2 { reader.scrollTo(meetings[first - 1].id, anchor: .top) }
            }
        }
    }
    private func holiday(_ item: DayEvent) -> some View {
        HStack(spacing: 8) {
            Symbol(name: "flag.fill", size: 10).frame(width: 12).foregroundStyle(ink("primary"))
            Text(verbatim: item.title).font(face(12, .medium)).lineLimit(2)
        }.padding(.vertical, 4)
    }
    private func row(_ item: DayEvent, mark: String?) -> some View {
        let past = days.calendar.isDate(day, inSameDayAs: now) && !item.event.allDay && item.event.end <= now
        let place = calmText(item.event.place, most: 80)
        // An address is what the button is for.
        let detail = [days.when(item, on: day), place.hasPrefix("http") ? "" : place].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: 8) {
            Button {
                Events.show(item.event)
            } label: {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5).fill(CalendarPanel.tint(item.color)).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: item.title).font(face(12, mark == nil ? .regular : .semibold)).lineLimit(2)
                        HStack(spacing: 5) {
                            if let mark {
                                Text(mark).font(face(9, .bold)).foregroundStyle(ink(mark == "now" ? "on_primary" : "primary")).padding(.horizontal, 4)
                                    .padding(.vertical, 1).background(ink(mark == "now" ? "primary" : "primary/0.16"), in: Capsule())
                            }
                            Text(verbatim: detail).font(face(11)).foregroundStyle(ink("on_surface_variant")).monospacedDigit().lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }.fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
            }.buttonStyle(.plain).opacity(past ? 0.55 : 1).help(item.title).accessibilityHint("Opens it in the calendar app")
            if let link = item.link, !past {
                Button {
                    Events.join(link)
                } label: {
                    Text("Join").font(face(11, .semibold)).padding(.horizontal, 9).frame(height: 22).foregroundStyle(ink("on_primary"))
                        .background(ink("primary"), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(Pressed()).help("Join with \(link.service)").accessibilityLabel("Join \(item.title) with \(link.service)")
            }
        }.padding(.vertical, 4)
    }
}

/// Which calendars show, by account.
struct CalendarChoosing: View {
    let calendars: [CalendarInfo], holidays: Bool, leftOut: Set<String>, turn: (String) -> Void
    var body: some View {
        let shown = calendars.filter { holidays || !$0.holidays }.sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        Scroller {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { place, info in
                    if place == 0 || shown[place - 1].account != info.account {
                        Text(verbatim: info.account).font(face(10, .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.top, place == 0 ? 0 : 6)
                    }
                    let on = !leftOut.contains(info.id)
                    Button {
                        turn(info.id)
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(CalendarPanel.tint(info.color)).frame(width: 8, height: 8)
                            Text(verbatim: info.title).font(face(12)).lineLimit(1)
                            Spacer(minLength: 0)
                            Symbol(name: on ? "checkmark.circle.fill" : "circle", size: 13).foregroundStyle(ink(on ? "primary" : "on_surface_variant"))
                        }.frame(height: 24).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(info.title).accessibilityValue(on ? "Shown" : "Left out")
                }
                if holidays, !calendars.contains(where: \.holidays) {
                    Text("For holidays: in Calendar, choose File, New Holiday Calendar.").font(face(11)).foregroundStyle(ink("on_surface_variant"))
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
