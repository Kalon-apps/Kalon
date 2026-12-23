import SwiftUI

/// One month at a time.
enum CalendarPanel: PanelKind {
    static let name = "calendar", width: CGFloat? = nil
    static func view(_: PanelRequest) -> some View { Month() }

    struct Month: View {
        /// Uses all the room there is.
        var wide = false
        @State private var offset = 0
        private let calendar = Calendar.current
        private var first: Date { calendar.date(byAdding: .month, value: offset, to: calendar.dateInterval(of: .month, for: Date())!.start)! }
        private var days: [Date] {
            let before = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
            return (0..<42).map { calendar.date(byAdding: .day, value: $0 - before, to: first)! }
        }
        private var weekdays: [String] { (0..<7).map { calendar.veryShortStandaloneWeekdaySymbols[($0 + calendar.firstWeekday - 1) % 7] } }

        var body: some View {
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(first.formatted(.dateTime.month(.wide).year())).font(face(15, .semibold))
                        Text("Today is " + Date().formatted(.dateTime.weekday(.wide).day().month())).font(face(11)).foregroundStyle(ink("on_surface_variant"))
                    }
                    Spacer()
                    step("chevron.left", 12, "Previous month") { offset -= 1 }
                    step("circle.fill", 6, "This month") { offset = 0 }
                    step("chevron.right", 12, "Next month") { offset += 1 }
                }
                Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                    GridRow {
                        ForEach(Array(weekdays.enumerated()), id: \.offset) {
                            Text($1).font(face(11, .medium)).foregroundStyle(ink("on_surface_variant")).frame(maxWidth: wide ? .infinity : nil).frame(height: 20)
                        }
                    }
                    ForEach(0..<6, id: \.self) { week in GridRow { ForEach(days[week * 7..<week * 7 + 7], id: \.self, content: day) } }
                }
            }
        }
        private func day(_ day: Date) -> some View {
            let today = calendar.isDateInToday(day)
            let inside = calendar.isDate(day, equalTo: first, toGranularity: .month)
            return Text("\(calendar.component(.day, from: day))").monospacedDigit().fontWeight(today ? .bold : .regular)
                .frame(minWidth: 32, maxWidth: wide ? .infinity : 32, minHeight: wide ? 34 : 28)
                .foregroundStyle(today ? ink("on_primary") : ink("on_surface").opacity(inside ? 1 : 0.3))
                .background(today ? ink("primary") : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        private func step(_ icon: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
            Button(action: action) { Symbol(name: icon, size: size).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain)
                .accessibilityLabel(label)
        }
    }
}
