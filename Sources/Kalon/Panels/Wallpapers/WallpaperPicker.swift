import AppKit

/// The picker's window. It lies above all other windows and below the bars, which stay in use and wear the colours of a picture
/// that is looked at.
final class WallpaperPicker: NSPanel {
    private let model: PickerModel, stage: PickerStage, wallpapers: Wallpapers, backdrop: Backdrop
    private var leaving = false, shade: PickerShade?

    init(_ config: Config, at bar: CGRect, bars: [Standing], closed: @escaping () -> Void) {
        let screen = NSScreen.screens.first { $0.frame.intersects(bar) } ?? NSScreen.main
        let frame = screen?.frame ?? .zero
        wallpapers = Wallpapers(config)
        backdrop = Backdrop(config)
        let folder = wallpapers.folder(isDark: Skin.theme.dark)
        let choice = WallpaperChoice(Wallpapers.pictures(in: folder), favorites: config.favorites("wallpaper"), now: ThemeJob.wallpaper)
        model = PickerModel(
            choice, look: config.str("picker", "look"), folder: folder,
            .init(
                apply: { if !Rehearsal.quiet { try ThemeJob.use(wallpaper: $0, filling: true) } }, star: { Bridges.current.star(wallpaper: $0) },
                look: { Bridges.current.use(pickerLook: $0) },
                settings: { Bridges.current.openSettings(PanelRequest.pickerPage) }))
        let free = Standing.free(frame, notch: screen?.safeAreaInsets.top ?? 0, bars)
        stage = PickerStage(
            model, config, screen: frame.size,
            room: free.offsetBy(dx: -frame.minX, dy: -frame.minY), scale: screen?.backingScaleFactor ?? 2)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Kalon wallpapers"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 2)  // the bars are one higher
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = stage
        Rehearsal.hide(self)
        stage.left = closed
    }
    /// What the bar has to hear: the colours of the picture being looked at, or nil when that is over.
    var tried: (Data?) -> Void {
        get { stage.tried }
        set { stage.tried = newValue }
    }
    /// The wallpaper was changed.
    var applied: Bool { model.applied }

    func show() {
        alphaValue = 0
        Rehearsal.unseen ? orderFrontRegardless() : makeKeyAndOrderFront(nil)
        if stage.casts { shade = PickerShade(stage.card.frame.offsetBy(dx: frame.minX, dy: frame.minY), radius: stage.radius, below: self) }
        backdrop.use(on: self)
        stage.arrive()
        PickerCheck.play(self)
    }
    func leave() {
        leaving = true
        ignoresMouseEvents = true
        model.end()
        if let picture = stage.taken {
            DesktopCover.show(picture, on: frame)
            shade?.alphaValue = 0  // the large picture covers it now, and would let it through while it goes
        }
        stage.depart { [self] in
            if let shade {
                removeChildWindow(shade)
                shade.close()
            }
            shade = nil
            orderOut(nil)
            contentView = nil
            // Copies of pictures that are gone would lie around for ever. Light and dark may each have a folder.
            Thumbs(folder: Pictures.folder).keepOnly(Set([true, false].map(wallpapers.folder)).flatMap(Wallpapers.pictures))
        }
    }

    // MARK: the keyboard
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }
    /// The launcher that opened it gives the keyboard back to the last app, and a window manager may do so when the pointer moves.
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in if let self, !leaving, isVisible, !Rehearsal.unseen { makeKey() } }
    }
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
            let order = PickerOrder(key: event.keyCode, letter: event.charactersIgnoringModifiers?.lowercased())
        else { return super.sendEvent(event) }
        if order.repeats || !event.isARepeat { model.obey(order) }
    }
    /// Escape, whichever app has the keyboard.
    func back() { model.obey(.back) }
}
