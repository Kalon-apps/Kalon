import AppKit
import IOSurface

/// Reads one wallpaper for the whole screen: its small copy at once, and a moment later as sharp as the screen, with the colours it gives.
/// Whatever comes for a picture that is no longer wanted is dropped.
final class WallpaperReader {
    /// The picture, and whether this is the sharp one.
    var shown: (IOSurface, _ sharp: Bool) -> Void = { _, _ in }
    var colors: (Data) -> Void = { _ in }
    /// It is no picture.
    var failed: () -> Void = {}
    /// How long a person has to stay at a picture for the sharp one and its colours. Someone flipping through twenty needs neither.
    var pause = 0.12
    private(set) var url: URL?
    private let config: Config, screen: CGSize, folder: URL, queue = OperationQueue()
    private var waiting: Timer?, started = false

    /// `screen` in pixels.
    init(_ config: Config, screen: CGSize, folder: URL = Pictures.folder) {
        (self.config, self.screen, self.folder) = (config, screen, folder)
        queue.maxConcurrentOperationCount = 1  // each needs a lot of memory for a moment
        queue.qualityOfService = .userInitiated
    }
    /// `now` skips the pause.
    func want(_ new: URL, now: Bool = false) {
        if new != url {
            stop()
            url = new
            let size = CGSize(width: (Pictures.copySize.height * screen.width / screen.height).rounded(), height: Pictures.copySize.height)
            run(new) { [folder] in
                Pictures.copy(of: new, in: folder).flatMap { Pictures.read($0, filling: size) }.flatMap { Pictures.surface($0, size) }
            } then: {
                [weak self] in
                if let image = $0 { self?.shown(image, false) }
            }
        }
        guard !started else { return }
        waiting?.invalidate()
        guard !now else { return start(new) }
        waiting = .scheduledTimer(withTimeInterval: pause, repeats: false) { [weak self] _ in self?.start(new) }
    }
    func stop() {
        waiting?.invalidate()
        queue.cancelAllOperations()
        (url, started) = (nil, false)
    }

    private func start(_ url: URL) {
        started = true
        // The colours first: they are found much sooner, and the small copy looks well for that long.
        if ThemeJob.makesOwn(config) {
            run(url) { [config] in
                ThemeJob.colors(of: url, config)
            } then: { [weak self] in
                if let colors = $0 { self?.colors(colors) }
            }
        }
        run(url) { [screen] in
            Pictures.read(url, filling: screen).flatMap { Pictures.surface($0, screen) }
        } then: { [weak self] in
            if let image = $0 { self?.shown(image, true) } else { self?.failed() }
        }
    }
    private func run<Result>(_ url: URL, _ work: @escaping () -> Result?, then: @escaping (Result?) -> Void) {
        let job = BlockOperation()
        job.addExecutionBlock { [weak self, weak job] in
            guard job?.isCancelled == false else { return }
            let result = autoreleasepool(invoking: work)
            malloc_zone_pressure_relief(nil, 0)  // what reading took goes back to macOS at once
            DispatchQueue.main.async { if self?.url == url, job?.isCancelled != true { then(result) } }
        }
        queue.addOperation(job)
    }
}
