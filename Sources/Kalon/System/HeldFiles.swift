import AppKit

enum HeldAct: Codable, Equatable {
    case add([String])
    case remove([String])
    case clear
}

/// The files waiting at the notch. They stay where they are on disk; only a note of where is kept, so a restart loses none.
/// Things that were never files, such as a picture from a web page, are saved in a folder of Kalon's own.
final class HeldFiles: Source {
    static let shared = HeldFiles()
    static var notes: URL { HomeFolder.full("~/Library/Application Support/Kalon/held-files.json") }
    static var folder: URL { HomeFolder.full("~/Library/Application Support/Kalon/held") }
    @Published private(set) var paths: [String] = []

    func read() {
        if Rehearsal.quiet { return }
        load((try? Data(contentsOf: Self.notes)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
    }
    /// Files that were moved or deleted since are left out.
    func load(_ all: [String]) { paths = all.filter { FileManager.default.fileExists(atPath: $0) } }
    func perform(_ act: HeldAct) {
        let before = paths
        switch act {
        case .add(let new): load(new.filter { !paths.contains($0) } + paths)
        case .remove(let old): load(paths.filter { !old.contains($0) })
        case .clear: paths = []
        }
        guard paths != before else { return }
        defer { changed() }
        if Rehearsal.quiet { return }
        // A saved copy is of no use once nobody holds it. It goes to the Trash, in case it is.
        for path in before where !paths.contains(path) && URL(fileURLWithPath: path).deletingLastPathComponent().path == Self.folder.path { discard(path) }
        try? FileManager.default.createDirectory(at: Self.notes.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(paths).write(to: Self.notes, options: .atomic)
    }
    /// Later, because the app it was dropped on may still be reading it.
    private func discard(_ path: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            if !self.paths.contains(path) { try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil) }
        }
    }

    // MARK: what was dropped
    /// Marks a drag that began in Kalon itself.
    static let own = NSPasteboard.PasteboardType("dev.kalon.held")
    static let kinds: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .png, .tiff, .string] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }
    static func canTake(_ board: NSPasteboard) -> Bool {
        let types = board.types ?? []
        return !types.contains(own) && kinds.contains { types.contains($0) }
    }
    /// Files as they are; otherwise promised files, a picture, a link or some text, each saved as a file.
    static func take(_ board: NSPasteboard, _ done: @escaping ([String]) -> Void) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            done(urls.map(\.path))
            return true
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in if error == nil { done([url.path]) } }
            }
            return true
        }
        let png = board.data(forType: .png) ?? board.data(forType: .tiff).flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        if let png { return save(png, "Picture", "png", done) }
        if let link = board.string(forType: .URL), link.hasPrefix("http"),
            let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": link], format: .xml, options: 0)
        {
            return save(data, URL(string: link)?.host() ?? "Link", "webloc", done)
        }
        if let text = board.string(forType: .string), !text.isEmpty { return save(Data(text.utf8), String(text.prefix(30)), "txt", done) }
        return false
    }
    private static func save(_ data: Data, _ name: String, _ kind: String, _ done: ([String]) -> Void) -> Bool {
        let base = Palette.title(name)
        var url = folder.appendingPathComponent("\(base).\(kind)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(number).\(kind)")
            number += 1
        }
        guard (try? data.write(to: url)) != nil else { return false }
        done([url.path])
        return true
    }
}
