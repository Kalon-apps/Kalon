/// Something about the Mac that is either on or off, and stays that way until someone turns it off.
/// The control center has a button for each, and the bar an icon while one is on.
struct Mode {
    let id: String, title: String, icon: String, action: String, source: Source
    let on: () -> Bool

    static let all = [
        Mode(id: "quiet", title: "Do not disturb", icon: "bell.slash.fill", action: "notifications.quiet", source: NoteSource.shared) {
            NoteSource.shared.quiet
        },
        Mode(id: "awake", title: "Keep awake", icon: "cup.and.saucer.fill", action: "awake.toggle", source: AwakeSource.shared) { AwakeSource.shared.on },
        Mode(id: "lid", title: "Lid closed", icon: "laptopcomputer", action: "lid.toggle", source: LidSource.shared) { LidSource.shared.on },
        Mode(id: "night_light", title: "Night Shift", icon: "moon.fill", action: "night_light.toggle", source: ScreenSource.shared) {
            ScreenSource.shared.warm ?? false
        },
        Mode(id: "dark_mode", title: "Dark mode", icon: "circle.lefthalf.filled", action: "dark_mode.toggle", source: ScreenSource.shared) {
            ScreenSource.shared.dark
        },
    ]
    static func find(_ id: String) -> Mode? { all.first { $0.id == id } }
}
