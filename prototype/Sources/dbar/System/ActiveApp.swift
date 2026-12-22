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

/// Hears about apps starting, stopping and coming to the front, for as long as it is kept.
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
