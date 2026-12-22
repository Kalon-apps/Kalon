import Foundation

enum ClockKind: WidgetKind {
    static let name = "clock", needs: [Source] = [ClockSource.shared], clicks = ["click": "panel.calendar"]

    static func content(_ style: Style) -> WidgetContent? {
        let now = DateFormatter()
        if let zone = style.option("timezone", "") as String?, let found = TimeZone(identifier: zone) { now.timeZone = found }
        func show(_ format: String) -> String {
            now.dateFormat = format
            return now.string(from: Date())
        }
        if style.vertical { return WidgetContent(text: show(style.option("vertical_format", "HH\nmm"))) }
        let parts = style.option("format", "EEE d MMM|HH:mm").components(separatedBy: "|")  // the part before | is quieter
        return parts.count > 1 ? WidgetContent(text: show(parts[1]), detail: show(parts[0]), detailFirst: true) : WidgetContent(text: show(parts[0]))
    }
}
