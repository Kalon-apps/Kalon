import SwiftUI

struct CalendarPanel: View {
    @State private var offset = 0
    var body: some View {
        let cal = Calendar.current, first = cal.date(byAdding: .month, value: offset, to: cal.dateInterval(of: .month, for: Date())!.start)!
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0 - lead, to: first)! }
        let symbols = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(first.formatted(.dateTime.month(.wide).year())).font(face(15, .semibold))
                    Text("Today is " + Date().formatted(.dateTime.weekday(.wide).day().month())).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                }
                Spacer()
                ForEach([("chevron.left", -1), ("circle.fill", 0), ("chevron.right", 1)], id: \.1) { i in
                    Button { offset = i.1 == 0 ? 0 : offset + i.1 } label: { Symbol(name: i.0, size: i.1 == 0 ? 6 : 12).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow { ForEach(Array(symbols.enumerated()), id: \.offset) { Text($1).font(face(11, .medium)).foregroundStyle(ink("on_surface_variant")).frame(height: 20) } }
                ForEach(0..<6, id: \.self) { week in GridRow { ForEach(days[week * 7..<week * 7 + 7], id: \.self) { d in
                    let today = cal.isDateInToday(d), inside = cal.isDate(d, equalTo: first, toGranularity: .month)
                    Text("\(cal.component(.day, from: d))").monospacedDigit().fontWeight(today ? .bold : .regular).frame(width: 32, height: 28)
                        .foregroundStyle(today ? ink("on_primary") : ink("on_surface").opacity(inside ? 1 : 0.3)).background(today ? ink("primary") : .clear, in: RoundedRectangle(cornerRadius: 8))
                } } }
            }
        }
    }
}
