import Foundation

/// A folder with extension.toml (what it is and what it may do) and main.lua (what it does).
struct Extension: Identifiable {
    let id: String, name: String, version: String, author: String, about: String, icon: String, permissions: [String], settings: [Setting], dir: URL
    init?(_ dir: URL) {
        guard let s = try? String(contentsOf: dir.appendingPathComponent("extension.toml"), encoding: .utf8), let t = try? Toml.parse(s) else { return nil }
        self.dir = dir; id = dir.lastPathComponent; name = t["name"] as? String ?? id; version = t["version"] as? String ?? ""; author = t["author"] as? String ?? ""
        about = t["description"] as? String ?? ""; icon = t["icon"] as? String ?? "puzzlepiece.extension"
        permissions = (t["permissions"] as? [Any] ?? []).compactMap { $0 as? String }; settings = (t["setting"] as? [Table] ?? []).map(Setting.init)
    }
    static func installed(_ id: String, _ dir: URL) -> Extension? { id.contains("/") || id.isEmpty ? nil : Extension(dir.appendingPathComponent("extensions/\(id)")) }
    static func list(_ dir: URL) -> [Extension] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap(Extension.init).sorted { $0.name < $1.name }
    }
    static func explain(_ p: String) -> String {
        ["network": "Use the internet", "commands": "Run other programs on your Mac", "files": "Read your files"][p] ?? p
    }
    var data: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("dbar/\(id)") }
    var log: URL { data.appendingPathComponent("error.log") }

    /// macOS enforces this: whatever was not asked for is refused.
    func sandbox(host: String) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        var r = ["(version 1)", "(allow default)", "(deny file-write*)", "(allow file-write* (subpath \(q(data.path))) (literal \"/dev/null\"))"]
        if !permissions.contains("files") { r += ["(deny file-read-data (subpath \(q(NSHomeDirectory()))) (subpath \"/Volumes\"))", "(allow file-read-data (subpath \(q(dir.path))) (subpath \(q(data.path))) (literal \(q(host))))"] }
        if !permissions.contains("network") { r.append("(deny network*)") }
        if !permissions.contains("commands") {
            r += ["(deny process-exec)", "(allow process-exec (literal \(q(host))))"]
            if permissions.contains("network") { r.append("(allow process-exec (literal \"/bin/sh\") (literal \"/bin/bash\") (literal \"/usr/bin/curl\"))") }
        }
        // Never: controlling other apps, or asking the system to open things on its behalf.
        r += ["(deny appleevent-send)", "(deny lsopen)"]
        return r.joined(separator: "\n")
    }
}
