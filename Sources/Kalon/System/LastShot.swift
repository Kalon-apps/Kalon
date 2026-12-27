import AppKit

/// The last screenshot, as `kalon-record` told of it: where it was saved, and whether it was copied.
struct LastShot {
    var file: URL?, copied = false
    /// Saved nowhere, it is kept here until the next one, so that it can be dragged out of the panel.
    var kept: URL?

    /// What the person hears when it is done, or nil when there is none.
    var news: String? {
        guard let file else { return copied ? "Copied to the clipboard." : nil }
        return (copied ? "Copied, and saved in " : "Saved in ") + (file.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath + "."
    }

    /// The settings of the extension that are about screenshots. The others are about films.
    static let settings: Set<String> = ["after", "delay", "shots"]
    /// Those settings as the program's words.
    static func words(_ value: (String) -> String?) -> [String] {
        let after = value("after") ?? "copy and save"
        return [
            "shot=yes", "delay=\(value("delay")?.split(separator: " ").first.flatMap { Int($0) } ?? 0)", "copy=\(after == "save" ? "no" : "yes")",
            "save=\(after == "copy" ? "no" : "yes")", "folder=\(value("shots") ?? "~/Desktop")",
        ]
    }
}
