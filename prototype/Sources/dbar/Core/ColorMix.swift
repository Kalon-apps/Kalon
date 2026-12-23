import Foundation

/// Which way the wallpaper's colours are mixed: one of dbar's own, or one that the person's wallpaper tool knows.
/// A wallpaper can have a way of its own; the others use the general one.
struct ColorMix {
    let config: Config

    /// The person's tool makes the colours, not dbar.
    var usesTool: Bool { !config.str("theme", "colors").isEmpty }
    var names: [String] {
        usesTool ? (config.root.get(["wallpaper", "styles"]) as? [Any] ?? []).compactMap { $0 as? String } : WallpaperColors.Style.allCases.map(\.rawValue)
    }
    /// Where the tool looks up which way to go.
    var file: URL? { usesTool && !config.str("wallpaper", "style_file").isEmpty ? HomeFolder.full(config.str("wallpaper", "style_file")) : nil }

    /// The setting that holds the general way.
    var place: (table: String, key: String) { usesTool ? ("wallpaper", "style") : ("theme", "style") }
    var general: String { known(config.str(place.table, place.key)) ?? names.first ?? "" }
    func own(_ picture: URL?) -> String? { picture.flatMap { known(config.root.get(["wallpaper", "own_styles", $0.lastPathComponent]) as? String) } }
    func style(_ picture: URL?) -> String { own(picture) ?? general }
    private func known(_ name: String?) -> String? { name.flatMap { names.contains($0) ? $0 : nil } }

    /// Before the tool runs, so that it also stays that way when the tool is started by something else.
    func tellTool(_ style: String) throws { if let file, !style.isEmpty { try SettingsFile(file).edit { _ in style + "\n" } } }
    static func title(_ name: String) -> String {
        let words = name.replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
