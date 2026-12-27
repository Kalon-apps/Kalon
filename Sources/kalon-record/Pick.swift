import AppKit

/// The dimmed layer on one screen on which a region is drawn, or a window pointed at.
final class PickView: NSView {
    enum Mode { case region, window }
    let mode: Mode
    /// For a screenshot: letting go of the mouse takes the region at once.
    let shot: Bool
    /// The region, or the window under the pointer, in this view.
    var box: CGRect? { didSet { needsDisplay = true } }
    var accent = NSColor.controlAccentColor
    /// A window the pointer is over: its number and where it is in this view.
    var under: (CGPoint) -> (CGWindowID, CGRect)? = { _ in nil }
    var picked: (CGRect?, CGWindowID?) -> Void = { _, _ in }
    var left: () -> Void = {}
    var began: () -> Void = {}
    private var from: CGPoint?, window_: CGWindowID?

    init(_ mode: Mode, shot: Bool = false, frame: CGRect) {
        (self.mode, self.shot) = (mode, shot)
        super.init(frame: frame)
    }
    required init?(coder _: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: mode == .region ? .crosshair : .pointingHand) }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    /// The last region, given as the display counts. Where the display has since become smaller there may be nothing of it left.
    func restore(_ part: CGRect) { box = Self.usable(flipped(part, in: bounds.height).intersection(bounds)) }
    /// A frame too small to see is none.
    private static func usable(_ box: CGRect) -> CGRect? { !box.isNull && box.width >= 16 && box.height >= 16 ? box : nil }

    override func mouseMoved(with event: NSEvent) { point(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with _: NSEvent) { if mode == .window { box = nil } }
    func point(at spot: CGPoint) {
        guard mode == .window else { return }
        let found = under(spot)
        (window_, box) = (found?.0, found?.1)
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let spot = convert(event.locationInWindow, from: nil)
        guard mode == .region else {
            point(at: spot)
            return
        }
        began()
        (from, box) = (spot, nil)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let from else { return }
        drag(from: from, to: convert(event.locationInWindow, from: nil))
    }
    func drag(from: CGPoint, to: CGPoint) {
        box = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y)).intersection(bounds).integral
    }
    override func mouseUp(with _: NSEvent) {
        let drawn = from != nil
        from = nil
        if mode == .window, let window_ { picked(box, window_) }
        guard mode == .region else { return }
        box = box.flatMap(Self.usable)  // a click, not a frame
        if shot, drawn, let box { picked(box, nil) }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: left()  // Esc
        case 36, 76: if mode == .region, let box = box.flatMap(Self.usable) { picked(box, nil) }  // Return
        default: break
        }
    }

    override func draw(_: NSRect) {
        NSColor.black.withAlphaComponent(0.32).setFill()
        bounds.fill()
        if let box {
            if mode == .region {
                NSColor.clear.setFill()
                box.fill(using: .copy)
                // Not quite nothing, or clicks would fall through to what is behind.
                NSColor.black.withAlphaComponent(0.01).setFill()
                box.fill(using: .sourceOver)
            } else {
                accent.withAlphaComponent(0.25).setFill()
                box.fill(using: .sourceOver)
            }
            accent.setStroke()
            let edge = NSBezierPath(rect: box.insetBy(dx: -1, dy: -1))
            edge.lineWidth = 2
            edge.stroke()
        }
        label()
    }
    /// What to do, and how large the frame is.
    var words: String {
        switch (mode, box) {
        case (.window, _): "Click a window to \(shot ? "take a screenshot of" : "record") it.   Esc to leave"
        case (_, nil): "Drag a frame.   Esc to leave"
        case (_, let box?): "\(Int(box.width)) × \(Int(box.height))   \(shot ? "Release to take a screenshot" : "Return to record")   Esc to leave"
        }
    }
    /// Those words, below the frame, or inside it when there is no room below.
    private func label() {
        let text = NSAttributedString(
            string: words, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white])
        let size = text.size()
        let pill = CGSize(width: size.width + 24, height: size.height + 12)
        var spot = CGPoint(x: bounds.midX - pill.width / 2, y: bounds.maxY - pill.height - 44)  // near the top, clear of most windows
        if mode == .region, let box {
            spot = CGPoint(x: box.midX - pill.width / 2, y: box.minY - pill.height - 10)
            if spot.y < 8 { spot.y = box.minY + 10 }
        }
        spot.x = min(max(spot.x, 8), bounds.maxX - pill.width - 8)
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: CGRect(origin: spot, size: pill), xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(at: CGPoint(x: spot.x + 12, y: spot.y + 6))
    }
}

/// From a frame on a screen (counted from its bottom left) to the part of the display (counted from its top left), and back.
func flipped(_ box: CGRect, in height: CGFloat) -> CGRect { CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height) }

/// The last region, as "display x y width height" in the display's points.
enum LastRegion {
    static func read(_ path: String?) -> (CGDirectDisplayID, CGRect)? {
        guard let path, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let n = text.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
        guard n.count == 5, n.allSatisfy(\.isFinite), n[0] >= 0, n[0] < 4e9, n[3] >= 16, n[4] >= 16 else { return nil }
        return (CGDirectDisplayID(n[0]), CGRect(x: n[1], y: n[2], width: n[3], height: n[4]))
    }
    static func keep(_ display: CGDirectDisplayID, _ box: CGRect, at path: String?) {
        guard let path else { return }
        try? "\(display) \(box.minX) \(box.minY) \(box.width) \(box.height)\n".write(toFile: path, atomically: true, encoding: .utf8)
    }
}

private final class PickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Shows the layer on every screen and reports what was chosen: nil when it was left.
final class Picker {
    private var panels: [NSPanel] = []
    private var done: ((Target?) -> Void)?

    func show(_ mode: PickView.Mode, shot: Bool = false, remember: String?, _ done: @escaping (Target?) -> Void) {
        self.done = done
        let last = LastRegion.read(remember)
        var views: [PickView] = []
        for screen in NSScreen.screens {
            guard let display = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let view = PickView(mode, shot: shot, frame: CGRect(origin: .zero, size: screen.frame.size))
            if mode == .region, let last, last.0 == display { view.restore(last.1) }
            view.under = { Self.window(at: $0, on: display, height: screen.frame.height) }
            view.began = { views.forEach { $0.box = nil } }
            view.left = { [weak self] in self?.close(nil) }
            view.picked = { [weak self] box, window in
                if let window {
                    self?.close(.window(window))
                } else if let box {
                    let part = flipped(box, in: screen.frame.height)
                    LastRegion.keep(display, part, at: remember)
                    self?.close(.region(display, part))
                }
            }
            views.append(view)
            let panel = PickPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.acceptsMouseMovedEvents = true
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        let front = Self.keyed(views, under: panels.firstIndex { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }).map { panels[$0] }
        front?.makeKey()
        front?.makeFirstResponder(front?.contentView)
        if panels.isEmpty { close(nil) }
    }
    /// Which of the screens' layers gets the keys: the one that shows the last region, so that Return records it, else the one under the pointer.
    static func keyed(_ views: [PickView], under: Int?) -> Int? { views.firstIndex { $0.box != nil } ?? under ?? (views.isEmpty ? nil : 0) }
    func close(_ chosen: Target?) {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        let tell = done
        done = nil
        tell?(chosen)
    }

    /// The frontmost ordinary window under this point of a display's layer.
    private static func window(at spot: CGPoint, on display: CGDirectDisplayID, height: CGFloat) -> (CGWindowID, CGRect)? {
        let origin = CGDisplayBounds(display).origin
        let point = CGPoint(x: origin.x + spot.x, y: origin.y + height - spot.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in list {
            guard window[kCGWindowLayer as String] as? Int == 0, window[kCGWindowOwnerPID as String] as? Int32 != getpid(),
                window[kCGWindowAlpha as String] as? Double ?? 1 > 0, let number = window[kCGWindowNumber as String] as? CGWindowID,
                let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                bounds.contains(point)
            else { continue }
            let here = CGRect(x: bounds.minX - origin.x, y: bounds.minY - origin.y, width: bounds.width, height: bounds.height)
            return (number, flipped(here, in: height))
        }
        return nil
    }
}
