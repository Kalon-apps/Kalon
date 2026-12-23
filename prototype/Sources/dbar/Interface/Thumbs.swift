import AppKit
import CryptoKit

/// Small versions of the wallpapers. Making one means reading a picture of several megabytes, so each is made once and kept.
final class Thumbs: ObservableObject {
    /// Not published: each tile hears about its own picture, so the page does not draw itself again for every one that arrives.
    private(set) var images: [URL: CGImage] = [:]
    private var waiting: [URL: [(CGImage) -> Void]] = [:]
    private let folder: URL
    private let queue = OperationQueue()
    init(folder: URL = HomeFolder.cache.appendingPathComponent("wallpapers")) {
        self.folder = folder
        queue.maxConcurrentOperationCount = 4  // more would only fill the memory: each holds a whole picture for a moment
        queue.qualityOfService = .userInitiated
    }

    func want(_ url: URL, _ done: @escaping (CGImage) -> Void) {
        if let image = images[url] { return done(image) }
        waiting[url, default: []].append(done)
        guard waiting[url]?.count == 1 else { return }
        queue.addOperation { [weak self, folder] in
            let image = Self.image(url, in: folder)
            DispatchQueue.main.async {
                guard let self else { return }
                self.images[url] = image
                let all = self.waiting.removeValue(forKey: url) ?? []
                if let image { all.forEach { $0(image) } }
            }
        }
    }
    /// Lets go of the pictures nobody looks at any more. On the disk they stay.
    func forget(except near: Set<URL>) { images = images.filter { near.contains($0.key) } }
    /// Removes what was kept of pictures that are gone or have changed.
    func keepOnly(_ urls: [URL]) {
        queue.addOperation { [folder] in
            let wanted = Set(urls.map { Self.kept($0, in: folder).lastPathComponent })
            let files = FileManager.default
            for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where !wanted.contains(name) {
                try? files.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    static func image(_ url: URL, in folder: URL) -> CGImage? {
        let kept = kept(url, in: folder)
        if let source = CGImageSourceCreateWithURL(kept as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        {
            return image
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 400,
                ] as CFDictionary)
        else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
            try? data.write(to: kept, options: .atomic)
        }
        return image
    }
    /// The name says which picture it is and when it was last changed, so an old one is never shown for a new picture.
    static func kept(_ url: URL, in folder: URL) -> URL {
        let facts = try? FileManager.default.attributesOfItem(atPath: url.real.path)
        let changed = (facts?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let words = "\(url.path)|\(changed)|\(facts?[.size] as? Int ?? 0)"
        return folder.appendingPathComponent(SHA256.hash(data: Data(words.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg")
    }
}
