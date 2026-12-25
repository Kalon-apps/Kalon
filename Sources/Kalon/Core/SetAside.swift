import Foundation

/// A theme of the person's own waits here while Kalon's stands in its place, and is given back on switching off.
/// It waits in Kalon's own folder: an app such as Zed reads every file in its themes folder, whatever it is called.
enum SetAside {
    static func place(_ url: URL) -> URL { HomeFolder.copy(of: url, in: "before-themes") }
    /// Version 0.0.1 left it beside the theme.
    static func beside(_ url: URL) -> URL { url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".before-kalon") }

    /// Where it is now, if there is one.
    static func found(_ url: URL) -> URL? { [place(url), beside(url)].first(where: isThere) }
    /// Also for a link that leads nowhere from here.
    static func isThere(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }

    static func put(_ url: URL) throws { try move(url, to: place(url)) }
    static func giveBack(_ url: URL) throws { if let from = found(url) { try move(from, to: url) } }
    /// One that still lies beside its theme comes here.
    static func collect(_ url: URL) throws { if found(url) == beside(url) { try move(beside(url), to: place(url)) } }

    private static func move(_ from: URL, to: URL) throws {
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: from, to: to)
    }
}
