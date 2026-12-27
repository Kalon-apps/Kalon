import SwiftUI

/// The row "picture": a picture the extension keeps in its own data folder, such as the last screenshot.
struct FeedPicture: View {
    /// Without something to do it is a picture and no button.
    let file: File, text: String, press: (() -> Void)?
    var body: some View {
        Group {
            if let press {
                Button(action: press) { Sheet(file: file).equatable() }.buttonStyle(Pressed(depth: 0.98)).help(text)
            } else {
                Sheet(file: file).equatable().accessibilityElement().accessibilityAddTraits(.isImage)
            }
        }.accessibilityLabel(text).frame(maxWidth: .infinity)
    }

    /// Which picture it is, and in which state. An extension may write into its folder, so nothing there is followed anywhere else:
    /// the file is opened by name, never through a link, and has to be a PNG of a sensible size.
    struct File: Equatable {
        private let path: String, changed: timespec, bytes: Int64, number: UInt64
        static func == (a: File, b: File) -> Bool {
            a.path == b.path && a.bytes == b.bytes && a.number == b.number && a.changed.tv_sec == b.changed.tv_sec && a.changed.tv_nsec == b.changed.tv_nsec
        }
        /// nil when there is no such picture.
        init?(_ name: String, of widget: String) {
            guard name.hasSuffix(".png"), let name = Shelf.safe(name), let widget = Shelf.safe(widget) else { return nil }
            path = Extension.data(of: widget).appendingPathComponent(name).path
            guard let (file, facts) = Self.open(path) else { return nil }
            defer { try? file.close() }
            guard (try? file.read(upToCount: 8)) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { return nil }
            (changed, bytes, number) = (facts.st_mtimespec, facts.st_size, facts.st_ino)
        }
        private static func open(_ path: String) -> (FileHandle, stat)? {
            let number = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard number >= 0 else { return nil }
            let file = FileHandle(fileDescriptor: number, closeOnDealloc: true)
            var facts = stat()
            // A second name for a file somewhere else is a link too.
            guard fstat(number, &facts) == 0, facts.st_mode & S_IFMT == S_IFREG, facts.st_nlink == 1, facts.st_size < 10_000_000 else { return nil }
            return (file, facts)
        }
        var image: CGImage? {
            guard let (file, _) = Self.open(path), let data = try? file.readToEnd(), let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return nil
            }
            return CGImageSourceCreateThumbnailAtIndex(
                source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1120] as CFDictionary)
        }
    }

    /// Only the file counts here, so it is read again when that has changed, and not whenever the panel is drawn.
    private struct Sheet: View, Equatable {
        let file: File
        var body: some View {
            if let image = file.image {
                let size = CGSize(width: image.width, height: image.height)
                let shape = RoundedRectangle(cornerRadius: 8)
                Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(size, contentMode: .fit)
                    // As wide as there is room, but never blurred by making it larger, and at most 196 points high, so that the screen of a Mac fills the width.
                    .frame(maxWidth: min(size.width, 196 * size.width / size.height))
                    .clipShape(shape).overlay(shape.strokeBorder(ink("outline_variant"))).contentShape(shape)
            }
        }
    }
}
