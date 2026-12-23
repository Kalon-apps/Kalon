import SwiftUI

/// Everything in the picker's window: the chosen picture as if it were on the desktop already, and the controls on top of it.
final class PickerStage: NSView {
    private let model: PickerModel, config: Config, screen: CGSize, scale: CGFloat
    private let back = CALayer(), box = NSView(), thumbs = Thumbs()
    private let drawings: WallpaperDrawings
    private var strip: WallpaperStrip?, stripPlace = NSView(), speed = 0.0, lastScroll = 0.0

    private enum Size { static let padding: CGFloat = 16, strip: CGFloat = 132, words: CGFloat = 70, widest: CGFloat = 1080, away: CGFloat = 24 }

    init(_ model: PickerModel, _ config: Config, screen: CGSize, room: CGRect, scale: CGFloat) {
        (self.model, self.config, self.screen, self.scale) = (model, config, screen, scale)
        drawings = WallpaperDrawings(config, screen: CGSize(width: screen.width * scale, height: screen.height * scale))
        super.init(frame: CGRect(origin: .zero, size: screen))
        wantsLayer = true
        back.frame = bounds
        layer!.addSublayer(back)
        box.wantsLayer = true
        box.layer!.cornerCurve = .continuous
        addSubview(box)
        if model.choice.pictures.isEmpty { addMessage(room) } else { addControls(room) }
        paint(nil)
        guard strip != nil else { return }
        model.moved = { [weak self] in self?.moved() }
        model.starred = { [weak self] in self?.paint(nil) }
        model.preview = { [weak self] in self?.wear($0) }
        drawings.found = { [weak model] in model?.found(colors: $0, of: $1) }
        drawings.ready = { [weak self] in if $0 == self?.model.choice.chosen { self?.showPicture() } }
        look()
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

    // MARK: the controls
    private func addControls(_ room: CGRect) {
        let width = min(Size.widest, room.width - 2 * Size.away)
        let size = CGSize(width: width, height: Size.strip + Size.words + 3 * Size.padding)
        box.frame = CGRect(x: (room.midX - width / 2).rounded(), y: room.minY + Size.away, width: width, height: size.height)
        let inner = CGSize(width: width - 2 * Size.padding, height: Size.strip)
        let strip = WallpaperStrip(model.choice, RowShape(size: inner, ratio: screen.width / screen.height), thumbs)
        stripPlace.frame = CGRect(x: Size.padding, y: size.height - Size.padding - Size.strip, width: inner.width, height: inner.height)
        stripPlace.wantsLayer = true
        strip.layer.frame = stripPlace.bounds
        stripPlace.layer!.addSublayer(strip.layer)
        box.addSubview(stripPlace)
        self.strip = strip
        strip.show(Double(model.choice.index), nil)
        let words = Host(
            rootView: AnyView(PickerCaption(model: model, ownColours: ThemeJob.makesOwn(config)).font(face(13)).foregroundStyle(ink("on_surface"))))
        words.sizingOptions = []
        words.frame = CGRect(x: Size.padding, y: Size.padding, width: inner.width, height: Size.words)
        box.addSubview(words)
    }
    private func addMessage(_ room: CGRect) {
        let words = Host(
            rootView: AnyView(
                NoWallpapers(folder: model.folder) { [weak model] in model?.obey(.leave) }.font(face(13)).foregroundStyle(ink("on_surface")).padding(36)
                    .fixedSize()))
        let size = words.fittingSize
        words.sizingOptions = []
        box.frame = CGRect(x: (room.midX - size.width / 2).rounded(), y: (room.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        words.frame = box.bounds
        box.addSubview(words)
    }
    private final class Host: NSHostingView<AnyView> { override func acceptsFirstMouse(for: NSEvent?) -> Bool { true } }

    private func paint(_ motion: Motion?) {
        let look = PanelLook(config, Skin.theme)
        // It lies on a picture, so words need more behind them than in a panel that may let the desktop through.
        box.layer!.glide("backgroundColor", to: look.fill.withAlphaComponent(max(0.92, look.fill.alphaComponent)).cgColor, motion)
        box.layer!.glide("borderColor", to: look.line.cgColor, motion)
        box.layer!.borderWidth = look.lineWidth
        box.layer!.cornerRadius = look.radius
        strip?.paint(Skin.theme, radius: max(4, look.radius - 6), starred: model.choice.starred, scale: scale)
    }
    /// The bar gets the same colours at the same moment.
    private func wear(_ colors: Data) {
        Skin.wear(Theme(config: config, data: colors, worn: true))
        model.objectWillChange.send()
        paint(.fade)
        previewed(colors)
    }
    var previewed: (Data) -> Void = { _ in }

    // MARK: looking around
    private func moved() {
        strip?.show(Double(model.choice.index), Motion.still ? nil : .place)
        look()
    }
    private func look() {
        let (pictures, index) = (model.choice.pictures, model.choice.index)
        drawings.want([index, index + 1, index - 1].filter(pictures.indices.contains).map { pictures[$0] })
        showPicture()
    }
    /// The small one is there at once, and the sharp one takes its place when it has been read.
    private func showPicture() {
        guard let url = model.choice.chosen else { return }
        if let image = drawings.images[url] { return fade(to: image) }
        thumbs.want(url) { [weak self] in if self?.model.choice.chosen == url, self?.drawings.images[url] == nil { self?.fade(to: $0) } }
    }
    private func fade(to image: CGImage) {
        let old = back.sublayers ?? []
        if let last = old.last, last.contents as AnyObject? === image { return }
        old.dropLast(2).forEach { $0.removeFromSuperlayer() }  // someone flips fast
        let new = CALayer()
        new.frame = back.bounds
        new.contentsGravity = .resizeAspectFill
        new.masksToBounds = true
        new.contents = image
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak back, weak new] in
            guard let new, let all = back?.sublayers, let place = all.firstIndex(of: new) else { return }
            all[..<place].forEach { $0.removeFromSuperlayer() }
        }
        back.addSublayer(new)
        if !old.isEmpty {
            new.opacity = 0
            new.glide("opacity", to: Float(1), .fade)
        }
        CATransaction.commit()
    }

    // MARK: the mouse
    override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let spot = convert(event.locationInWindow, to: stripPlace)
        if let strip, let card = strip.card(at: spot) {
            model.obey(card == model.choice.index ? .use : .go(card))
        } else if !box.frame.contains(event.locationInWindow) {
            model.obey(.leave)
        }
    }
    /// The strip follows the finger. When that lets go, the strip goes on a little and stops at a picture.
    override func scrollWheel(with event: NSEvent) {
        guard let strip, event.momentumPhase.isEmpty else { return }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        let delta = -(sideways ? event.scrollingDeltaX : event.scrollingDeltaY)
        guard event.hasPreciseScrollingDeltas else {
            if delta != 0 { model.obey(.step(delta > 0 ? 1 : -1)) }
            return
        }
        let count = model.choice.pictures.count
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            // A finger that lay still before it let go has no speed left.
            let place = strip.shape.rest(from: strip.at, speed: event.timestamp - lastScroll < 0.05 ? speed : 0, count: count)
            speed = 0
            model.obey(.go(place))
            strip.show(Double(model.choice.index), Motion.still ? nil : .place)
            return
        }
        (speed, lastScroll) = (delta, event.timestamp)
        let at = max(0, min(Double(count - 1), strip.at + delta / strip.shape.step))
        model.obey(.go(Int(at.rounded())))
        strip.show(at, nil)
    }

    // MARK: coming and going
    func arrive() {
        layer!.opacity = 0
        layer!.glide("opacity", to: Float(1), .fade)
        guard !Motion.still else { return }
        slide(from: -40, to: 0, .place)
    }
    func leave(_ done: @escaping () -> Void) {
        drawings.stop()
        CATransaction.begin()
        CATransaction.setCompletionBlock(done)
        if !Motion.still { slide(from: 0, to: -40, .leave) }
        layer!.glide("opacity", to: Float(0), .leave)
        CATransaction.commit()
    }
    private func slide(from: CGFloat, to: CGFloat, _ motion: Motion) {
        let move = CABasicAnimation(keyPath: "transform.translation.y")
        (move.fromValue, move.toValue, move.duration, move.timingFunction) = (from, to, motion.seconds, motion.timing)
        (move.fillMode, move.isRemovedOnCompletion) = (.both, to == 0)
        box.layer!.add(move, forKey: "slide")
    }
}
