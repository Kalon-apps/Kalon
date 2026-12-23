import AppKit

/// The picker's window. It lies above all other windows and below the bar, so the desktop seems to be empty except for the bar,
/// which wears the colours of the picture meanwhile.
final class WallpaperPicker: NSPanel {
    private let model: PickerModel, stage: PickerStage
    private var leaving = false

    init(_ config: Config, bar: CGRect, edge: String, closed: @escaping () -> Void) {
        let screen = NSScreen.screens.first { $0.frame.intersects(bar) } ?? NSScreen.main
        let frame = screen?.frame ?? .zero
        let wallpapers = Wallpapers(config)
        let folder = wallpapers.folder(isDark: Skin.theme.dark)
        let choice = WallpaperChoice(Wallpapers.pictures(in: folder), favorites: config.favorites("wallpaper"), now: ThemeJob.wallpaper)
        model = PickerModel(
            choice, folder: folder, apply: { if !Rehearsal.quiet { try ThemeJob.use(wallpaper: $0) } }, star: { Bridges.current.star(wallpaper: $0) })
        let bar = bar.offsetBy(dx: -frame.minX, dy: -frame.minY)
        stage = PickerStage(
            model, config, screen: frame.size,
            room: PickerStage.room(on: CGRect(origin: .zero, size: frame.size), notch: screen?.safeAreaInsets.top ?? 0, bar: bar, edge: edge),
            scale: screen?.backingScaleFactor ?? 2)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "dbar wallpapers"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 2)  // the bar is one higher
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = stage
        Rehearsal.hide(self)
        model.left = closed
    }
    /// What the bar has to hear: the colours of the picture in sight.
    var previewed: (Data) -> Void {
        get { stage.previewed }
        set { stage.previewed = newValue }
    }
    /// The wallpaper was changed.
    var applied: Bool { model.applied }

    func show() {
        Rehearsal.unseen ? orderFrontRegardless() : makeKeyAndOrderFront(nil)
        stage.arrive()
    }
    func leave() {
        leaving = true
        ignoresMouseEvents = true
        stage.leave { [self] in
            orderOut(nil)
            contentView = nil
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
        model.obey(order)
    }
}
