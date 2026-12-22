import AppKit

/// `dbar theme`: a short job that works out the wallpaper's colours and gives them to the chosen apps, then ends.
/// The bar starts it when something about the colours changed, so none of this stays in memory.
enum ThemeJob {
    static func isNeeded(_ config: Config) -> Bool {
        makesOwn(config) || !chosen(config).isEmpty || !config.str("theme", "command").isEmpty || !AppThemes.active.isEmpty
    }
    /// Whether dbar itself reads the wallpaper, because no other tool does.
    static func makesOwn(_ config: Config) -> Bool { ["wallpaper", ""].contains(config.str("theme", "source")) && config.str("theme", "colors").isEmpty }
    private static func chosen(_ config: Config) -> [String] { (config.root.get(["theme", "apps"]) as? [Any] ?? []).compactMap { $0 as? String } }
    static var wallpaper: URL? { (NSScreen.screens.first ?? NSScreen.main).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) } }

    /// Prints one line for each problem.
    static func main(_ file: URL, wallpaper given: String?) -> Never {
        // Two at once would trip over each other, so the second waits.
        let folder = HomeFolder.cache
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = Darwin.open(folder.appendingPathComponent("theme.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        alarm(60)
        flock(lock, LOCK_EX)
        guard let config = try? Config(file: SettingsFile(file)) else {
            print("The settings file has a mistake.")
            exit(1)
        }
        var problems: [String] = []
        if makesOwn(config) {
            let style = WallpaperColors.Style(rawValue: config.str("theme", "style")) ?? .soft
            if let picture = given.map({ URL(fileURLWithPath: $0) }) ?? wallpaper, let data = WallpaperColors.palette(of: picture, style) {
                if data != (try? Data(contentsOf: WallpaperColors.file)) { try? data.write(to: WallpaperColors.file, options: .atomic) }
            } else {
                problems.append("The wallpaper could not be read.")
            }
        }
        let colors = Theme.file(config)
        if let data = try? Data(contentsOf: colors), let sides = Palette.read(data), let dark = sides["dark"] as? [String: String],
            let light = sides["light"] as? [String: String]
        {
            let isDark = Theme.isDark(config)
            problems += AppThemes(all: AppTheme.all(config.dir), template: Template(dark: dark, light: light, isDark: isDark)).apply(chosen(config))
            let command = config.str("theme", "command")
            let mark = folder.appendingPathComponent("theme-command")
            let now = Data((command + (isDark ? "1" : "0")).utf8) + data
            if !command.isEmpty, now != (try? Data(contentsOf: mark)) {
                try? now.write(to: mark, options: .atomic)
                AppThemes.start("/bin/sh", ["-c", command, "dbar", colors.path, isDark ? "dark" : "light"])
            }
        } else if !chosen(config).isEmpty {
            problems.append("There are no colours to give to your apps yet.")
        }
        problems.forEach { print($0) }
        exit(problems.isEmpty ? 0 : 1)
    }
}
