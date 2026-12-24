import Foundation

enum ClockKind: WidgetKind {
    static let name = "clock", needs: [Source] = [ClockSource.shared], clicks = ["click": "panel.calendar"]
    /// Asked at every change of every source, so it looks at the two switches only.
    static func needs(_: String, _ config: Config) -> [Source] {
        config.flag("calendar", "next") && config.flag("calendar", "events") ? needs + [NextMeetingSource.shared] : needs
    }

    static func content(_ style: Style) -> WidgetContent? {
        let now = DateFormatter()
        if let zone = style.option("timezone", "") as String?, let found = TimeZone(identifier: zone) { now.timeZone = found }
        func show(_ format: String) -> String {
            now.dateFormat = format
            return now.string(from: Date())
        }
        if style.vertical { return WidgetContent(text: show(style.option("vertical_format", "HH\nmm"))) }
        let parts = style.option("format", "EEE d MMM|HH:mm").components(separatedBy: "|")  // the part before | is quieter
        var content =
            parts.count > 1 ? WidgetContent(text: show(parts[1]), detail: show(parts[0]), detailFirst: true) : WidgetContent(text: show(parts[0]))
        if let (words, full) = meeting(style.config) {
            content.text += " · " + words
            // Read aloud in place of the text, so it says the time too, and the title in full.
            content.hint = [content.detail, content.text.replacingOccurrences(of: words, with: full)].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return content
    }
    /// The meeting that is about to start. A bar on the side has no room for it.
    private static func meeting(_ config: Config) -> (words: String, full: String)? {
        let settings = CalendarSettings(config), source = NextMeetingSource.shared
        guard settings.next else { return nil }
        source.look()
        let now = Date()
        return NextMeeting.of(source.events, source.calendars, leftOut: settings.leftOut, now: now, lead: settings.lead).map {
            ($0.words(now, length: settings.length), $0.words(now, length: 200))
        }
    }
}
