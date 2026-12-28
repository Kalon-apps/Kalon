import AppKit

enum HeldAct: Codable, Equatable {
    case add([String])
    case remove([String])
    case clear
    /// Puts the files that were copied, in any file manager, on the shelf.
    case paste
}

/// The files waiting at the notch. They stay where they are on disk; only a note of where is kept, so a restart loses none.
/// Things that were never files, such as a picture from a web page, are saved in a folder of Kalon's own.
final class HeldFiles: Source {
    static let shared = HeldFiles()
    static var notes: URL { HomeFolder.full("~/Library/Application Support/Kalon/held-files.json") }
    static var folder: URL { HomeFolder.full("~/Library/Application Support/Kalon/held") }
    @Published private(set) var paths: [String] = []
    /// Says that something could not be kept.
    var told: (_ title: String, _ words: String) -> Void = { Notifications.shared.deliver(Note(app: "Kalon", title: $0, body: $1)) }
    /// How long a promised file may take before that is said. One look, and no clock that keeps running.
    static var patience: TimeInterval = 60

    var clipboard = NSPasteboard.general

    func read() {
        if Rehearsal.quiet { return }
        load((try? Data(contentsOf: Self.notes)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
    }
    /// Files that were moved or deleted since are left out.
    func load(_ all: [String]) { paths = all.filter { FileManager.default.fileExists(atPath: $0) } }
    func perform(_ act: HeldAct) {
        if act == .paste { return paste() }
        let before = paths
        switch act {
        case .add(let new): load(new.filter { !paths.contains($0) } + paths)
        case .remove(let old): load(paths.filter { !old.contains($0) })
        case .clear: paths = []
        case .paste: return
        }
        guard paths != before else { return }
        defer { changed() }
        if Rehearsal.quiet { return }
        // A saved copy is of no use once nobody holds it. It goes to the Trash, in case it is.
        for path in before where !paths.contains(path) && URL(fileURLWithPath: path).deletingLastPathComponent().path == Self.folder.path { discard(path) }
        try? FileManager.default.createDirectory(at: Self.notes.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(paths).write(to: Self.notes, options: .atomic)
    }
    private func paste() {
        let files = clipboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if files.isEmpty { return told("Nothing to put on the shelf", "There are no copied files on the clipboard.") }
        perform(.add(files.map(\.path)))
    }
    /// So that they can be pasted into a chat or a folder. They stay on the shelf.
    func copy(_ files: [String]) {
        guard !files.isEmpty else { return }
        clipboard.clearContents()
        clipboard.writeObjects(files.map { URL(fileURLWithPath: $0) as NSURL })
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
            receive(promises, into: folder) { done([$0]) }
            return true
        }
        let png = board.data(forType: .png) ?? board.data(forType: .tiff).flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        if let png { return save(png, "Picture", "png", "picture", done) }
        if let link = board.string(forType: .URL), link.hasPrefix("http"),
            let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": link], format: .xml, options: 0)
        {
            return save(data, URL(string: link)?.host() ?? "Link", "webloc", "link", done)
        }
        if let text = board.string(forType: .string), !text.isEmpty { return save(Data(text.utf8), String(text.prefix(30)), "txt", "text", done) }
        shared.told("Not put on the shelf", "What you dropped could not be read.")
        return false
    }
    /// Asks for promised files. They arrive when they arrive: `done` for each that does, a word for each that does not.
    /// `all` runs once every one of them has answered.
    static func receive(
        _ promises: [NSFilePromiseReceiver], into folder: URL, failed title: String = "Not put on the shelf", _ done: @escaping (String) -> Void,
        all: @escaping () -> Void = {}
    ) {
        var answers = [[String]](repeating: [], count: promises.count)
        func expected(_ index: Int) -> Int { max(1, promises[index].fileNames.count) }  // the names are known only once asked
        for (index, promise) in promises.enumerated() {
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in
                let names = promise.fileNames
                let name = url.lastPathComponent == folder.lastPathComponent ? (names.count == 1 ? names[0] : nil) : url.lastPathComponent
                answers[index].append(name ?? "")
                if error == nil { done(url.path) } else { shared.told(title, "\(name.map { "“\($0)”" } ?? "A dropped file") did not arrive.") }
                if promises.indices.allSatisfy({ answers[$0].count >= expected($0) }) { all() }
            }
        }
        // One that never answers would leave the person waiting for nothing.
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) {
            for (index, promise) in promises.enumerated() where answers[index].count < expected(index) {
                let name = promise.fileNames.first { !answers[index].contains($0) }
                shared.told("Still waiting", "\(name.map { "“\($0)”" } ?? "A dropped file") has not arrived yet.")
            }
        }
    }
    private static func save(_ data: Data, _ name: String, _ kind: String, _ what: String, _ done: ([String]) -> Void) -> Bool {
        let base = name.contains(where: { $0.isLetter || $0.isNumber }) ? Palette.title(name) : what.capitalized
        var url = folder.appendingPathComponent("\(base).\(kind)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(number).\(kind)")
            number += 1
        }
        guard (try? data.write(to: url)) != nil else {
            shared.told("Not put on the shelf", "The \(what) could not be saved.")
            return false
        }
        done([url.path])
        return true
    }
}
