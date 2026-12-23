import Foundation

/// Which apps follow the wallpaper. The list is the theme command's own settings file: one [templates.NAME] part per file it writes.
/// Switching an app off turns its part into notes, so it keeps the colours it has. Switching it on gives back the exact same lines.
enum ThemedApps {
    struct App: Identifiable, Equatable {
        let name: String, on: Bool
        var id: String { name }
    }
    private static let off = "#off#"

    /// Light, dark and similar versions of one app count once.
    static func title(_ part: String) -> String {
        part.replacingOccurrences(of: "-(light|dark|eink|paper|caelestia|theme).*$", with: "", options: .regularExpression).capitalized
    }

    /// The lines of each part: from its name to the last line that is not empty or a note above the next part.
    private static func parts(_ lines: [String]) -> [(name: String, on: Bool, lines: Range<Int>)] {
        func name(_ line: String) -> (String, Bool)? {
            if line.hasPrefix("[templates.") { return (String(line.dropFirst(11).prefix { $0 != "]" }), true) }
            let bare = uncovered(line)
            return line.hasPrefix(off) && bare.hasPrefix("(templates.") ? (String(bare.dropFirst(11).prefix { $0 != ")" }), false) : nil
        }
        var found: [(String, Bool, Range<Int>)] = []
        var at = 0
        while at < lines.count {
            guard let (part, on) = name(lines[at]) else {
                at += 1
                continue
            }
            var end = at + 1
            while end < lines.count, on ? !(lines[end].hasPrefix("[") || lines[end].hasPrefix(off)) : lines[end].hasPrefix(off) && name(lines[end]) == nil {
                end += 1
            }
            let next = end
            while on, end > at + 1, let first = lines[end - 1].trimmingCharacters(in: .whitespaces).first.map(String.init) ?? "#" as String?, first == "#" {
                end -= 1
            }
            found.append((part, on, at..<end))
            at = next
        }
        return found
    }
    private static func uncovered(_ line: String) -> String {
        let bare = line.dropFirst(off.count)
        return String(bare.hasPrefix(" ") ? bare.dropFirst() : bare)
    }
    static func list(_ text: String) -> [App] {
        var seen: [String: Bool] = [:]
        for p in parts(text.components(separatedBy: "\n")) {
            let t = title(p.name)
            seen[t] = (seen[t] ?? false) || p.on
        }
        return seen.keys.sorted().map { App(name: $0, on: seen[$0]!) }
    }
    /// The files each app gets its colours from.
    static func files(_ text: String) -> [String: [URL]] {
        let lines = text.components(separatedBy: "\n")
        return parts(lines).filter(\.on).reduce(into: [:]) { all, part in
            for line in lines[part.lines] where line.trimmingCharacters(in: .whitespaces).hasPrefix("output_path") {
                if let path = line.components(separatedBy: "\"").dropFirst().first {
                    all[title(part.name), default: []].append(URL(fileURLWithPath: full(path)))
                }
            }
        }
    }
    /// The apps whose colours the bar itself reads: that one file has to keep coming.
    static func shared(_ text: String, keep: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        return parts(lines).first { writes(lines[$0.lines], keep) }.map { title($0.name) }
    }
    private static func full(_ p: String) -> String { (p as NSString).expandingTildeInPath }
    private static func writes(_ l: ArraySlice<String>, _ file: String) -> Bool {
        l.contains { $0.contains("output_path") && $0.components(separatedBy: "\"").dropFirst().first.map(full) == full(file) }
    }

    static func set(_ text: String, _ app: String, on: Bool, keep: String) -> String {
        var lines = text.components(separatedBy: "\n")
        for p in parts(lines) where title(p.name) == app && p.on != on {
            if !on, writes(lines[p.lines], keep) { continue }
            for i in p.lines {
                let first = i == p.lines.lowerBound
                let name = p.name
                if on {
                    lines[i] = uncovered(lines[i])
                    if first { lines[i] = lines[i].replacingOccurrences(of: "(templates.\(name))", with: "[templates.\(name)]") }
                } else {
                    lines[i] = off + " " + (first ? lines[i].replacingOccurrences(of: "[templates.\(name)]", with: "(templates.\(name))") : lines[i])
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension SettingsModel {
    private var appsFile: URL { URL(fileURLWithPath: (config.str("wallpaper", "apps") as NSString).expandingTildeInPath) }
    var appsText: String { (try? SettingsFile(appsFile).read()) ?? "" }
    private var ownColours: String { config.str("theme", "colors") }
    var themedApps: [ThemedApps.App] {
        ThemedApps.list(appsText).map { a in a.name == sharedApp ? ThemedApps.App(name: a.name, on: a.on && !onlyShared(a.name)) : a }
    }
    /// The app that shares its colour file with the bar, if there is one.
    var sharedApp: String? { ThemedApps.shared(appsText, keep: ownColours) }
    /// Only the shared file is left on, so the app counts as off.
    private func onlyShared(_ n: String) -> Bool {
        ThemedApps.set(appsText, n, on: false, keep: ownColours) == appsText && ThemedApps.set(appsText, n, on: true, keep: ownColours) != appsText
    }

    func follow(_ app: String, _ on: Bool) {
        let old = appsText
        let new = ThemedApps.set(old, app, on: on, keep: ownColours)
        guard !old.isEmpty, new != old else {
            if !on { note = "\(app) shares its colours with the bar, so it always follows." }
            return
        }
        guard (try? Toml.parse(new)) != nil else {
            note = "Could not change the list of apps safely, so nothing was changed."
            return
        }
        let spare = appsFile.deletingLastPathComponent().appendingPathComponent(appsFile.lastPathComponent + ".before-dbar")
        do {
            if !FileManager.default.fileExists(atPath: spare.path) { try old.write(to: spare, atomically: true, encoding: .utf8) }
            try SettingsFile(appsFile).write(new, over: old)
        } catch {
            note = error.localizedDescription
            return
        }
        objectWillChange.send()
        // An app that joins needs today's colours. Wait a moment, so several quick clicks run the command once.
        catchUp?.cancel()
        if on { needsColours = true }
        guard needsColours else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.needsColours = false
            self.colorAgain()
        }
        catchUp = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }
}
