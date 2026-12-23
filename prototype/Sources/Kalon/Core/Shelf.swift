import Foundation

/// The looks, palettes and extensions that come with Kalon. They live inside the settings app.
enum Shelf {
    static let folder: URL = {
        let own = Bundle.main.resourceURL!.appendingPathComponent("store")
        return FileManager.default.fileExists(atPath: own.path)
            ? own
            : Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Kalon Settings.app/Contents/Resources/store")
    }()

    /// A look or palette name that cannot lead out of its folder.
    static func safe(_ name: String) -> String? { name.isEmpty || name.hasPrefix(".") || name.contains("/") || name.contains("\0") ? nil : name }

    /// The names of all looks or palettes, the person's own and those that come with Kalon.
    static func names(_ kind: String, _ ending: String, in folders: [URL]) -> [String] {
        let all = folders.flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0.appendingPathComponent(kind).path)) ?? [] }
        return Set(all.filter { $0.hasSuffix(".\(ending)") }.map { String($0.dropLast(ending.count + 1)) }).sorted()
    }

    /// Copies one thing into the settings folder unless it is there already. false when there is no such thing.
    @discardableResult static func take(_ path: String, into folder: URL) -> Bool {
        let files = FileManager.default
        let target = folder.appendingPathComponent(path)
        if path.split(separator: "/").contains("..") { return false }
        if files.fileExists(atPath: target.path) { return true }
        try? files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? files.copyItem(at: Self.folder.appendingPathComponent(path), to: target)) != nil
    }
}
