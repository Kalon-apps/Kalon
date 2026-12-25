import Foundation

/// The person's home folder. A check may use another one, so that nothing real is touched.
enum HomeFolder {
    static let real = NSHomeDirectory()
    static var path = ProcessInfo.processInfo.environment["KALON_HOME"] ?? real
    static func full(_ path: String) -> URL { URL(fileURLWithPath: path.hasPrefix("~") ? self.path + path.dropFirst() : path) }
    /// Where a copy of a file belongs in one of Kalon's own folders: under the same path as in the home folder.
    static func copy(of url: URL, in folder: String) -> URL {
        let home = full("~").standardizedFileURL.path + "/", path = url.standardizedFileURL.path
        return full("~/Library/Application Support/Kalon/\(folder)")
            .appendingPathComponent(path.hasPrefix(home) ? String(path.dropFirst(home.count)) : String(path.drop { $0 == "/" }))
    }
    /// Things Kalon can make again at any time.
    static var cache: URL { full("~/Library/Caches/Kalon") }
}
