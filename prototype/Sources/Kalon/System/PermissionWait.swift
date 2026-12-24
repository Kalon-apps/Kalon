import Foundation

/// Tells when a permission that was missing is there. Most people allow it only after Kalon has started, and macOS
/// tells nobody. It looks again and again only while the permission is missing.
final class PermissionWait {
    private var timer: Timer?
    var waits: Bool { timer != nil }

    init(every seconds: TimeInterval = 3, given: @escaping () -> Bool, _ came: @escaping () -> Void) {
        guard !given() else { return }
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] timer in
            guard given() else { return }
            timer.invalidate()
            self?.timer = nil
            came()
        }
        timer.tolerance = seconds / 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    deinit { timer?.invalidate() }
}
