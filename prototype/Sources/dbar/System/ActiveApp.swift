import AppKit

/// The app you are working in.
final class ActiveAppSource: Source {
    static let shared = ActiveAppSource()
    @Published private(set) var app: NSRunningApplication?
    private var watch: WorkspaceWatch?

    override func start() {
        app = NSWorkspace.shared.frontmostApplication
        watch = WorkspaceWatch(NSWorkspace.didActivateApplicationNotification) { [weak self] in
            self?.app = $0
            self?.changed()
        }
    }
    override func stop() { watch = nil }
}

/// Hears about every app that starts or ends, for as long as it is kept.
///
/// The launch notification of macOS leaves out apps without a Dock icon, which is what most menu bar apps are.
final class AppWatch {
    private var token: NSKeyValueObservation?
    init(started: @escaping ([NSRunningApplication]) -> Void = { _ in }, ended: @escaping ([NSRunningApplication]) -> Void = { _ in }) {
        token = NSWorkspace.shared.observe(\.runningApplications, options: [.new, .old]) { _, change in
            let new = change.newValue ?? []
            let old = change.oldValue ?? []
            DispatchQueue.main.async {
                if !new.isEmpty { started(new) }
                if !old.isEmpty { ended(old) }
            }
        }
    }
}

/// Hears about apps coming to the front, changes of Space and waking up, for as long as it is kept.
final class WorkspaceWatch {
    private let tokens: [Any]
    init(_ names: Notification.Name..., heard: @escaping (NSRunningApplication?) -> Void) {
        tokens = names.map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) {
                heard($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            }
        }
    }
    deinit { tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver) }
}
