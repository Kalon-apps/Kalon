import AppKit

/// Brings another wallpaper from time to time, and one from the right folder when it turns light or dark.
///
/// Only a timer lives in the bar. A short job picks the picture and hands it to macOS, and `Themer` sees it and colours everything.
final class WallpaperTurn {
    private var timer: Timer?, wake: WorkspaceWatch?, job: Child?, file: URL?, wallpapers: Wallpapers?, wasDark: Bool?
    private static let changed = "wallpaper changed"
    /// After a sleep there is a moment to get going.
    static var soonest = 5.0
    private let start: (URL, @escaping () -> Void) -> Child?
    /// Tests see what would be started, and nobody's wallpaper changes.
    init(start: ((URL, @escaping () -> Void) -> Child?)? = nil) {
        self.start =
            start ?? { file, ended in
                Bundle.main.executablePath.flatMap {
                    Child(.init(program: $0, arguments: ["wallpaper", "next", "--config", file.path]), heard: nil) { _ in ended() }
                }
            }
    }
    private var last: Date? {
        get { UserDefaults.standard.object(forKey: Self.changed) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: Self.changed) }
    }

    func use(_ config: Config, _ file: URL) {
        guard !Rehearsal.quiet else { return }
        self.file = file
        let new = Wallpapers(config)
        let isDark = Theme.isDark(config)
        wallpapers = new
        if let wasDark, wasDark != isDark, new.misplaced(ThemeJob.wallpaper, isDark: isDark) { next() }
        wasDark = isDark
        arm()
    }
    /// Also what the "Next wallpaper" action does.
    func next() {
        guard let file, job == nil else { return }
        if wallpapers?.seconds != nil { last = Date() }
        job = start(file) { [weak self] in self?.job = nil }
        arm()
    }

    private func arm() {
        timer?.invalidate()
        guard let seconds = wallpapers?.seconds else {
            (timer, wake, last) = (nil, nil, nil)
            return
        }
        if last == nil { last = Date() }
        if wake == nil { wake = WorkspaceWatch(NSWorkspace.didWakeNotification) { [weak self] _ in self?.arm() } }
        let timer = Timer(timeInterval: Self.wait(seconds, since: last), repeats: false) { [weak self] _ in self?.next() }
        timer.tolerance = min(60, seconds / 20)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    /// Counted from the last change, so a bar that starts again does not begin anew.
    static func wait(_ seconds: Double, since last: Date?, now: Date = Date()) -> Double {
        guard let last, last <= now else { return seconds }
        return max(soonest, seconds - now.timeIntervalSince(last))
    }
}
