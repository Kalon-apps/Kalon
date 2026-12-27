import AppKit

/// What zooming has to know about the Mac: the pointer, the screen, and the time. The tests have their own.
protocol ZoomSenses: AnyObject {
    /// All screens together, from the upper left corner of the first one.
    var screen: CGRect { get }
    /// The point of the picture that is under the pointer.
    var pointer: CGPoint { get }
    /// Whether the person wants less movement.
    var still: Bool { get }
    var now: Double { get }
    /// Tells when the pointer was moved, and how far, and when nobody can press a shortcut any more.
    func start(moved: @escaping (CGSize) -> Void, away: @escaping () -> Void)
    /// Listens to nothing any more, and drops a frame that was asked for.
    func stop()
    /// Once, when the screen is next drawn. Another wish before that takes the place of the first.
    func nextFrame(_ work: @escaping () -> Void)
    func after(_ seconds: Double, _ work: @escaping () -> Void)
    /// Holds everything up. Only for the end of the program.
    func sleep(_ seconds: Double)
}

/// Everything here is made by `start` and gone after `stop`.
final class MacSenses: ZoomSenses {
    private var listeners: [Any] = [], watch: WorkspaceWatch?, lock: NSObjectProtocol?, link: CADisplayLink?, work: (() -> Void)?

    var screen: CGRect { NSScreen.screens.compactMap(\.displayBounds).reduce(CGRect.null) { $0.union($1) } }
    var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var now: Double { CACurrentMediaTime() }

    func start(moved: @escaping (CGSize) -> Void, away: @escaping () -> Void) {
        stop()
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        func push(_ event: NSEvent) { moved(CGSize(width: event.deltaX, height: event.deltaY)) }
        // The first hears the pointer over other apps, the second over Kalon's own windows.
        listeners = [
            NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: push),
            NSEvent.addLocalMonitorForEvents(matching: kinds) {
                push($0)
                return $0
            },
        ].compactMap { $0 }
        watch = WorkspaceWatch(NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification) {
            _ in away()
        }
        lock = DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in away() }
    }
    func stop() {
        listeners.forEach(NSEvent.removeMonitor)
        listeners = []
        watch = nil
        lock.map(DistributedNotificationCenter.default().removeObserver)
        lock = nil
        link?.invalidate()
        (link, work) = (nil, nil)
    }

    func nextFrame(_ work: @escaping () -> Void) {
        self.work = work
        if link == nil {
            let pointer = NSEvent.mouseLocation
            link = (NSScreen.screens.first { $0.frame.holds(pointer: pointer) } ?? .main)?.displayLink(target: self, selector: #selector(draw))
            link?.add(to: .main, forMode: .common)
        }
        link?.isPaused = false
    }
    /// With nothing to do it goes to sleep, so a pointer at rest costs nothing.
    @objc private func draw() {
        let due = work
        work = nil
        if let due { due() } else { link?.isPaused = true }
    }

    func after(_ seconds: Double, _ work: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work) }
    func sleep(_ seconds: Double) { usleep(UInt32(seconds * 1_000_000)) }
}
extension NSScreen {
    fileprivate var displayBounds: CGRect? { (deviceDescription[.init("NSScreenNumber")] as? NSNumber).map { CGDisplayBounds($0.uint32Value) } }
}
