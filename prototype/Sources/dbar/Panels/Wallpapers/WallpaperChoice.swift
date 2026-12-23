import Foundation

/// The pictures and the one being looked at. Favourites come first. That order stays while the picker is open,
/// so nothing jumps away at the moment it gets a star.
struct WallpaperChoice {
    let pictures: [URL]
    private(set) var index: Int
    /// Names of files, as in the settings.
    private(set) var starred: Set<String>
    private let now: Int?

    init(_ pictures: [URL], favorites: [String], now: URL?) {
        self.pictures = Wallpapers.favoritesFirst(pictures, favorites)
        starred = Set(favorites).intersection(pictures.map(\.lastPathComponent))
        self.now = Wallpapers.place(of: now, in: self.pictures)
        index = self.now ?? 0
    }
    var chosen: URL? { pictures.indices.contains(index) ? pictures[index] : nil }
    /// Whether the chosen one is on the desktop already.
    var isNow: Bool { index == now }
    var isStarred: Bool { chosen.map { starred.contains($0.lastPathComponent) } ?? false }

    mutating func go(to place: Int) { index = max(0, min(pictures.count - 1, place)) }
    mutating func star() { if let name = chosen?.lastPathComponent, starred.remove(name) == nil { starred.insert(name) } }
}

/// What a person can ask of the picker.
enum PickerOrder: Equatable {
    case step(Int)
    case go(Int)
    case first, last, use, star, leave

    init?(key: UInt16, letter: String?) {
        switch (key, letter) {
        case (123, _), (126, _), (_, "h"), (_, "k"): self = .step(-1)  // left, up
        case (124, _), (125, _), (_, "l"), (_, "j"): self = .step(1)  // right, down
        case (36, _), (76, _): self = .use  // Return, Enter
        case (53, _), (_, "q"): self = .leave  // Escape
        case (115, _): self = .first  // Home
        case (119, _): self = .last  // End
        case (_, "s"), (_, "f"): self = .star
        default: return nil
        }
    }
}
