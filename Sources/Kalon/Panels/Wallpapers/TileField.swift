import AppKit
import IOSurface

/// The small pictures. Each is a few layers, and macOS moves those in its own program, so it stays smooth while pictures are being read.
/// Only those in sight and some around them exist, however many pictures there are.
final class TileField {
    let layer = CALayer(), look: any PickerLook
    private(set) var at: CGFloat, chosen: Int
    /// Called for each picture that has arrived.
    var arrived: () -> Void = {}
    private let pictures: [URL], scale: CGFloat, reader: TileReader, density: CGFloat
    private var tiles: [Int: Tile] = [:], blank: IOSurface?, lane: (tile: Int, x: CGFloat)?

    /// All tiles together never take more than about this many bytes. A large screen with many of them gets them a little less sharp, except for the chosen one.
    private static let most = 28_000_000.0

    init(_ look: any PickerLook, _ choice: WallpaperChoice, size: CGSize, scale: CGFloat, folder: URL = Pictures.folder) {
        (self.look, pictures, chosen, self.scale) = (look, choice.pictures, choice.index, scale)
        at = look.at(showing: choice.index, from: 0)
        let count = CGFloat(max(1, look.near(at).count))
        density = min(scale, (Self.most / (count * look.picture.width * look.picture.height * 4)).squareRoot())
        reader = TileReader(look.picture, cut: look.drifts ? nil : look.outline(look.picture), folder: folder)
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.masksToBounds = true
    }

    // MARK: moving
    /// Another one is chosen. `follow` moves it well into sight, which must not happen under a pointer.
    func choose(_ tile: Int, follow: Bool) {
        move(to: follow ? look.at(showing: tile, from: at) : at, chosen: tile, look.middleIsChosen ? .place : .quickPlace)
    }
    func move(to at: CGFloat, chosen: Int, _ motion: Motion?) {
        let motion = Motion.still ? nil : motion
        let near = look.near(at)
        // New ones begin where they would have been before, and come in with the others.
        for tile in near where tiles[tile] == nil { add(tile) }
        if chosen != self.chosen { tiles[self.chosen]?.soften() }
        (self.at, self.chosen) = (at, chosen)
        CATransaction.begin()
        // Those that left are needed until they are out of sight.
        CATransaction.setCompletionBlock { [weak self] in self?.sweep() }
        for (index, tile) in tiles { put(tile, index, motion) }
        placeMark(motion)
        CATransaction.commit()
        sharpen()
    }
    private func sweep() {
        let near = look.near(at)
        for (index, tile) in tiles where !near.contains(index) {
            tile.remove()
            tiles[index] = nil
        }
    }
    /// A finger let go, or what macOS adds to its movement is over. Until then each call puts it off.
    func settle(soon: Bool) {
        stop?.invalidate()
        guard soon, look.rest(at) != at else { return }
        stop = .scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self] _ in
            guard let self else { return }
            move(to: look.rest(at), chosen: chosen, .quickPlace)
        }
    }
    private var stop: Timer?

    /// The small mark at the side, where whole rows give no sign that there are more.
    private let mark = CALayer()
    private func placeMark(_ motion: Motion?) {
        guard let place = look.mark(at) else { return }
        if mark.superlayer == nil {
            (mark.cornerRadius, mark.zPosition) = (place.width / 2, 2)
            layer.addSublayer(mark)
        }
        mark.glide("bounds", to: CGRect(origin: .zero, size: place.size), nil)
        mark.glide("position", to: CGPoint(x: place.midX, y: place.midY), motion)
    }
    /// The first ones, those nearest to the chosen one before the others.
    func fill() {
        placeMark(nil)
        for tile in look.near(at).sorted(by: { abs($0 - chosen) < abs($1 - chosen) }) { add(tile) }
        sharpen()
    }
    private func add(_ index: Int) {
        let tile = Tile(look)
        tiles[index] = tile
        put(tile, index, nil)
        paint(tile, index)
        layer.addSublayer(tile.layer)
        tile.job = reader.read(pictures[index], density: density) { [weak self, weak tile] in
            tile?.show($0)
            self?.arrived()
        }
    }
    private func put(_ tile: Tile, _ index: Int, _ motion: Motion?) {
        var place = look.place(index, chosen: chosen, at: at)
        if index == pointed { place.light = max(place.light, 0.85) }
        tile.put(place, chosen: index == chosen, look, motion)
    }

    // MARK: the chosen one, sharp
    private var rest: Timer?
    /// Once a person stops at a tile, it is read as large as it is now.
    private func sharpen() {
        rest?.invalidate()
        guard pictures.indices.contains(chosen) else { return }
        let wanted = scale * look.place(chosen, chosen: chosen, at: CGFloat(at)).scale
        guard wanted > density * 1.05 else { return }
        rest = .scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            guard let self, let tile = tiles[chosen], !tile.isSharp else { return }
            tile.sharpJob = reader.read(pictures[chosen], density: wanted) { [weak tile] in tile?.sharpen($0) }
        }
    }

    // MARK: finding one
    /// The tile at this spot, the one on top if several lie there.
    func tile(at spot: CGPoint) -> Int? {
        look.near(at).map { (index: $0, place: look.place($0, chosen: chosen, at: at)) }.sorted { $0.place.front > $1.place.front }
            .first { _, place in
                guard place.shown > 0.5 else { return false }
                let (x, y) = ((spot.x - place.middle.x) / place.scale, (spot.y - place.middle.y) / place.scale)
                return look.outline(place.size).contains(CGPoint(x: x - look.lean * y, y: y))
            }?.index
    }
    /// The one in that direction from the chosen one.
    func next(_ way: Way) -> Int? {
        let lane = lane?.tile == chosen ? lane?.x : nil
        let next = look.next(from: chosen, way, at: at, lane: lane)
        if let next, way == .up || way == .down { self.lane = (next, lane ?? look.place(chosen, chosen: chosen, at: at).middle.x) }
        return next
    }
    var middleOfChosen: CGPoint { look.place(chosen, chosen: chosen, at: at).middle }
    /// The one under the pointer where that does not choose it. It lights up, so one sees what a click would take.
    var pointed: Int? {
        didSet {
            guard pointed != oldValue else { return }
            for index in [oldValue, pointed].compactMap({ $0 }) { tiles[index].map { put($0, index, .fade) } }
        }
    }

    // MARK: colours and stars
    private var starred: Set<String> = [], starPicture: IOSurface?
    func paint(starred: Set<String>) {
        self.starred = starred
        starPicture = Self.star(Skin.theme, scale)
        blank = look.drifts ? nil : shape(Skin.theme.color("surface"))
        mark.glide("backgroundColor", to: Skin.theme.color("on_surface/0.4").cgColor, nil)
        for (index, tile) in tiles { paint(tile, index) }
    }
    private func paint(_ tile: Tile, _ index: Int) {
        tile.paint(Skin.theme, back: blank, star: starred.contains(pictures[index].lastPathComponent) ? starPicture : nil)
    }
    private static func star(_ theme: Theme, _ scale: CGFloat) -> IOSurface? {
        guard let star = Icons.image("star.fill", size: 11, color: theme.color("primary"), solid: true) else { return nil }
        let side = Tile.star
        return Pictures.draw(CGSize(width: side * scale, height: side * scale)) { context in
            context.scaleBy(x: scale, y: scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let box = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
            theme.color("surface/0.85").setFill()
            NSBezierPath(ovalIn: box).fill()
            star.draw(in: box.centered(star.size))
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    /// What lies behind each picture, so a dim one is darker and does not let the windows below through. All tiles share it.
    private func shape(_ color: NSColor) -> IOSurface? {
        Pictures.draw(CGSize(width: look.picture.width * scale, height: look.picture.height * scale)) { [look, scale] context in
            context.scaleBy(x: scale, y: scale)
            context.addPath(look.outline(look.picture))
            context.setFillColor(color.cgColor)
            context.fillPath()
        }
    }
}

/// One small picture. Its bounds begin in its middle, so what is inside stays there by itself while it becomes wider.
private final class Tile {
    static let star = 22.0
    let layer = CALayer()
    var job: Operation?, sharpJob: Operation?
    /// The window has the shape of the tile. Where the picture moves inside, it cuts it; otherwise the picture is cut already.
    private let window = CALayer(), picture = CALayer(), star = CALayer(), small: CGFloat
    private var edge: CAShapeLayer?, place: TilePlace?, wasChosen = false, line: CGColor?, usual: IOSurface?
    private(set) var isSharp = false

    init(_ look: any PickerLook) {
        small = min(1, look.picture.height / 72)
        picture.bounds = CGRect(origin: .zero, size: look.picture)
        star.bounds = CGRect(x: 0, y: 0, width: Self.star * small, height: Self.star * small)
        window.masksToBounds = look.drifts
        window.addSublayer(picture)
        for one in [window, star] { layer.addSublayer(one) }
        if look.lean != 0 { for one in [picture, star] { one.setAffineTransform(CGAffineTransform(a: 1, b: 0, c: -look.lean, d: 1, tx: 0, ty: 0)) } }
    }
    func remove() {
        job?.cancel()
        sharpJob?.cancel()
        layer.removeFromSuperlayer()
    }

    func put(_ new: TilePlace, chosen: Bool, _ look: any PickerLook, _ motion: Motion?) {
        let old = place
        place = new
        if old?.middle != new.middle { layer.glide("position", to: new.middle, motion) }
        if old?.scale != new.scale {
            let shape = CGAffineTransform(a: 1, b: 0, c: look.lean, d: 1, tx: 0, ty: 0).concatenating(CGAffineTransform(scaleX: new.scale, y: new.scale))
            layer.glide("transform", to: NSValue(caTransform3D: CATransform3DMakeAffineTransform(shape)), motion)
        }
        if old?.light != new.light { picture.glide("opacity", to: Float(new.light), motion.map { _ in .fade }) }
        if old?.drift != new.drift { picture.glide("position", to: CGPoint(x: new.drift, y: 0), motion) }
        if old?.shown != new.shown { layer.glide("opacity", to: Float(new.shown), motion) }
        if old?.front != new.front { layer.glide("zPosition", to: new.front, nil) }
        if old?.size != new.size {
            window.glide("bounds", to: CGRect(x: -new.size.width / 2, y: -new.size.height / 2, width: new.size.width, height: new.size.height), motion)
            if look.drifts { window.glide("cornerRadius", to: look.radius(new.size), nil) }
            star.glide("position", to: CGPoint(x: 0, y: new.size.height / 2 - 25 * small), nil)
            edge?.glide("path", to: look.outline(new.size), motion)
        }
        guard chosen != wasChosen else { return }
        wasChosen = chosen
        if chosen, edge == nil {
            let new = CAShapeLayer()
            (new.fillColor, new.strokeColor, new.lineWidth, new.opacity) = (nil, line, max(1.5, 3 * small), 0)
            new.path = look.outline(old?.size ?? place!.size)
            layer.insertSublayer(new, below: star)
            edge = new
            new.glide("path", to: look.outline(place!.size), motion)
        }
        edge?.glide("opacity", to: Float(chosen ? 1 : 0), motion.map { _ in .fade })
    }
    /// `back` has the shape of the tile already. Without it the window makes the shape.
    func paint(_ theme: Theme, back: IOSurface?, star image: IOSurface?) {
        line = theme.color("primary").cgColor
        edge?.glide("strokeColor", to: line, .fade)
        if let back { window.glide("contents", to: back, nil) } else { window.glide("backgroundColor", to: theme.color("surface").cgColor, nil) }
        star.glide("contents", to: image, nil)
    }

    // MARK: its picture
    func show(_ image: IOSurface) {
        usual = image
        guard !isSharp else { return }
        picture.glide("contents", to: image, nil)
        guard let light = place?.light else { return }
        picture.opacity = 0
        picture.glide("opacity", to: Float(light), .fade)
    }
    func sharpen(_ image: IOSurface) {
        isSharp = true
        picture.glide("contents", to: image, nil)
    }
    /// It is no longer the chosen one.
    func soften() {
        sharpJob?.cancel()
        guard isSharp else { return }
        isSharp = false
        picture.glide("contents", to: usual, nil)
    }
}

/// Makes the pictures for the tiles: two at a time, in the background.
final class TileReader {
    private let picture: CGSize, cut: CGPath?, folder: URL, queue = OperationQueue()

    /// `picture` in points.
    init(_ picture: CGSize, cut: CGPath?, folder: URL) {
        (self.picture, self.cut, self.folder) = (picture, cut, folder)
        queue.maxConcurrentOperationCount = 2  // each may hold a whole picture for a moment
        queue.qualityOfService = .userInitiated
    }
    /// `density` is pixels for each point. The one who asked cancels it when it is no longer needed.
    func read(_ url: URL, density: CGFloat, _ done: @escaping (IOSurface) -> Void) -> Operation {
        let job = BlockOperation()
        job.addExecutionBlock { [weak job, picture, cut, folder] in
            guard job?.isCancelled == false else { return }
            let image = autoreleasepool { () -> IOSurface? in
                let size = CGSize(width: picture.width * density, height: picture.height * density)
                var larger = CGAffineTransform(scaleX: density, y: density)
                return Pictures.copy(of: url, in: folder).flatMap { Pictures.read($0, filling: size) }.flatMap {
                    Pictures.surface($0, size, cut: cut?.copy(using: &larger))
                }
            }
            DispatchQueue.main.async { if let image, job?.isCancelled != true { done(image) } }
        }
        queue.addOperation(job)
        return job
    }
}
