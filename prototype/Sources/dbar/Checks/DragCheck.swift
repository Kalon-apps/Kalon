import AppKit

/// How dragging feels in the settings app, without a window anyone sees: `--drag "X Y X Y" WIDTH HEIGHT PICTURE`, counted from the top left.
/// It says how long the main thread worked for each step of the pointer, and takes a picture on the way and one at the end.
enum DragCheck {
    static func run(_ window: NSWindow, _ words: String, _ size: NSSize, _ picture: String) {
        let way = words.split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
        guard way.count == 4 else { return print("--drag \"X Y X Y\" WIDTH HEIGHT PICTURE") }
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        window.setContentSize(size)
        window.orderFrontRegardless()
        var times: [Double] = []
        func send(_ kind: NSEvent.EventType, _ share: CGFloat) {
            let spot = NSPoint(x: way[0] + (way[2] - way[0]) * share, y: (window.contentView?.bounds.height ?? 0) - (way[1] + (way[3] - way[1]) * share))
            let start = CACurrentMediaTime()
            NSApp.postEvent(
                NSEvent.mouseEvent(
                    with: kind, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: true)
            if let event = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            times.append((CACurrentMediaTime() - start) * 1000)
        }
        func photo(_ name: String) {
            guard let view = window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: picture + name + ".png"))
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            send(.leftMouseDown, 0)
            for step in 1...60 {
                send(.leftMouseDragged, CGFloat(step) / 60)
                try? await Task.sleep(for: .milliseconds(8))
            }
            try? await Task.sleep(for: .milliseconds(400))
            photo("-on-the-way")
            send(.leftMouseUp, 1)
            let sorted = times.sorted()
            print(
                String(format: "%d steps, usual %.1f ms, worst %.1f ms, letting go %.1f ms", times.count, sorted[sorted.count / 2], sorted.last!, times.last!))
            try? await Task.sleep(for: .milliseconds(600))
            photo("-dropped")
            exit(0)
        }
    }
}
