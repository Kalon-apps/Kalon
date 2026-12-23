import AppKit

/// For checking a copy of the bar without touching the running one: `--do "panel.control; wait; click clock 50 left"`.
/// Steps run two seconds after the start and then every two seconds, or KALON_PACE seconds, in this copy only.
enum Rehearsal {
    /// A copy that is being checked stays behind everything, so nobody at the computer is disturbed.
    static let quiet = ProcessInfo.processInfo.environment["KALON_REHEARSAL"] != nil
    /// The tests make real windows too, and keep only those out of sight.
    static var unseen = quiet
    /// "banners": this copy stays hidden, but does read and move the real banners of macOS.
    static let banners = ProcessInfo.processInfo.environment["KALON_REHEARSAL"] == "banners"
    static func hide(_ window: NSWindow) {
        guard unseen else { return }
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 4)  // below the wallpaper
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = true
    }

    /// Says when something happened in a hidden copy, for measuring.
    static func mark(_ words: String) {
        if quiet { FileHandle.standardError.write(Data("\(words) \(CACurrentMediaTime() * 1000)\n".utf8)) }
    }

    static func play(_ script: String) {
        let pace = ProcessInfo.processInfo.environment["KALON_PACE"].flatMap(Double.init) ?? 2
        for (index, step) in script.components(separatedBy: ";").map({ $0.trimmingCharacters(in: .whitespaces) }).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(index) * pace) { perform(step.components(separatedBy: " ")) }
        }
    }
    private static func perform(_ step: [String]) {
        switch (step[0], step.count) {
        case ("wait", _), ("none", _): break
        case ("popup", _): PopUpKind.find(step.count > 1 ? step[1] : "volume")?.content().map { PopUps.shared.show($0) }
        case ("toast", _):
            Notifications.shared.deliver(
                Note(
                    app: step.count > 1 ? step[1] : "Mail", path: "/System/Applications/\(step.count > 1 ? step[1] : "Mail").app", title: "Ada Lovelace",
                    body: "The engine is ready. Shall we meet at four and go over the notes together?", buttons: ["Reply", "Mark as Read"]))
        case ("catch", _): BarApp.shared.shelf.open()
        case ("hold", _): BarApp.shared.held(.add(step.dropFirst().map { String($0) }))
        case ("close", _): BarApp.shared.panels.close()
        case ("click", 4):  // "side/clock" is the clock in the bar called side
            let words = step[1].split(separator: "/").map(String.init)
            let bar = BarApp.shared.bars.first { words.count > 1 ? $0.name == words[0] : words[0] == "bar" || $0.widgets.contains { $0.name == words[0] } }
            (bar ?? BarApp.shared.bars.first)?.rehearse(words.last ?? "", at: Double(step[2]) ?? 50, step[3])
        default: Actions.perform(step.joined(separator: " "))
        }
    }
}

extension Bar {
    /// Sends a real mouse event through the window, at a percentage along a widget. "enter" and "leave" are the pointer passing.
    fileprivate func rehearse(_ name: String, at percent: Double, _ button: String) {
        let views = subviews.compactMap { $0 as? WidgetGroup }
        let widgets = views.flatMap(\.widgets).filter { $0.name == name }
        if button == "enter" || button == "leave" {
            let event = NSEvent.enterExitEvent(
                with: button == "enter" ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
            let hit: [NSView] = (name == "bar" ? [self] : []) + views.filter { $0.name == name } + widgets
            hit.forEach { button == "enter" ? $0.mouseEntered(with: event) : $0.mouseExited(with: event) }
            return
        }
        guard let widget = widgets.first else { return }
        let box = widget.bounds
        let spot = widget.convert(
            look.vertical ? NSPoint(x: box.midX, y: box.height * percent / 100) : NSPoint(x: box.width * percent / 100, y: box.midY), to: nil)
        for kind: NSEvent.EventType in button == "right" ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(
                NSEvent.mouseEvent(
                    with: kind, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }
}
