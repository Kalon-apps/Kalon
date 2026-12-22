import AppKit

/// Active app.
final class AppSource: Source {
    private var token: Any?
    func start() {
        guard token == nil else { return }
        Store.shared.app = NSWorkspace.shared.frontmostApplication
        token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
            Store.shared.app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication; Store.shared.changed(.app)
        }
    }
    func stop() { if let t = token { NSWorkspace.shared.notificationCenter.removeObserver(t) }; token = nil }
}
