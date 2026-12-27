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
        catcher = Catcher(theme, { BarApp.shared.held(.add($0)) }) { [weak self] in self?.close() }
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
    fileprivate static func shape(_ box: NSRect, _ radius: CGFloat) -> NSBezierPath {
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
    init(_ theme: Theme, _ caught: @escaping ([String]) -> Void, dropped: @escaping () -> Void) {
        let notch = NotchShelf.place
        let full = NSRect(
            x: notch.midX - max(330, notch.width + 130) / 2, y: notch.minY - 62, width: max(330, notch.width + 130), height: notch.maxY - notch.minY + 62)
        super.init("Kalon shelf", full, overFilms: true)
        contentView = Pocket(theme, below: 62, caught, dropped: dropped)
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

    private final class Pocket: NSView {
        private let theme: Theme, below: CGFloat, caught: ([String]) -> Void, dropped: () -> Void
        private var over = false { didSet { needsDisplay = true } }
        init(_ theme: Theme, below: CGFloat, _ caught: @escaping ([String]) -> Void, dropped: @escaping () -> Void) {
            self.theme = theme
            self.below = below
            self.caught = caught
            self.dropped = dropped
            super.init(frame: .zero)
            registerForDraggedTypes(HeldFiles.kinds)
            autoresizingMask = [.width, .height]
        }
        required init?(coder: NSCoder) { nil }
        override func draggingEntered(_: NSDraggingInfo) -> NSDragOperation {
            over = true
            return .copy
        }
        override func draggingExited(_: NSDraggingInfo?) { over = false }
        override func performDragOperation(_ drag: NSDraggingInfo) -> Bool {
            defer { dropped() }
            return HeldFiles.take(drag.draggingPasteboard, caught)
        }
        override func draw(_: NSRect) {
            NSColor.black.setFill()
            NotchShelf.shape(bounds, 22).fill()
            let box = NSBezierPath(roundedRect: NSRect(x: 20, y: 10, width: bounds.width - 40, height: below - 16), xRadius: 13, yRadius: 13)
            let tint = NSColor.white.withAlphaComponent(over ? 1 : 0.75)
            NSColor.white.withAlphaComponent(over ? 0.2 : 0.08).setFill()
            box.fill()
            box.lineWidth = 1
            box.setLineDash([4, 4], count: 2, phase: 0)
            NSColor.white.withAlphaComponent(over ? 0.7 : 0.25).setStroke()
            box.stroke()
            let text = NSAttributedString(
                string: over ? "Let go" : "Drop here to keep", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: tint])
            let size = text.size()
            let icon = Icons.image("tray.and.arrow.down", size: 15, color: tint, solid: true)
            let start = bounds.midX - (size.width + 24) / 2
            let middle = 10 + (below - 16) / 2
            if let icon { icon.draw(in: NSRect(x: start, y: middle - icon.size.height / 2, width: icon.size.width, height: icon.size.height)) }
            text.draw(at: NSPoint(x: start + 24, y: middle - size.height / 2))
        }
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
