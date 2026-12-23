import AppKit

/// Reads the pictures around the chosen one: large enough for the whole screen, and the colours each would give. All of it in the background.
final class WallpaperDrawings {
    /// The large ones, for the few that are wanted now.
    private(set) var images: [URL: CGImage] = [:]
    var ready: (URL) -> Void = { _ in }
    var found: (Data, URL) -> Void = { _, _ in }
    private let config: Config, screen: CGSize, queue = OperationQueue()
    private var jobs: [URL: Operation] = [:], coloured: Set<URL> = []

    /// `screen` in pixels.
    init(_ config: Config, screen: CGSize) {
        self.config = config
        self.screen = screen
        queue.maxConcurrentOperationCount = 2  // each holds a whole picture for a moment
        queue.qualityOfService = .userInitiated
    }
    /// The first of these is needed most. What was asked for before and is not in the list is dropped.
    func want(_ urls: [URL]) {
        images = images.filter { urls.contains($0.key) }
        for (url, job) in jobs where !urls.contains(url) {
            job.cancel()
            jobs[url] = nil
        }
        for url in urls where images[url] == nil && jobs[url] == nil { start(url) }
        for (url, job) in jobs { job.queuePriority = url == urls.first ? .veryHigh : .normal }
    }
    func stop() {
        want([])
        (ready, found) = ({ _ in }, { _, _ in })
    }

    private func start(_ url: URL) {
        let wantsColours = ThemeJob.makesOwn(config) && coloured.insert(url).inserted
        let job = BlockOperation()
        job.addExecutionBlock { [weak self, weak job, config, screen] in
            let colours = wantsColours ? ThemeJob.colors(of: url, config) : nil
            let image = job?.isCancelled == false ? Self.image(url, filling: screen) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                if let colours { self.found(colours, url) }
                guard let job, self.jobs[url] === job else { return }
                self.jobs[url] = nil
                self.images[url] = image
                self.ready(url)
            }
        }
        // One that is dropped before it began never reads its colours.
        job.completionBlock = { [weak self, weak job] in
            guard wantsColours, job?.isCancelled == true else { return }
            DispatchQueue.main.async { self?.coloured.remove(url) }
        }
        jobs[url] = job
        queue.addOperation(job)
    }
    /// Large enough to fill the screen, but never more than a sharp eye needs.
    static func image(_ url: URL, filling screen: CGSize) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let wide = facts[kCGImagePropertyPixelWidth] as? Double, let high = facts[kCGImagePropertyPixelHeight] as? Double, wide > 0, high > 0
        else { return nil }
        let turned = (facts[kCGImagePropertyOrientation] as? Int ?? 1) > 4  // the camera was held upright
        let size = turned ? CGSize(width: high, height: wide) : CGSize(width: wide, height: high)
        let scale = min(1, max(screen.width / size.width, screen.height / size.height))
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(4096, max(size.width, size.height) * scale),
            ] as CFDictionary)
    }
}
