import AppKit

/// The place at the notch where files can wait. Its window is there only while something is being dragged or waits;
/// otherwise there is just one listener that hears about dragging.
final class NotchShelf {
    private var listeners: [Any] = [], catcher: Catcher?, lip: Lip?, config: Config?, theme: Theme?, mark = 0, looked = Date.distantPast, judged = false,
        watch: Timer?
    private let files = HeldFiles.shared, board = NSPasteboard(name: .drag)

    func use(_ config: Config, _ theme: Theme) {
        self.config = config
        self.theme = theme
        guard config.flag("shelf", "enabled") else {
            listeners.forEach(NSEvent.removeMonitor)
            listeners = []
            catcher?.close()
            catcher = nil
            showLip()
            return
        }
        if listeners.isEmpty, !Rehearsal.quiet {
            listeners = [
                NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                    self.map {
                        $0.mark = $0.board.changeCount
                        $0.judged = false
                    }
                },
                NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in self?.dragged() },
            ].compactMap { $0 }
        }
        files.read()
        showLip()
    }
    /// Moving a window or selecting text drags too. Only a new entry on the drag clipboard means that something is being carried.
    private func dragged() {
        guard !judged, Date().timeIntervalSince(looked) > 0.08 else { return }
        looked = Date()
        guard board.changeCount != mark else { return }
        judged = true
        if HeldFiles.canTake(board) { open() }
    }
    func open() {
        guard catcher == nil, let theme else { return }
        lip?.orderOut(nil)
        lip = nil
        // Promised files may arrive long after the drop, when another pocket may be open: only the drop closes this one.
        // Whether AirDrop can take this is asked now, once, and only because something is carried.
        let airDrop = config.map { AirDrop.offered(board, $0) } == true
        catcher = Catcher(theme, airDrop: airDrop, { BarApp.shared.held(.add($0)) }, send: { AirDrop.hand($0) { BarApp.shared.panels.airDrop($0) } }) { [weak self] in
            self?.close()
        }
        watch = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            if NSEvent.pressedMouseButtons & 1 == 0, !Rehearsal.quiet { self?.close() }
        }
    }
    private func close() {
        watch?.invalidate()
        watch = nil
        catcher?.leave()
        catcher = nil
        showLip()
    }

    /// The thin edge under the notch that says something waits there.
    func showLip() {
        let wanted = config?.flag("shelf", "enabled") == true && !files.paths.isEmpty && catcher == nil && !Self.isCovered
        guard wanted, let theme else {
            lip?.orderOut(nil)
            lip = nil
            return
        }
        if lip == nil {
            lip = Lip { [weak self] in
                if let lip = self?.lip { BarApp.shared.panels.toggle("shelf", under: lip.frame, beside: BarApp.shared.standing) }
            }
        }
        lip?.show(files.paths.count, theme.color(theme.dark ? "primary" : "inverse_primary"))  // on black, whatever the theme
    }

    private static var isCovered: Bool { screen?.number.map(WorkspaceSource.shared.covered.contains) == true }
    private static var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }
    /// Where it hangs on a screen without a notch: from the middle of the top edge, or from the lowest bar there, whose middle it must not cover.
    static func plain(_ screen: NSRect, bar: NSRect?) -> NSRect { NSRect(x: screen.midX - 30, y: bar?.minY ?? screen.maxY, width: 60, height: 0) }
    /// The notch, or the same place on a screen without one.
    static var place: NSRect {
        let screen = screen
        let all = screen?.frame ?? .zero
        guard let left = screen?.auxiliaryTopLeftArea, let right = screen?.auxiliaryTopRightArea, let high = screen?.safeAreaInsets.top else {
            let above = BarApp.shared.bars.filter { $0.position == "top" && $0.screen == screen }.map(\.panel.frame)
            return plain(all, bar: above.min { $0.minY < $1.minY })
        }
        return NSRect(x: left.maxX, y: all.maxY - high, width: right.minX - left.maxX, height: high)
    }
    fileprivate class Window: NSPanel {
        init(_ name: String, _ frame: NSRect, overFilms: Bool) {
            super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            title = name
            isOpaque = false
            backgroundColor = .clear
            hasShadow = false
            hidesOnDeactivate = false
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, overFilms ? .fullScreenAuxiliary : .fullScreenNone]
            Rehearsal.hide(self)
        }
        override func constrainFrameRect(_ frame: NSRect, to: NSScreen?) -> NSRect { frame }
    }
    /// Hangs from the top edge: square above, round below, with small curves into the edge.
    static func shape(_ box: NSRect, _ radius: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let flare = min(8, radius)
        func to(_ x: CGFloat, _ y: CGFloat, _ cornerX: CGFloat, _ cornerY: CGFloat) {
            path.curve(to: NSPoint(x: x, y: y), controlPoint: NSPoint(x: cornerX, y: cornerY))
        }
        let left = box.minX + flare
        let right = box.maxX - flare
        path.move(to: NSPoint(x: box.minX, y: box.maxY))
        to(left, box.maxY - flare, left, box.maxY)
        path.line(to: NSPoint(x: left, y: box.minY + radius))
        to(left + radius, box.minY, left, box.minY)
        path.line(to: NSPoint(x: right - radius, y: box.minY))
        to(right, box.minY + radius, right, box.minY)
        path.line(to: NSPoint(x: right, y: box.maxY - flare))
        to(box.maxX, box.maxY, right, box.maxY)
        path.close()
        return path
    }
}

/// Grows out of the notch while something is carried, and catches it.
private final class Catcher: NotchShelf.Window {
    init(
        _ theme: Theme, airDrop: Bool, _ caught: @escaping ([String]) -> Void, send: @escaping ([String]) -> Void, dropped: @escaping () -> Void
    ) {
        let full = Pocket.frame(NotchShelf.place, airDrop: airDrop)
        super.init("Kalon shelf", full, overFilms: true)
        contentView = Pocket(theme, airDrop: airDrop, caught, send: send, dropped: dropped)
        alphaValue = 0
        setFrame(full.insetBy(dx: 60, dy: 0).offsetBy(dx: 0, dy: 40), display: true)
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.22
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.1, 0.3, 1)
            animator().alphaValue = 1
            animator().setFrame(full, display: true)
        }
    }
    func leave() {
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.15
            animator().alphaValue = 0
        }) { self.orderOut(nil) }
    }
}

/// A click anywhere on the notch opens the shelf.
private final class Lip: NotchShelf.Window {
    init(_ press: @escaping () -> Void) {
        super.init("Kalon shelf edge", .zero, overFilms: false)
        contentView = Edge(press)
    }
    func show(_ count: Int, _ color: NSColor) {
        let notch = NotchShelf.place
        let edge = contentView as! Edge
        edge.count = count
        edge.color = color
        setFrame(NSRect(x: notch.minX - 8, y: notch.minY - 9, width: notch.width + 16, height: notch.height + 9), display: true)
        orderFrontRegardless()
    }
    private final class Edge: NSView {
        var count = 0 {
            didSet {
                needsDisplay = true
                setAccessibilityLabel(count == 1 ? "One file is waiting" : "\(count) files are waiting")
            }
        }
        var color = NSColor.white
        private var over = false { didSet { needsDisplay = true } }
        private let press: () -> Void
        init(_ press: @escaping () -> Void) {
            self.press = press
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
        override func mouseEntered(with: NSEvent) { over = true }
        override func mouseExited(with: NSEvent) { over = false }
        override func mouseUp(with: NSEvent) { press() }
        override func accessibilityPerformPress() -> Bool {
            press()
            return true
        }
        override func draw(_: NSRect) {
            NSColor.black.setFill()
            NotchShelf.shape(bounds, 11).fill()
            color.setFill()
            let dots = min(count, 5)
            let size: CGFloat = over ? 5 : 4
            let step: CGFloat = 9
            let start = bounds.midX - CGFloat(dots - 1) * step / 2  // one dot for each file, five at most
            for dot in 0..<dots { NSBezierPath(ovalIn: NSRect(x: start + CGFloat(dot) * step - size / 2, y: 4.5 - size / 2, width: size, height: size)).fill() }
        }
    }
}

/// What grows out of the notch: the shelf's own field, and beside it AirDrop's when that can take what is carried.
final class Pocket: NSView {
    enum Field { case keep, airDrop }
    private static let below: CGFloat = 62, beside: CGFloat = 100
    private let theme: Theme, airDrop: Bool, caught: ([String]) -> Void, send: ([String]) -> Void, dropped: () -> Void
    private(set) var over: Field? { didSet { if over != oldValue { needsDisplay = true } } }
    init(
        _ theme: Theme, airDrop: Bool, _ caught: @escaping ([String]) -> Void, send: @escaping ([String]) -> Void, dropped: @escaping () -> Void
    ) {
        (self.theme, self.airDrop, self.caught, self.send, self.dropped) = (theme, airDrop, caught, send, dropped)
        super.init(frame: .zero)
        registerForDraggedTypes(HeldFiles.kinds)
        autoresizingMask = [.width, .height]
    }
    required init?(coder: NSCoder) { nil }

    /// Hangs from the middle of the notch. AirDrop's field is added at the right, so the shelf's is where it always is.
    static func frame(_ notch: NSRect, airDrop: Bool) -> NSRect {
        let wide = max(330, notch.width + 130)
        return NSRect(x: notch.midX - wide / 2, y: notch.minY - below, width: wide + (airDrop ? beside : 0), height: notch.height + below)
    }
    static func fields(width: CGFloat, airDrop: Bool) -> (keep: NSRect, airDrop: NSRect?) {
        let keep = NSRect(x: 20, y: 10, width: width - 40 - (airDrop ? beside : 0), height: below - 16)
        return (keep, airDrop ? NSRect(x: keep.maxX + 10, y: keep.minY, width: beside - 10, height: keep.height) : nil)
    }
    /// Only AirDrop's own corner is AirDrop's. Everywhere else in the pocket is the shelf.
    private func field(_ drag: NSDraggingInfo) -> Field {
        let spot = convert(drag.draggingLocation, from: nil)
        return airDrop && spot.x > Self.fields(width: bounds.width, airDrop: true).keep.maxX + 5 && spot.y < Self.below ? .airDrop : .keep
    }
    override func draggingEntered(_ drag: NSDraggingInfo) -> NSDragOperation {
        over = field(drag)
        return .copy
    }
    override func draggingUpdated(_ drag: NSDraggingInfo) -> NSDragOperation { draggingEntered(drag) }
    override func draggingExited(_: NSDraggingInfo?) { over = nil }
    override func performDragOperation(_ drag: NSDraggingInfo) -> Bool {
        defer { dropped() }
        return field(drag) == .airDrop ? AirDrop.take(drag.draggingPasteboard, send) : HeldFiles.take(drag.draggingPasteboard, caught)
    }

    override func draw(_: NSRect) {
        NSColor.black.setFill()
        NotchShelf.shape(bounds, 22).fill()
        let fields = Self.fields(width: bounds.width, airDrop: airDrop)
        let keep = draw(box: fields.keep, lit: over == .keep)
        let words = text(over == .keep ? "Let go" : "Drop here to keep", keep, size: 13)
        let icon = Icons.image("tray.and.arrow.down", size: 15, color: keep, solid: true)
        let start = fields.keep.midX - (words.size().width + 24) / 2
        if let icon { icon.draw(in: NSRect(x: start, y: fields.keep.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height)) }
        words.draw(at: NSPoint(x: start + 24, y: fields.keep.midY - words.size().height / 2))
        guard let box = fields.airDrop else { return }
        let tint = draw(box: box, lit: over == .airDrop)
        let name = text("AirDrop", tint, size: 11)
        if let icon = Icons.image("dot.radiowaves.left.and.right", size: 15, color: tint, solid: true) {
            icon.draw(in: NSRect(x: box.midX - icon.size.width / 2, y: box.midY + 8 - icon.size.height / 2, width: icon.size.width, height: icon.size.height))
        }
        name.draw(at: NSPoint(x: box.midX - name.size().width / 2, y: box.minY + 6))
    }
    /// A dashed box, and the colour for what stands in it.
    private func draw(box rect: NSRect, lit: Bool) -> NSColor {
        let box = NSBezierPath(roundedRect: rect, xRadius: 13, yRadius: 13)
        NSColor.white.withAlphaComponent(lit ? 0.2 : 0.08).setFill()
        box.fill()
        box.lineWidth = 1
        box.setLineDash([4, 4], count: 2, phase: 0)
        NSColor.white.withAlphaComponent(lit ? 0.7 : 0.25).setStroke()
        box.stroke()
        return NSColor.white.withAlphaComponent(lit ? 1 : 0.75)
    }
    private func text(_ words: String, _ color: NSColor, size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
    }
}
