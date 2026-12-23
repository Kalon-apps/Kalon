import Foundation

/// The person's home folder. A check may use another one, so that nothing real is touched.
enum HomeFolder {
    static let real = NSHomeDirectory()
    static var path = ProcessInfo.processInfo.environment["KALON_HOME"] ?? real
    static func full(_ path: String) -> URL { URL(fileURLWithPath: path.hasPrefix("~") ? self.path + path.dropFirst() : path) }
    /// Things dbar can make again at any time.
    static var cache: URL { full("~/Library/Caches/dev.dbar") }
}
