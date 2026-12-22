import Foundation

/// The looks, palettes and extensions that come with dbar. They live inside the settings app.
enum Shelf {
    static let folder: URL = {
        let own = Bundle.main.resourceURL!.appendingPathComponent("store")
        return FileManager.default.fileExists(atPath: own.path)
            ? own
            : Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("dbar Settings.app/Contents/Resources/store")
    }()

    /// A look or palette name that cannot lead out of its folder.
    static func safe(_ name: String) -> String? { name.isEmpty || name.hasPrefix(".") || name.contains("/") || name.contains("\0") ? nil : name }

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
