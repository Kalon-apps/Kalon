import Foundation

extension URL {
    /// The place itself, with every link followed. The system's own version leaves "/private" out, which a sandbox does not accept.
    var real: URL {
        guard let path = realpath(path, nil) else { return resolvingSymlinksInPath() }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path))
    }
}

/// A person's own text file, read and written with care: "cannot read" is never taken for "empty", links stay links,
/// and nothing changed elsewhere in the meantime is overwritten.
struct SettingsFile {
    let url: URL
    init(_ url: URL) { self.url = url }

    enum Problem: LocalizedError {
        case unreadable(String)
        case changed
        case unwritable(String)
        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "\(name) cannot be read, so it was left alone. It may hold a character that is not UTF-8 text."
            case .changed: "The file was changed by another program at the same moment. Nothing was overwritten."
            case .unwritable(let why): "The change could not be saved: \(why)"
            }
        }
    }

    /// The text, or nothing when the file does not exist yet.
    func read() throws -> String {
        let target = url.real
        guard FileManager.default.fileExists(atPath: target.path) else { return "" }
        guard let data = try? Data(contentsOf: target), let text = String(data: data, encoding: .utf8) else { throw Problem.unreadable(url.lastPathComponent) }
        return text
    }
    /// `old` is the text this change was made from.
    func write(_ new: String, over old: String) throws {
        guard try read() == old else { throw Problem.changed }
        guard new != old else { return }
        let target = url.real
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(new.utf8).write(to: target, options: .atomic)
        } catch { throw Problem.unwritable(error.localizedDescription) }
        DistributedNotificationCenter.default().postNotificationName(Self.changed, object: target.path, userInfo: nil, deliverImmediately: true)
    }
    /// Told by Kalon's own programs, so that a click in the settings shows in the bar at once. Other programs only change the file.
    static let changed = Notification.Name("kalon.changed")
    /// Changes one setting. A table inside another is written "widget.tray".
    func put(_ table: String, _ key: String, _ value: Any) throws { try edit { TomlEdit.set($0, table.components(separatedBy: "."), key, value) } }
    /// Reads, changes and writes in one go.
    func edit(_ change: (String) -> String) throws {
        let old = try read()
        try write(change(old), over: old)
    }
}
