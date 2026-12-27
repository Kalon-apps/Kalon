import AppKit

/// Which picture an app's icon has for which status. macOS tells nobody when the picture of an icon changes, but the menu of such an icon often begins
/// with the status as a word, such as "Busy", and that can be read without copying the screen.
///
/// Nothing in here knows an app or a word. It is learned from the copies the bar makes anyway, and believed only once two words had two different
/// pictures: a first row such as "Open" says nothing about a green dot.
final class StatusWords {
    /// So many words of one icon are kept. A clock or a song in the first row never comes to an end, so after as many new ones in a row it is given up,
    /// and after half of that when they all have the same picture.
    static let most = 8
    private struct Known { var looks: [(word: String, look: Look)] = [], new = 0, changes = 0 }
    private var known: [String: Known] = [:], hopeless: Set<String> = [], doubted: Set<String> = []

    func isHopeless(_ icon: MenuBarIcon) -> Bool { hopeless.contains(icon.edition) }
    func knows(_ icon: MenuBarIcon) -> Bool { !isHopeless(icon) && !of(icon).looks.isEmpty }
    /// Whether the word decides about the picture, as far as anyone can tell.
    func decides(_ icon: MenuBarIcon) -> Bool {
        guard !isHopeless(icon), let first = of(icon).looks.first else { return false }
        return of(icon).looks.contains { !$0.look.isLike(first.look) }
    }
    func has(_ word: String, _ icon: MenuBarIcon) -> Bool { of(icon).looks.contains { $0.word == Self.short(word) } }

    /// The icon says this for the first time as far as anyone knows. `false` when it does so again and again.
    func isNew(_ icon: MenuBarIcon) -> Bool {
        var now = of(icon)
        now.new += 1
        known[icon.edition] = now
        if now.new >= Self.most || now.new >= Self.most / 2 && !decides(icon) { giveUp(icon) }
        return !isHopeless(icon)
    }
    /// The saved copy of this icon was made while its menu began with this word. A later copy counts more than an older one. When one word keeps getting
    /// other pictures, there is more in them than the word tells, such as a number, and an old one would be wrong.
    /// `false` when a new word seems to have the picture of another one. The app may only be slow to change it, so that takes a second copy.
    func learn(_ word: String, _ icon: MenuBarIcon) -> Bool {
        guard !isHopeless(icon), let look = MenuBarArt.image(MenuBarArt.copy(icon)).flatMap(Look.init) else { return true }
        let word = Self.short(word)
        var now = of(icon)
        if let at = now.looks.firstIndex(where: { $0.word == word }) {
            now.changes = now.looks[at].look.isLike(look) ? 0 : now.changes + 1
            now.looks.remove(at: at)
        } else if now.looks.contains(where: { $0.look.isLike(look) }), doubted.insert("\(icon.edition) \(word)").inserted {
            return false
        }
        now.looks.append((word, look))
        if now.looks.count > Self.most { MenuBarArt.remove(MenuBarArt.copy(icon, for: now.looks.removeFirst().word)) }
        known[icon.edition] = now
        if now.changes > 1 { giveUp(icon) } else { MenuBarArt.save(icon, for: word) }
        return true
    }
    /// Puts the picture that belongs to this word in the place of the saved copy.
    func recall(_ word: String, _ icon: MenuBarIcon) -> Bool {
        guard decides(icon), has(word, icon), MenuBarArt.use(icon, for: Self.short(word)) else { return false }
        known[icon.edition]!.new = 0
        return true
    }
    private func giveUp(_ icon: MenuBarIcon) {
        hopeless.insert(icon.edition)
        MenuBarArt.words(of: icon).forEach(MenuBarArt.remove)
        known[icon.edition] = nil
    }
    /// Read from the disk once. An update of the app may have brought other pictures.
    private func of(_ icon: MenuBarIcon) -> Known {
        if let known = known[icon.edition] { return known }
        var found = Known()
        for file in MenuBarArt.words(of: icon) {
            guard MenuBarArt.isGood(MenuBarArt.date(file), for: icon.updated), let look = MenuBarArt.image(file).flatMap(Look.init) else {
                MenuBarArt.remove(file)
                continue
            }
            found.looks.append((MenuBarArt.word(file), look))
        }
        known[icon.edition] = found
        return found
    }
    /// The first row may hold a name or an address, which nobody has to find on the disk. The same word gives the same number at every start.
    static func short(_ word: String) -> String { String(word.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16) }

    /// A tiny version of a picture, to tell whether two are the same. Black and white count as one, because macOS changes them with the wallpaper.
    struct Look {
        private static let side = 12
        private let cells: [SIMD4<Float>]  // three for how far it is from gray, one for how solid it is
        init?(_ picture: CGImage) {
            var data = [UInt8](repeating: 0, count: Self.side * Self.side * 4)
            guard
                let context = CGContext(
                    data: &data, width: Self.side, height: Self.side, bitsPerComponent: 8, bytesPerRow: Self.side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
            context.flush()
            cells = stride(from: 0, to: data.count, by: 4).map {
                let (red, green, blue) = (Float(data[$0]), Float(data[$0 + 1]), Float(data[$0 + 2]))
                let gray = (red + green + blue) / 3
                return SIMD4(red - gray, green - gray, blue - gray, Float(data[$0 + 3]))
            }
        }
        /// The edges of a copy may be off by a little. One corner with another color, or something that was not there, is a different picture.
        func isLike(_ other: Look) -> Bool {
            let apart = zip(cells, other.cells).map { ($0 - $1) }
            let color = apart.count { max(abs($0.x), abs($0.y), abs($0.z)) > 40 }, shape = apart.count { abs($0.w) > 110 }
            return color < 3 && shape < 5
        }
    }
}
