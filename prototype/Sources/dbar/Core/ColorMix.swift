import Foundation

/// Which way the wallpaper's colours are mixed. A wallpaper can have a way of its own; the others use the general one.
struct ColorMix {
    let config: Config

    /// None when the colours come from a file that something else writes.
    var names: [String] { config.str("theme", "colors").isEmpty ? WallpaperColors.Style.allCases.map(\.rawValue) : [] }
    var general: String { known(config.str("theme", "style")) ?? names.first ?? "" }
    func own(_ picture: URL?) -> String? { picture.flatMap { known(config.root.get(["wallpaper", "own_styles", $0.lastPathComponent]) as? String) } }
    func style(_ picture: URL?) -> String { own(picture) ?? general }
    private func known(_ name: String?) -> String? { name.flatMap { names.contains($0) ? $0 : nil } }
}
