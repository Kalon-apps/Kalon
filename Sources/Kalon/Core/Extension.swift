import Foundation

/// A folder with extension.toml (what it is and what it may do) and main.lua (what it does).
struct Extension: Identifiable {
    let id: String, name: String, version: String, author: String, about: String, words: String, icon: String, permissions: [String], settings: [Setting], dir: URL
    /// The version of the "kalon" table it was written for.
    let needs: Int
    static let interface = 1
    /// Where it goes when somebody switches it on, as its author suggests. After that it is where the person puts it.
    let place: Place
    enum Place: String { case bar, control }
    init?(_ dir: URL) {
        guard let s = try? String(contentsOf: dir.appendingPathComponent("extension.toml"), encoding: .utf8), let t = try? Toml.parse(s) else { return nil }
        self.dir = dir
        id = dir.lastPathComponent
        name = t["name"] as? String ?? id
        version = t["version"] as? String ?? ""
        author = t["author"] as? String ?? ""
        about = t["description"] as? String ?? ""
        words = t["words"] as? String ?? ""  // what else a search finds it by
        icon = t["icon"] as? String ?? "puzzlepiece.extension"
        permissions = (t["permissions"] as? [Any] ?? []).compactMap { $0 as? String }
        needs = Int(min(max(t["needs"] as? Double ?? 1, 0), 1e9))  // any number may stand there, and Int() ends the program for some
        place = (t["place"] as? String).flatMap(Place.init) ?? .bar
        settings = (t["setting"] as? [Table] ?? []).map(Setting.init)
    }
    static func installed(_ id: String, _ dir: URL) -> Extension? { Shelf.safe(id) == nil ? nil : Extension(dir.appendingPathComponent("extensions/\(id)")) }
    static func list(_ dir: URL) -> [Extension] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap(Extension.init).sorted { $0.name < $1.name }
    }
    static func explain(_ p: String) -> String {
        [
            "network": "Use the internet", "commands": "Run other programs on your Mac", "files": "Read your files", "music": "See which song is playing",
            "system": "See how busy your Mac is", "recording": "Take screenshots and record your screen when you click",
        ][p] ?? p
    }
    static func symbol(_ permission: String) -> String {
        ["network": "globe", "commands": "terminal", "files": "folder", "music": "music.note", "system": "cpu", "recording": "record.circle"][permission] ?? "questionmark"
    }
    var data: URL { Self.data(of: id) }
    static func data(of id: String) -> URL { HomeFolder.full("~/Library/Application Support/Kalon/\(id)") }
    /// Written by the bar, so not where the extension could put a link in its place.
    var log: URL { HomeFolder.full("~/Library/Logs/Kalon/\(id).log") }
    /// Where its files really are, also when the settings folder is a link into a dotfiles folder.
    var folder: URL { dir.real }
    /// Changes when its code does, so an edit is picked up.
    var stamp: String {
        (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("main.lua").path)[.modificationDate] as? Date).map {
            "\($0.timeIntervalSince1970)"
        } ?? ""
    }

    // MARK: what it may do
    static let knownPermissions = ["network", "commands", "files", "music", "system", "recording"]
    private static let approvals = UserDefaults(suiteName: "dev.kalon.extensions")
    /// What the person agreed to. An update that asks for more has to ask again.
    var approved: Set<String> { Set(Self.approvals?.stringArray(forKey: id) ?? []) }
    func approve() { Self.approvals?.set(permissions, forKey: id) }
    func forgetApproval() { Self.approvals?.removeObject(forKey: id) }
    static func mayRecord(_ id: String) -> Bool { approvals?.stringArray(forKey: id)?.contains("recording") == true }

    /// What it says instead of running, when it may not or cannot run yet.
    var missing: Feed? {
        if needs > Self.interface {
            return Feed(icon: "arrow.up.circle", panel: [["type": "text", "text": "\(name) needs a newer Kalon"]])
        }
        let new = Set(permissions).subtracting(approved)
        guard !new.isEmpty else { return nil }
        return Feed(
            icon: "hand.raised",
            panel: [["type": "text", "text": "\(name) asks for your OK"]] + new.sorted().map { ["type": "note", "text": Self.explain($0)] } + [
                ["type": "button", "text": "Decide in Settings…", "action": "settings.extensions"]
            ])
    }

    /// macOS enforces this. Everything is refused except what an extension needs to run and what was agreed to.
    func sandbox(host: String) -> String {
        func path(_ url: URL) -> String { "(subpath \(Self.quoted(url.real.path)))" }
        // By name, never by where it leads: an extension might have put a link in its place.
        let data = data.deletingLastPathComponent().real.appendingPathComponent(id).path
        let mine = "(subpath \(Self.quoted(data)))"
        let host = URL(fileURLWithPath: host).real.path
        let program = "(literal \(Self.quoted(host)))"
        let own = "\(path(dir)) \(mine)"
        var rules = ["(version 1)"]
        if permissions.contains("commands") {
            // Other programs need far too much to list, so here everything is allowed except what matters most.
            rules += ["(allow default)", "(deny file-write*)", ##"(allow file-write* (regex #"^/private/(tmp|var/folders/[^/]+/[^/]+/T)/sh-thd[^/]*$"))"##]  // the temporary files a shell makes for text inside a script
            if !permissions.contains("files") { rules += ["(deny file-read-data (subpath \(Self.quoted(NSHomeDirectory()))) (subpath \"/Volumes\"))"] }
            if !permissions.contains("network") { rules.append("(deny network*)") }
        } else {
            rules += [
                "(deny default)", "(import \"system.sb\")", "(allow process-exec \(program))", "(allow file-read-metadata)",
                "(allow file-read* (subpath \"/usr/share\") (subpath \"/private/var/db/timezone\"))",
            ]
            if permissions.contains("files") { rules.append("(allow file-read* (subpath \"/\"))") }
            if permissions.contains("network") {
                rules += [
                    "(allow process-fork)", "(allow process-exec (literal \"/bin/sh\") (literal \"/bin/bash\") (literal \"/usr/bin/curl\"))",
                    "(allow file-read* (literal \"/bin/sh\") (literal \"/bin/bash\") (literal \"/usr/bin/curl\") (subpath \"/private/etc\") (subpath \"/private/var/select\"))",
                    "(system-network)", "(allow network-outbound)",
                    "(allow mach-lookup (global-name \"com.apple.trustd\") (global-name \"com.apple.trustd.agent\") (global-name \"com.apple.SystemConfiguration.configd\") (global-name \"com.apple.TrustEvaluationAgent\"))",
                ]
            }
        }
        rules += [
            "(allow file-read* \(own) \(program))", "(allow file-write* \(mine) (literal \"/dev/null\"))", "(deny file-write* (literal \(Self.quoted(data))))",
        ]
        // Never: controlling other apps, asking the system to open things, or talking to Kalon as if it were another program.
        // Nor preferences, where Kalon keeps what each extension may do, nor jobs that would go on without a sandbox.
        rules += ["(deny appleevent-send)", "(deny lsopen)", "(deny distributed-notification-post)", "(deny user-preference-write)", "(deny job-creation)"]
        return rules.joined(separator: "\n")
    }
    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
