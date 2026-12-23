import AppKit

/// The row of small pictures. Each is a layer, and macOS moves those in its own program, so it stays smooth while pictures are being read.
final class WallpaperStrip {
    let layer = CALayer(), shape: RowShape
    private(set) var at: Double
    private var cards: [Int: Card] = [:]
    private let pictures: [URL], thumbs: Thumbs

    /// Its bounds begin in its middle. What is inside then stays in the middle by itself while it becomes wider.
    private final class Card {
        let layer = CALayer(), picture = CALayer(), star = CALayer()
        init(_ shape: RowShape) {
            layer.masksToBounds = true
            layer.cornerCurve = .continuous
            picture.contentsGravity = .resizeAspectFill
            picture.bounds = CGRect(x: 0, y: 0, width: shape.wide, height: shape.size.height)
            star.bounds = CGRect(x: 0, y: 0, width: 20, height: 20)
            star.position = CGPoint(x: 0, y: 16 - shape.size.height / 2)
            for one in [picture, star] { layer.addSublayer(one) }
        }
    }

    init(_ choice: WallpaperChoice, _ shape: RowShape, _ thumbs: Thumbs) {
        (pictures, at, self.shape, self.thumbs) = (choice.pictures, Double(choice.index), shape, thumbs)
        layer.bounds = CGRect(origin: .zero, size: shape.size)
        layer.masksToBounds = true
    }

    /// Moves so that this place is in the middle. New pictures begin where they would have been before, and come in with the others.
    func show(_ place: Double, _ motion: Motion?) {
        let near = shape.near(Int(place.rounded()), count: pictures.count)
        for index in near where cards[index] == nil { add(index) }
        at = place
        for (index, card) in cards {
            put(card, index, motion)
            // Those that left are needed until they are out of sight, and then no more.
            if !near.contains(index), motion == nil || !layer.bounds.intersects(card.layer.presentation()?.frame ?? .zero) {
                card.layer.removeFromSuperlayer()
                cards[index] = nil
            }
        }
        thumbs.forget(except: Set(near.map { pictures[$0] }))
    }
    private func add(_ index: Int) {
        let card = Card(shape)
        cards[index] = card
        put(card, index, nil)
        paint(card, index)
        layer.addSublayer(card.layer)
        thumbs.want(pictures[index]) { [weak card] image in card?.picture.glide("contents", to: image, nil) }
    }
    private func put(_ card: Card, _ index: Int, _ motion: Motion?) {
        let box = shape.box(index, at: at)
        let near = max(0, 1 - abs(Double(index) - at))
        card.layer.glide("bounds", to: CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height), motion)
        card.layer.glide("position", to: CGPoint(x: box.midX, y: box.midY), motion)
        card.layer.glide("opacity", to: Float(0.75 + 0.25 * near), motion)
        card.layer.glide("borderWidth", to: 3 * near, motion)
    }

    // MARK: colours and stars
    private var starred: Set<String> = [], starPicture: CGImage?, ring: CGColor?, radius: CGFloat = 0
    func paint(_ theme: Theme, radius: CGFloat, starred: Set<String>, scale: CGFloat) {
        (self.starred, self.radius, ring) = (starred, radius, theme.color("primary").cgColor)
        starPicture = Self.star(theme, scale)
        for (index, card) in cards { paint(card, index) }
    }
    private func paint(_ card: Card, _ index: Int) {
        card.layer.glide("borderColor", to: ring, card.layer.borderColor == nil ? nil : .fade)
        card.layer.glide("cornerRadius", to: radius, nil)
        card.star.glide("contents", to: starred.contains(pictures[index].lastPathComponent) ? starPicture : nil, nil)
    }
    private static func star(_ theme: Theme, _ scale: CGFloat) -> CGImage? {
        let side = 20.0
        guard let star = Icons.image("star.fill", size: 10, color: theme.color("primary"), solid: true) else { return nil }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { box in
            theme.color("surface/0.85").setFill()
            NSBezierPath(ovalIn: box).fill()
            star.draw(in: box.centered(star.size))
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: [.ctm: NSAffineTransform(transform: .init(scale: scale))])
    }

    /// Which picture is at this spot of the strip.
    func card(at spot: CGPoint) -> Int? {
        guard layer.bounds.contains(spot) else { return nil }
        return shape.near(Int(at.rounded()), count: pictures.count).first { shape.box($0, at: at).contains(spot) }
    }
}
