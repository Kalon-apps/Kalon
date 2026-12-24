import Foundation

/// What the person chose in [calendar].
struct CalendarSettings: Equatable {
    var on: Bool, holidays: Bool, leftOut: Set<String>, next: Bool, lead: Int, length: Int
    /// Hours to 24 or with am and pm, as the clock in the bar shows them. Nil, if it shows none: then as the Mac does.
    let hours: Locale.HourCycle?
    /// Off because the person said so, and not only because nobody has said anything yet.
    let refused: Bool
    init(_ config: Config) {
        on = config.flag("calendar", "events")
        holidays = config.flag("calendar", "holidays")
        leftOut = Set((config.root.get(["calendar", "left_out"]) as? [Any] ?? []).compactMap { $0 as? String })
        next = on && config.flag("calendar", "next")
        lead = Int(config.num("calendar", "lead"))
        length = Int(config.num("calendar", "title_length"))
        let clock = (config.style("clock", "format") as? String ?? "").replacing(#/'[^']*'/#, with: "")
        hours = clock.contains(where: "Hk".contains) ? .zeroToTwentyThree : clock.contains(where: "hK".contains) ? .oneToTwelve : nil
        refused = config.user.get(["calendar", "events"]) as? Bool == false
    }
}

/// What the calendar panel may change in the person's file.
enum CalendarChange: Codable, Equatable {
    case on
    /// macOS has been asked and has its answer.
    case answered
    case leftOut([String])
}
