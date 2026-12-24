import Foundation

/// Folders that are not the same on every Mac, and that the app itself knows: {obsidian} is every vault's settings folder,
/// {firefox} and {zen} the profile in use.
enum Places {
    static func expand(_ path: String) -> [String] {
        for (word, find) in [("{obsidian}", vaults), ("{firefox}", { profile("Firefox") }), ("{zen}", { profile("zen") })] where path.hasPrefix(word) {
            return find().map { $0 + path.dropFirst(word.count) }
        }
        return [path]
    }
    private static func text(_ path: String) -> String? { try? String(contentsOf: HomeFolder.full(path), encoding: .utf8) }
    /// Obsidian's own list of vaults. Of a vault only its ".obsidian" folder is ever looked at.
    private static func vaults() -> [String] {
        guard let data = text("~/Library/Application Support/obsidian/obsidian.json")?.data(using: .utf8),
            let list = (try? JSONSerialization.jsonObject(with: data) as? Table)?["vaults"] as? Table
        else { return [] }
        return list.values.compactMap { ($0 as? Table)?["path"] as? String }.map { $0 + "/.obsidian" }.filter { FileManager.default.fileExists(atPath: $0) }
            .sorted()
    }
    /// profiles.ini names the profile this copy of the browser opens, under [Install…].
    private static func profile(_ browser: String) -> [String] {
        let folder = "~/Library/Application Support/\(browser)"
        var install = false
        for line in (text(folder + "/profiles.ini") ?? "").components(separatedBy: .newlines) {
            if line.hasPrefix("[") { install = line.hasPrefix("[Install") }
            guard install, line.hasPrefix("Default=") else { continue }
            let path = String(line.dropFirst("Default=".count))
            return [path.hasPrefix("/") ? path : folder + "/" + path]
        }
        return []
    }
}
