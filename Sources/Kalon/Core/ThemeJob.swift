import AppKit

/// `kalon theme`: a short job that works out the wallpaper's colours and gives them to the chosen apps, then ends.
/// The bar starts it when something about the colours changed, so none of this stays in memory.
enum ThemeJob {
    static func isNeeded(_ config: Config) -> Bool {
        makesOwn(config) || !chosen(config).isEmpty || !config.str("theme", "command").isEmpty || !AppThemes.active.isEmpty
    }
    /// Whether the wallpaper has to be read, and not a palette or a file that something else writes.
    static func makesOwn(_ config: Config) -> Bool { ["wallpaper", ""].contains(config.str("theme", "source")) && config.str("theme", "colors").isEmpty }
    private static func chosen(_ config: Config) -> [String] { (config.root.get(["theme", "apps"]) as? [Any] ?? []).compactMap { $0 as? String } }
    static var wallpaper: URL? { (NSScreen.screens.first ?? NSScreen.main).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) } }

    /// The bar sees it change and takes its colours from it. `filling`: over the whole screen, whatever the last one did.
    static func use(wallpaper picture: URL, filling: Bool = false) throws {
        guard CGImageSourceCreateWithURL(picture as CFURL, nil).map({ CGImageSourceGetCount($0) > 0 }) == true else {
            throw Template.Problem(what: "“\(picture.lastPathComponent)” is not a picture.")
        }
        for screen in NSScreen.screens {
            var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if filling {
                options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
                options[.imageScaling] = NSImageScaling.scaleProportionallyUpOrDown.rawValue
                options[.allowClipping] = true
            }
            try NSWorkspace.shared.setDesktopImageURL(picture, for: screen, options: options)
        }
    }

    static func useNextWallpaper(_ file: URL) throws {
        let config = try Config(file: SettingsFile(file))
        guard let next = Wallpapers(config).next(after: wallpaper, isDark: Theme.isDark(config)) else {
            throw Template.Problem(what: "There is no other picture in the wallpaper folder.")
        }
        try use(wallpaper: next)
    }

    /// The palette this picture gives, mixed the way the person chose for it.
    static func colors(of picture: URL, _ config: Config) -> Data? {
        WallpaperColors.palette(of: picture, WallpaperColors.Style(rawValue: ColorMix(config: config).style(picture)) ?? .soft)
    }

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
            let picture = given.map { URL(fileURLWithPath: $0) } ?? wallpaper
            if let data = picture.flatMap({ Self.colors(of: $0, config) }) {
                if data != (try? Data(contentsOf: WallpaperColors.file)) { try? data.write(to: WallpaperColors.file, options: .atomic) }
            } else {
                problems.append("The wallpaper could not be read.")
            }
        }
        let colors = Theme.file(config)
        if let data = try? Data(contentsOf: colors), let template = Template(config) {
            let isDark = template.isDark
            problems += AppThemes.run(chosen(config), own: config.dir, shipped: Shelf.folder.appendingPathComponent("themes"), template: template)
            let command = config.str("theme", "command")
            let mark = folder.appendingPathComponent("theme-command")
            let now = Data((command + (isDark ? "1" : "0") + (config.flag("theme", "eink") ? "e" : "")).utf8) + data
            if !command.isEmpty, now != (try? Data(contentsOf: mark)) {
                try? now.write(to: mark, options: .atomic)
                AppThemes.start("/bin/sh", ["-c", command, "kalon", colors.path, isDark ? "dark" : "light"])
            }
        } else if !chosen(config).isEmpty {
            problems.append("There are no colours to give to your apps yet.")
        }
        problems.forEach { print($0) }
        exit(problems.isEmpty ? 0 : 1)
    }
}
