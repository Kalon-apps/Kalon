import AppKit

/// Wakes exactly when the shown time can change: each minute, or each second when seconds are shown.
final class ClockSource: Source {
    static let shared = ClockSource()
    var showsSeconds = false { didSet { if running, showsSeconds != oldValue { tick() } } }
    private var timer: Timer?, wake: WorkspaceWatch?, moved: [Any] = []

    override func start() {
        wake = WorkspaceWatch(NSWorkspace.didWakeNotification) { [weak self] _ in self?.tick() }
        moved = [NSNotification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.tick() }
        }
        tick()
    }
    override func stop() {
        timer?.invalidate()
        timer = nil
        wake = nil
        moved.forEach(NotificationCenter.default.removeObserver)
        moved = []
    }

    private func tick() {
        changed()
        MenuBarIconsSource.shared.awake()
        timer?.invalidate()
        let step = showsSeconds ? 1.0 : 60.0
        let next = (floor(Date().timeIntervalSince1970 / step) + 1) * step
        let timer = Timer(fire: Date(timeIntervalSince1970: next + 0.005), interval: 0, repeats: false) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
