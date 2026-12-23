import AppKit

/// How evenly a page of the settings app moves when it is pushed with two fingers and let go: `--glide WIDTH HEIGHT`.
/// The window has to be on screen for that, so it is nearly clear, and clicks go through it.
/// `ScrollCheck` times our own work for each step. This one times what arrives on the screen: at 120 frames a second, one every 8.3 ms.
final class GlideCheck {
    private let scroll: NSScrollView
    private var clock: DispatchSourceTimer?
    private var moves: [(time: Double, y: Double)] = []
    private init(_ scroll: NSScrollView) { self.scroll = scroll }

    static func run(_ window: NSWindow, _ size: NSSize) {
        window.setFrame(NSRect(origin: .zero, size: size), display: true)
        window.alphaValue = 0.02
        window.ignoresMouseEvents = true
        window.level = .floating
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let scroll = window.contentView.flatMap(ScrollCheck.find) else {
                print("nothing scrolls here")
                exit(1)
            }
            GlideCheck(scroll).start()
        }
    }
    /// One event of a trackpad. `phase`: 1 fingers down, 2 moving, 4 up. `gliding`: 1 begins, 2 goes on, 3 ends.
    static func push(_ scroll: NSScrollView, _ distance: Double, phase: Int64 = 0, gliding: Int64 = 0) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(distance), wheel2: 0, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: distance)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: distance)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: gliding)
        event.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        NSEvent(cgEvent: event).map(scroll.scrollWheel)
    }
    /// Down and up twice, with a rest after each.
    private func start() {
        typealias Step = (distance: Double, phase: Int64, gliding: Int64)
        var steps: [Step?] = []
        for way in [-1.0, 1, -1, 1] {
            steps.append((way * 2, 1, 0))
            for n in 1...24 { steps.append((way * Double(4 + n), 2, 0)) }
            steps.append((0, 4, 0))
            var speed = 26.0
            steps.append((way * speed, 0, 1))
            while speed > 0.6 {
                speed *= 0.955
                steps.append((way * speed, 0, 2))
            }
            steps.append((0, 0, 3))
            steps += Array(repeating: nil, count: 60)
        }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [self] _ in
            moves.append((CACurrentMediaTime(), scroll.contentView.bounds.minY))
        }
        var rest = steps[...]
        // An ordinary timer is late too often to say anything about the page.
        let clock = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        clock.schedule(deadline: .now(), repeating: 1.0 / 120, leeway: .nanoseconds(0))
        clock.setEventHandler { [self] in
            guard let step = rest.popFirst() else { report() }
            if let step { Self.push(scroll, step.distance, phase: step.phase, gliding: step.gliding) }
        }
        clock.resume()
        self.clock = clock
    }
    private func report() -> Never {
        let end = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
        let gaps = zip(moves, moves.dropFirst()).filter { $0.y != $1.y && $1.time - $0.time < 0.15 }.map { ($1.time - $0.time) * 1000 }.sorted()
        let beyond = moves.filter { $0.y < -0.5 || $0.y > end + 0.5 }.count
        // Where it moves by less than a point at a time, a frame without a move is right.
        let seen = zip(moves, moves.dropFirst()).filter { abs($1.y - $0.y) >= 2 && (0.0125..<0.15).contains($1.time - $0.time) }.count
        if gaps.isEmpty {
            print("did not move")
        } else {
            print(
                String(
                    format: "%4d frames, usually %.1f ms apart, slowest tenth %.1f, worst %.1f, late: %d; past an end: %d", gaps.count, gaps[gaps.count / 2],
                    gaps[gaps.count * 9 / 10], gaps.last ?? 0, seen, beyond))
        }
        exit(0)
    }
}
