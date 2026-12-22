import AppKit

/// Clock. Wakes exactly when the shown text can change: each minute, or each second if seconds are shown.
final class ClockSource: Source {
    static var showsSeconds = false
    private var timer: Timer?, token: Any?
    func start() {
        if token == nil {
            token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.tick() }
        }
        tick()
    }
    private func tick() {
        Store.shared.changed(.clock); timer?.invalidate()
        let step = Self.showsSeconds ? 1.0 : 60.0, now = Date().timeIntervalSince1970
        timer = Timer(fire: Date(timeIntervalSince1970: (floor(now / step) + 1) * step + 0.005), interval: 0, repeats: false) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }
    func stop() { timer?.invalidate(); timer = nil; if let t = token { NSWorkspace.shared.notificationCenter.removeObserver(t) }; token = nil }
}
