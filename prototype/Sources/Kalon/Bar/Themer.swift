import AppKit

/// Starts `kalon theme` when the settings, the wallpaper or light and dark changed. One at a time; a change meanwhile starts one more.
final class Themer {
    private var watch: FileWatch?, wake: WorkspaceWatch?, job: Child?, again = false, last = "", file: URL?
    private static let store = HomeFolder.real + "/Library/Application Support/com.apple.wallpaper/Store/Index.plist"

    func use(_ config: Config, _ file: URL) {
        self.file = file
        guard !Rehearsal.quiet else { return }
        // macOS tells nobody about a new wallpaper, but it writes it down here. Another desktop may have another one.
        if ThemeJob.makesOwn(config) {
            if watch == nil {
                watchWallpaper()
                wake = WorkspaceWatch(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.look() }
            }
        } else {
            watch = nil
            wake = nil
        }
        guard ThemeJob.isNeeded(config) else { return }
        last = ThemeJob.wallpaper?.path ?? ""
        run()
    }
    private func watchWallpaper() {
        let url = URL(fileURLWithPath: Self.store)
        watch = FileWatch([url, url.deletingLastPathComponent()], delay: 0.6) { [weak self] in
            self?.look()
            self?.watchWallpaper()
        }
    }
    private func look() {
        let now = ThemeJob.wallpaper?.path ?? ""
        if now != last {
            last = now
            run()
        }
    }
    private func run() {
        guard let file, let program = Bundle.main.executablePath else { return }
        if job != nil {
            again = true
            return
        }
        job = Child(.init(program: program, arguments: ["theme", "--config", file.path]), heard: { NSLog("Kalon: %@", String(decoding: $0, as: UTF8.self)) }) {
            [weak self] _ in
            guard let self else { return }
            job = nil
            if again {
                again = false
                run()
            }
        }
    }
}
