import AppKit
import Testing

@testable import Kalon

@Suite struct SmallWallpapers {
    let home = Home("")
    private func paint(_ color: NSColor, _ name: String) throws -> URL {
        let image = NSImage(size: NSSize(width: 900, height: 600), flipped: false) {
            color.setFill()
            $0.fill()
            return true
        }
        let url = home.folder.appendingPathComponent(name)
        try #require(image.tiffRepresentation).write(to: url)
        return url
    }
    private func red(_ image: CGImage) -> Bool { (NSBitmapImageRep(cgImage: image).colorAt(x: 5, y: 5)?.redComponent ?? 0) > 0.6 }
    init() { #expect(Project.ready) }

    @Test func eachIsMadeOnceAndAgainWhenThePictureChanges() throws {
        let kept = home.folder.appendingPathComponent("kept")
        let url = try paint(.red, "a.tiff")
        let first = try #require(Thumbs.image(url, in: kept))
        #expect(first.width == 400 && red(first))
        let file = Thumbs.kept(url, in: kept)
        #expect(FileManager.default.fileExists(atPath: file.path))
        try Data(contentsOf: paint(.blue, "b.tiff")).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 5)], ofItemAtPath: url.path)
        let second = try #require(Thumbs.image(url, in: kept))
        #expect(Thumbs.kept(url, in: kept) != file && !red(second))
        #expect(Thumbs.image(home.file, in: kept) == nil)  // not a picture
    }
    @Test func whatIsNoLongerNeededGoes() async throws {
        let kept = home.folder.appendingPathComponent("kept")
        let (a, b) = (try paint(.red, "a.tiff"), try paint(.blue, "b.tiff"))
        for url in [a, b] { _ = Thumbs.image(url, in: kept) }
        Thumbs(folder: kept).keepOnly([a])
        for _ in 0..<40 where FileManager.default.fileExists(atPath: Thumbs.kept(b, in: kept).path) { try await Task.sleep(for: .milliseconds(25)) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: kept.path) == [Thumbs.kept(a, in: kept).lastPathComponent])
    }
}
