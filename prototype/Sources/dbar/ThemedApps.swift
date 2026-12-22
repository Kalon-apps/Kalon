import Foundation

/// Which apps follow the wallpaper. The list is the theme command's own settings file: one [templates.NAME] part per file it writes.
/// Switching an app off turns its part into notes, so it keeps the colours it has. Switching it on gives back the exact same lines.
enum ThemedApps {
    struct App: Identifiable, Equatable { let name: String, on: Bool; var id: String { name } }
    private static let off = "#off# "

    /// Light, dark and similar versions of one app count once.
    static func title(_ part: String) -> String { part.replacingOccurrences(of: "-(light|dark|eink|paper|caelestia|theme).*$", with: "", options: .regularExpression).capitalized }

    /// The lines of each part, from its name to the next empty line or part.
    private static func parts(_ lines: [String]) -> [(name: String, on: Bool, lines: Range<Int>)] {
        var out: [(String, Bool, Range<Int>)] = [], i = 0
        while i < lines.count {
            let l = lines[i], on = l.hasPrefix("[templates."), head = on ? String(l.dropFirst(11).prefix { $0 != "]" }) : l.hasPrefix(off + "(templates.") ? String(l.dropFirst(off.count + 11).prefix { $0 != ")" }) : nil
            guard let head else { i += 1; continue }
            var j = i + 1; while j < lines.count, on ? !(lines[j].trimmingCharacters(in: .whitespaces).isEmpty || lines[j].hasPrefix("[")) : lines[j].hasPrefix(off) && !lines[j].hasPrefix(off + "(templates.") { j += 1 }
            out.append((head, on, i..<j)); i = j
        }
        return out
    }
    static func list(_ text: String) -> [App] {
        var seen: [String: Bool] = [:]; for p in parts(text.components(separatedBy: "\n")) { let t = title(p.name); seen[t] = (seen[t] ?? false) || p.on }
        return seen.keys.sorted().map { App(name: $0, on: seen[$0]!) }
    }
    /// The apps whose colours the bar itself reads: that one file has to keep coming.
    static func shared(_ text: String, keep: String) -> String? {
        let lines = text.components(separatedBy: "\n"); return parts(lines).first { writes(lines[$0.lines], keep) }.map { title($0.name) }
    }
    private static func full(_ p: String) -> String { (p as NSString).expandingTildeInPath }
    private static func writes(_ l: ArraySlice<String>, _ file: String) -> Bool { l.contains { $0.contains("output_path") && $0.components(separatedBy: "\"").dropFirst().first.map(full) == full(file) } }

    static func set(_ text: String, _ app: String, on: Bool, keep: String) -> String {
        var lines = text.components(separatedBy: "\n")
        for p in parts(lines) where title(p.name) == app && p.on != on {
            if !on, writes(lines[p.lines], keep) { continue }
            for i in p.lines {
                if on { lines[i] = String(lines[i].dropFirst(off.count)); if i == p.lines.lowerBound { lines[i] = lines[i].replacingOccurrences(of: "(templates.\(p.name))", with: "[templates.\(p.name)]") } }
                else { lines[i] = off + (i == p.lines.lowerBound ? lines[i].replacingOccurrences(of: "[templates.\(p.name)]", with: "(templates.\(p.name))") : lines[i]) }
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension SettingsModel {
    private var appsFile: URL { URL(fileURLWithPath: (config.str("wallpaper", "apps") as NSString).expandingTildeInPath).resolvingSymlinksInPath() }
    private var appsText: String { (try? String(contentsOf: appsFile, encoding: .utf8)) ?? "" }
    private var ownColours: String { config.str("theme", "colors") }
    var themedApps: [ThemedApps.App] { ThemedApps.list(appsText).map { a in a.name == sharedApp ? ThemedApps.App(name: a.name, on: a.on && !onlyShared(a.name)) : a } }
    /// The app that shares its colour file with the bar, if there is one.
    var sharedApp: String? { ThemedApps.shared(appsText, keep: ownColours) }
    /// Only the shared file is left on, so the app counts as off.
    private func onlyShared(_ n: String) -> Bool { ThemedApps.set(appsText, n, on: false, keep: ownColours) == appsText && ThemedApps.set(appsText, n, on: true, keep: ownColours) != appsText }

    func follow(_ app: String, _ on: Bool) {
        let old = appsText, new = ThemedApps.set(old, app, on: on, keep: ownColours)
        guard !old.isEmpty, new != old else { if !on { note = "\(app) shares its colours with the bar, so it always follows." }; return }
        guard (try? Toml.parse(new)) != nil else { note = "Could not change the list of apps safely, so nothing was changed."; return }
        let spare = appsFile.deletingLastPathComponent().appendingPathComponent(appsFile.lastPathComponent + ".before-dbar")
        do { if !FileManager.default.fileExists(atPath: spare.path) { try old.write(to: spare, atomically: true, encoding: .utf8) }; try new.write(to: appsFile, atomically: true, encoding: .utf8) } catch { note = "Could not save the list of apps."; return }
        objectWillChange.send()
        // An app that joins needs today's colours. Wait a moment, so several quick clicks run the command once.
        catchUp?.cancel(); if on { needsColours = true }
        guard needsColours else { return }
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; self.needsColours = false; let c = self.config.str("wallpaper", "command"); if !c.isEmpty { self.shell(c, "", "Colouring your apps…") } }
        catchUp = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }
}
