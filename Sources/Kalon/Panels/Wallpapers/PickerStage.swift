import SwiftUI

/// Everything in the picker's window: the small pictures over the person's screen, and one of them on the whole screen when it is looked at or taken.
final class PickerStage: NSView {
    private let model: PickerModel, config: Config, room: CGRect, scale: CGFloat
    /// What is behind the small pictures, and the line around it where the picker is a card.
    private let veil = CALayer(), rim = CALayer()
    /// How large the picker is, and how round a card is.
    private(set) var card: PickerCard
    private let look: PanelLook
    var radius: CGFloat { card.isWhole ? 0 : min(look.radius, card.frame.width / 4, card.frame.height / 4) }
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
        card = PickerCard(config, screen: screen, room: room)
        look = PanelLook(config, Skin.theme)
        big = BigPicture(screen)
        reader = WallpaperReader(config, screen: CGSize(width: screen.width * scale, height: screen.height * scale))
        super.init(frame: CGRect(origin: .zero, size: screen))
        wantsLayer = true
        veil.frame = card.isWhole ? bounds : card.frame
        veil.cornerRadius = radius
        layer!.addSublayer(veil)
        if stands {
            (rim.frame, rim.cornerRadius, rim.borderWidth, rim.zPosition) = (card.frame, radius, look.lineWidth, 0.5)
            layer!.addSublayer(rim)
        }
        big.layer.zPosition = 1
        layer!.addSublayer(big.layer)
        paint(nil)
        guard !model.choice.pictures.isEmpty else {
            addMessage()
            return
        }
        model.screen = self
        layOut()
        addLine(card.isWhole ? nil : [.tiles])
        reader.shown = { [weak self] in self?.arrived($0, sharp: $1) }
        reader.colors = { [weak self] in self?.wear($0) }
        reader.failed = { [weak self] in self?.unreadable() }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    // MARK: what is there
    /// A card that can be seen. With nothing behind the pictures they stand on the desktop by themselves.
    var stands: Bool { !card.isWhole && Backdrop(config).kind != .nothing && !model.choice.pictures.isEmpty }
    /// Whether it has a shadow, like the other panels.
    var casts: Bool { look.shadow && (stands || !card.isWhole && model.choice.pictures.isEmpty) }
    private var space: PickerSpace {
        PickerSpace(
            size: card.frame.size, count: model.choice.pictures.count, ratio: bounds.width / bounds.height, radius: look.radius, wish: PickerWish(config),
            whole: card.whole)
    }
    private func layOut() {
        let old = field
        let new = TileField(PickerLooks.find(model.look).init(space), model.choice, size: card.frame.size, scale: scale)
        new.layer.frame = card.frame
        new.layer.cornerRadius = radius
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
    /// At the bottom of the card, and only for these modes. Without them, at the bottom of the screen for all.
    private func addLine(_ modes: [PickerModel.Mode]?) {
        let isInCard = modes == [.tiles], margin = isInCard ? space.margin : PickerMargin(room.size, isWhole: true)
        let line = Host(
            rootView: AnyView(PickerLine(model: model, hints: config.flag("picker", "hints"), height: margin.line, modes: modes ?? [.tiles, .preview])))
        line.sizingOptions = []
        let place = isInCard ? card.frame : room, high = (margin.line > 0 ? margin.line : 22) + 4
        line.frame = CGRect(x: place.minX + 4, y: place.minY + margin.foot - 2, width: place.width - 8, height: high)
        line.wantsLayer = true
        lines.append(line)
        line.layer!.zPosition = 2
        addSubview(line)
    }
    private func addMessage() {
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
        // A small picker is as large as these words then.
        if !card.isWhole {
            card = PickerCard(frame: box.frame, whole: room.size)
            veil.frame = box.frame
        }
        words.frame = box.bounds
        box.addSubview(words)
        addSubview(box)
    }
    private var lines: [NSView] = []
    /// Words only. Clicks go to what is below.
    private final class Host: NSHostingView<AnyView> { override func hitTest(_: NSPoint) -> NSView? { nil } }

    private func paint(_ motion: Motion?) {
        veil.glide("backgroundColor", to: Skin.theme.color("surface/\(Backdrop(config).strength)").cgColor, motion)
        if stands { rim.glide("borderColor", to: PanelLook(config, Skin.theme).line.cgColor, motion) }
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
        spot ?? field.map { CGPoint(x: $0.middleOfChosen.x + card.frame.minX, y: $0.middleOfChosen.y + card.frame.minY) } ?? CGPoint(x: bounds.midX, y: bounds.midY)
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
        guard card.isWhole else { return swell(from: 0.9, to: 1, .quickPlace) }
        guard !Motion.still, let tiles = field?.layer else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        (grow.fromValue, grow.toValue, grow.duration, grow.timingFunction) = (0.94, 1, Motion.quickPlace.seconds, Motion.quickPlace.timing)
        tiles.add(grow, forKey: "arrive")
    }
    /// The picture that covers the whole screen now, if one was taken.
    var taken: IOSurface? { covered ? big.image : nil }
    func depart(_ done: @escaping () -> Void) {
        reader.stop()
        if !card.isWhole, taken == nil { swell(from: 1, to: 0.95, .leave) }
        fade(to: 0, .leave, done)
    }
    /// A card grows and shrinks as one thing, around its middle, and its shadow with it.
    private func swell(from: CGFloat, to: CGFloat, _ motion: Motion) {
        guard !Motion.still else { return }
        for layer in [veil, rim, field?.layer].compactMap({ $0 }) + subviews.compactMap(\.layer) {
            layer.swell(from: from, to: to, motion, around: CGPoint(x: card.frame.midX, y: card.frame.midY))
        }
        for case let shade as PickerShade in window?.childWindows ?? [] { shade.swell(from: from, to: to, motion) }
    }
    /// The whole window, because the blur behind it comes and goes only with that.
    private func fade(to alpha: CGFloat, _ motion: Motion, _ done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({
            $0.duration = motion.seconds
            $0.timingFunction = motion.timing
            for one in [window].compactMap({ $0 }) + (window?.childWindows ?? []) { one.animator().alphaValue = alpha }
        }, completionHandler: done)
    }

    // MARK: the mouse
    override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
    private func tile(at event: NSEvent) -> Int? {
        let spot = convert(event.locationInWindow, from: nil)
        return card.frame.contains(spot) ? field?.tile(at: CGPoint(x: spot.x - card.frame.minX, y: spot.y - card.frame.minY)) : nil
    }
    /// Beside the pictures, but on the card. Who misses one by a little does not want to close it.
    private func isOnCard(_ event: NSEvent) -> Bool { stands && card.frame.contains(convert(event.locationInWindow, from: nil)) }
    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return rightMouseDown(with: event) }
        if model.mode == .preview { return model.obey(.use) }
        guard let tile = tile(at: event) else { return model.choice.pictures.isEmpty ? left() : isOnCard(event) ? () : model.obey(.back) }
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
            let at = inside(field.at + delta * (precise ? 1 : field.look.notch))
            field.move(to: precise ? at : field.look.rest(at), chosen: field.chosen, precise ? nil : .quickPlace)
            if precise { field.settle(soon: !event.phase.isDisjoint(with: [.ended, .cancelled]) || !event.momentumPhase.isEmpty) }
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
        if model.mode == .preview, let url = model.choice.chosen {
            if !card.isWhole, lines.count == 1 { addLine([.preview]) }  // what the keys do then stands at the bottom of the screen
            return reader.want(url)
        }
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
