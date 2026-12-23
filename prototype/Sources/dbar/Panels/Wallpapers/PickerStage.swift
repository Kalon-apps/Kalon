import SwiftUI

/// Everything in the picker's window: the small pictures over the person's screen, and one of them on the whole screen when it is looked at or taken.
final class PickerStage: NSView {
    private let model: PickerModel, config: Config, room: CGRect, scale: CGFloat
    private let veil = CALayer()
    let big: BigPicture, reader: WallpaperReader
    private(set) var field: TileField?
    /// Where the last click was, for as long as it is being obeyed.
    private var spot: CGPoint?
    private var speed = 0.0, lastScroll = 0.0, wearing = false

    /// The colours of the wallpaper being looked at, or nil when that is over.
    var tried: (Data?) -> Void = { _ in }
    /// It is time to close.
    var left: () -> Void = {}

    init(_ model: PickerModel, _ config: Config, screen: CGSize, room: CGRect, scale: CGFloat) {
        (self.model, self.config, self.room, self.scale) = (model, config, room, scale)
        big = BigPicture(screen)
        reader = WallpaperReader(config, screen: CGSize(width: screen.width * scale, height: screen.height * scale))
        super.init(frame: CGRect(origin: .zero, size: screen))
        wantsLayer = true
        veil.frame = bounds
        layer!.addSublayer(veil)
        big.layer.zPosition = 1
        layer!.addSublayer(big.layer)
        paint(nil)
        guard !model.choice.pictures.isEmpty else {
            addMessage()
            return
        }
        model.screen = self
        layOut()
        addLine()
        reader.shown = { [weak self] in self?.arrived($0, sharp: $1) }
        reader.colors = { [weak self] in self?.wear($0) }
        reader.failed = { [weak self] in self?.unreadable() }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    /// The part of the screen that neither the bar nor the notch needs.
    static func room(on screen: CGRect, notch: CGFloat, bar: CGRect, edge: String) -> CGRect {
        var room = screen
        room.size.height -= notch
        guard !bar.isEmpty else { return room }
        switch edge {
        case "bottom":
            room.size.height -= bar.maxY - room.minY
            room.origin.y = bar.maxY
        case "left":
            room.size.width -= bar.maxX - room.minX
            room.origin.x = bar.maxX
        case "right": room.size.width = bar.minX - room.minX
        default: room.size.height = min(room.height, bar.minY - room.minY)
        }
        return room
    }

    // MARK: what is there
    private func layOut() {
        let old = field
        let space = PickerSpace(
            size: room.size, count: model.choice.pictures.count, ratio: bounds.width / bounds.height, radius: PanelLook(config, Skin.theme).radius,
            wish: PickerWish(config))
        let new = TileField(PickerLooks.find(model.look).init(space), model.choice, size: room.size, scale: scale)
        new.layer.frame = room
        new.arrived = { Rehearsal.mark("tile") }
        new.paint(starred: model.choice.starred)
        new.fill()
        layer!.insertSublayer(new.layer, above: veil)
        field = new
        guard let old else { return }
        new.layer.opacity = 0
        new.layer.glide("opacity", to: Float(1), .fade)
        CATransaction.begin()
        CATransaction.setCompletionBlock { old.layer.removeFromSuperlayer() }
        old.layer.glide("opacity", to: Float(0), .fade)
        CATransaction.commit()
    }
    private func addLine() {
        let line = Host(rootView: AnyView(PickerLine(model: model, hints: config.flag("wallpaper", "hints"))))
        line.sizingOptions = []
        line.frame = CGRect(x: room.minX, y: room.minY + 16, width: room.width, height: 36)
        line.wantsLayer = true
        line.layer!.zPosition = 2
        addSubview(line)
    }
    private func addMessage() {
        let look = PanelLook(config, Skin.theme)
        let box = NSView()
        let words = NSHostingView(
            rootView: AnyView(
                NoWallpapers(folder: model.folder) { [weak self] in self?.left() }.font(face(13)).foregroundStyle(ink("on_surface")).padding(36).fixedSize()))
        let size = words.fittingSize
        words.sizingOptions = []
        box.frame = CGRect(x: (room.midX - size.width / 2).rounded(), y: (room.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        box.wantsLayer = true
        box.layer!.cornerCurve = .continuous
        box.layer!.cornerRadius = look.radius
        box.layer!.backgroundColor = Skin.theme.color("surface").cgColor
        (box.layer!.borderColor, box.layer!.borderWidth) = (look.line.cgColor, look.lineWidth)
        words.frame = box.bounds
        box.addSubview(words)
        addSubview(box)
    }
    /// Words only. Clicks go to what is below.
    private final class Host: NSHostingView<AnyView> { override func hitTest(_: NSPoint) -> NSView? { nil } }

    private func paint(_ motion: Motion?) {
        veil.glide("backgroundColor", to: Skin.theme.color("surface/\(Backdrop(config).strength)").cgColor, motion)
        field?.paint(starred: model.choice.starred)
        model.objectWillChange.send()
    }

    // MARK: the large picture
    private func arrived(_ image: IOSurface, sharp: Bool) {
        let first = big.image == nil
        if model.mode == .taking, first, !Motion.still {
            big.show(image, nil)
            big.spread(from: spotOfChosen) { [weak self] in self?.covered = true }
        } else {
            big.show(image)
            if model.mode == .taking, first {
                DispatchQueue.main.asyncAfter(deadline: .now() + Motion.fade.seconds) { [weak self] in self?.covered = true }
            }
        }
        isSharp = sharp
    }
    /// The large picture is as sharp as the desktop, and covers the whole screen. Then nobody sees the real one change.
    private var isSharp = false { didSet { finish() } }
    private var covered = false { didSet { finish() } }
    private func finish() { if isSharp, covered { model.finish() } }
    /// The tiles may move on while the picture is read, so this was asked for at the click.
    private var spotOfChosen: CGPoint {
        spot ?? field.map { CGPoint(x: $0.middleOfChosen.x + room.minX, y: $0.middleOfChosen.y + room.minY) } ?? CGPoint(x: bounds.midX, y: bounds.midY)
    }
    private func unreadable() {
        let name = model.choice.chosen?.lastPathComponent ?? ""
        model.failed("“\(name)” is not a picture.")
    }
    /// The bar gets the same colours at the same moment.
    private func wear(_ colors: Data) {
        wearing = true
        Skin.wear(Theme(config: config, data: colors, worn: true))
        paint(.fade)
        tried(colors)
    }

    // MARK: coming and going
    func arrive() {
        fade(to: 1, .fade)
        guard !Motion.still, let tiles = field?.layer else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        (grow.fromValue, grow.toValue, grow.duration, grow.timingFunction) = (0.94, 1, Motion.quickPlace.seconds, Motion.quickPlace.timing)
        tiles.add(grow, forKey: "arrive")
    }
    /// The picture that covers the whole screen now, if one was taken.
    var taken: IOSurface? { covered ? big.image : nil }
    func depart(_ done: @escaping () -> Void) {
        reader.stop()
        fade(to: 0, .leave, done)
    }
    /// The whole window, because the blur behind it comes and goes only with that.
    private func fade(to alpha: CGFloat, _ motion: Motion, _ done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({
            $0.duration = motion.seconds
            $0.timingFunction = motion.timing
            window?.animator().alphaValue = alpha
        }, completionHandler: done)
    }

    // MARK: the mouse
    override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
    private func tile(at event: NSEvent) -> Int? {
        let spot = convert(event.locationInWindow, from: nil)
        return room.contains(spot) ? field?.tile(at: CGPoint(x: spot.x - room.minX, y: spot.y - room.minY)) : nil
    }
    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return rightMouseDown(with: event) }
        if model.mode == .preview { return model.obey(.use) }
        guard let tile = tile(at: event) else { return model.choice.pictures.isEmpty ? left() : model.obey(.back) }
        point { model.obey(.go(tile)) }
        spot = convert(event.locationInWindow, from: nil)
        model.obey(.use)
    }
    override func rightMouseDown(with event: NSEvent) {
        if model.mode == .preview { return model.obey(.back) }
        guard let tile = tile(at: event) else { return }
        point { model.obey(.go(tile)) }
        model.obey(.look)
    }
    override func mouseMoved(with event: NSEvent) {
        guard let field, model.mode == .tiles else { return }
        let tile = tile(at: event)
        if field.look.middleIsChosen { field.pointed = tile } else if let tile { point { model.obey(.go(tile)) } }
    }
    /// What is chosen by the pointer stays where it is, or it would run away from it.
    private var pointing = false
    private func point(_ choose: () -> Void) {
        pointing = !(field?.look.middleIsChosen ?? false)
        choose()
        pointing = false
    }
    /// The tiles follow the finger. One row goes on a little and stops at a picture; many rows go on as macOS says.
    override func scrollWheel(with event: NSEvent) {
        guard let field, model.mode == .tiles else { return }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        let delta = -(sideways ? event.scrollingDeltaX : event.scrollingDeltaY)
        func inside(_ at: CGFloat) -> CGFloat { max(field.look.ends.lowerBound, min(field.look.ends.upperBound, at)) }
        guard field.look.middleIsChosen else {
            guard !sideways, delta != 0 else { return }
            let precise = event.hasPreciseScrollingDeltas
            field.move(to: inside(field.at + delta * (precise ? 1 : 40)), chosen: field.chosen, precise ? nil : .quickPlace)
            return mouseMoved(with: event)
        }
        guard event.momentumPhase.isEmpty else { return }
        guard event.hasPreciseScrollingDeltas else {
            if delta != 0 { model.obey(.go(model.choice.index + (delta > 0 ? 1 : -1))) }
            return
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            // A finger that lay still before it let go has no speed left.
            let more = event.timestamp - lastScroll < 0.05 ? speed * 5 / field.look.step : 0
            speed = 0
            let tile = Int(inside(field.at + more).rounded())
            model.obey(.go(tile))
            return field.choose(tile, follow: true)
        }
        (speed, lastScroll) = (delta, event.timestamp)
        let at = inside(field.at + delta / field.look.step)
        following = true
        model.obey(.go(Int(at.rounded())))
        following = false
        field.move(to: at, chosen: model.choice.index, nil)
    }
    private var following = false
}

extension PickerStage: PickerScreen {
    func moved() {
        if model.mode == .preview, let url = model.choice.chosen {
            isSharp = false
            reader.want(url)
        }
        if !following { field?.choose(model.choice.index, follow: !pointing) }
    }
    func starred() { field?.paint(starred: model.choice.starred) }
    func turned() { layOut() }
    func next(_ way: Way) -> Int? { field?.next(way) }
    func previewed() {
        field?.pointed = nil
        if model.mode == .preview, let url = model.choice.chosen { return reader.want(url) }
        reader.stop()
        big.clear()
        (isSharp, covered, spot) = (false, false, nil)
        guard wearing else { return }
        wearing = false
        Skin.use(config)
        paint(.fade)
        tried(nil)
    }
    func take() {
        guard let url = model.choice.chosen else { return }
        spot = spotOfChosen
        reader.want(url, now: true)
        if big.image != nil { covered = true }  // it was looked at already
    }
    func leave() { left() }
}
