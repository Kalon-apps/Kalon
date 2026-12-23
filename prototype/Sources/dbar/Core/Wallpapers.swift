import Foundation

/// Which wallpaper comes next, from the settings: the folders, the order and how often.
struct Wallpapers {
    /// nil leaves the wallpaper alone.
    let seconds: Double?
    private let light: URL, dark: URL, random: Bool

    init(_ config: Config) {
        func folder(_ key: String) -> URL {
            let own = config.str("wallpaper", key)
            return HomeFolder.full(own.isEmpty ? config.str("wallpaper", "folder") : own)
        }
        (light, dark) = (folder("light_folder"), folder("dark_folder"))
        random = config.str("wallpaper", "order") != "by name"
        seconds = Self.seconds(config.str("wallpaper", "change"))
    }
    /// "30 minutes", "1 hour", "1 day".
    private static func seconds(_ words: String) -> Double? {
        let parts = words.split(separator: " ")
        guard parts.count == 2, let count = Double(parts[0]) else { return nil }
        return count * (parts[1].hasPrefix("day") ? 86400 : parts[1].hasPrefix("hour") ? 3600 : 60)
    }

    private static let kinds = ["jpg", "jpeg", "png", "heic", "avif", "webp", "tiff"]
    static func pictures(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { kinds.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    static func favoritesFirst(_ pictures: [URL], _ favorites: [String]) -> [URL] {
        pictures.filter { favorites.contains($0.lastPathComponent) } + pictures.filter { !favorites.contains($0.lastPathComponent) }
    }

    /// The folder for the time of day, light or dark.
    func folder(isDark: Bool) -> URL { isDark ? dark : light }
    static func place(of picture: URL?, in pictures: [URL]) -> Int? {
        pictures.firstIndex { $0.standardizedFileURL.path == picture?.standardizedFileURL.path }
    }

    func next(after now: URL?, isDark: Bool) -> URL? {
        let all = Self.pictures(in: folder(isDark: isDark))
        let place = Self.place(of: now, in: all)
        guard !random else { return all.indices.filter { $0 != place }.randomElement().map { all[$0] } }
        let next = place.map { ($0 + 1) % all.count } ?? 0
        return all.isEmpty || next == place ? nil : all[next]
    }
    /// Whether light or dark has a folder of its own, and this picture is not from it.
    func misplaced(_ now: URL?, isDark: Bool) -> Bool {
        light.standardizedFileURL != dark.standardizedFileURL
            && now?.deletingLastPathComponent().standardizedFileURL.path != folder(isDark: isDark).standardizedFileURL.path
    }
}
