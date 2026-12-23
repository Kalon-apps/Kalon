import AppKit

/// Moves the outer gaps of OmniWM along with the bar, so no window lies under it.
///
/// Only the four numbers in its settings file are changed, and only by what the bar takes: the person's own gaps stay what they were.
enum OmniWMRoom {
    typealias Edges = [String: Double]
    static var file: URL { HomeFolder.full("~/.config/omniwm/settings.luau").real }
    private static var memory: URL { HomeFolder.full("~/Library/Application Support/dbar/omniwm-room.json") }
    static var possible: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// What is not free at each edge: the bar, and the camera notch when the bar is somewhere else.
    static func taken(_ position: String, bar: Double, notch: Double) -> Edges {
        var all: Edges = ["top": notch, "bottom": 0, "left": 0, "right": 0]
        all[position] = max(all[position] ?? 0, bar)
        return all
    }
    /// The first time nobody knows whether the gaps already make room. They do when they are at least as large as what is taken.
    static func guess(_ gaps: Edges, _ taken: Edges) -> Edges {
        taken.reduce(into: [:]) { $0[$1.key] = (gaps[$1.key] ?? 0) >= $1.value ? $1.value : 0 }
    }
    /// What to add at each edge. Beside the bar the windows keep exactly `gap`, whatever gap the person has there without it.
    static func added(_ gaps: Edges, before: Edges, _ position: String, bar: Double, gap: Double, notch: Double) -> Edges {
        var all = taken(position, bar: bar, notch: notch)
        if bar > 0 { all[position] = max(bar + gap, notch) - ((gaps[position] ?? 0) - (before[position] ?? 0)) }
        return all
    }
    static func moved(_ gaps: Edges, from old: Edges, to new: Edges) -> Edges {
        gaps.reduce(into: [:]) { $0[$1.key] = max(0, $1.value - (old[$1.key] ?? 0) + (new[$1.key] ?? 0)) }
    }

    // MARK: its settings file
    /// Where the four numbers stand. nil when the file is not the way it is known, and then nothing is touched.
    private static func block(_ text: String) -> NSRange? {
        let look = try? NSRegularExpression(pattern: #"\bgaps\s*=\s*\{[^{}]*\bouter\s*=\s*\{([^{}]*)\}"#)
        let found = look?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        return found.count == 1 ? found[0].range(at: 1) : nil
    }
    private static func spot(_ edge: String, _ text: String, _ inside: NSRange) -> NSRange? {
        (try? NSRegularExpression(pattern: #"\b\#(edge)\s*=\s*(\d+(?:\.\d+)?)"#))?.firstMatch(in: text, range: inside)?.range(at: 1)
    }
    static func read(_ text: String) -> Edges? {
        guard let inside = block(text) else { return nil }
        var all = Edges()
        for edge in ["top", "bottom", "left", "right"] {
            guard let spot = spot(edge, text, inside), let value = Double((text as NSString).substring(with: spot)) else { return nil }
            all[edge] = value
        }
        return all
    }
    static func write(_ gaps: Edges, into text: String) -> String {
        var text = text
        for (edge, value) in gaps {
            guard let inside = block(text), let spot = spot(edge, text, inside) else { continue }
            text = (text as NSString).replacingCharacters(in: spot, with: value == value.rounded() ? "\(Int(value))" : "\(value)")
        }
        return text
    }

    /// Off leaves the gaps as they are.
    static func use(_ on: Bool, _ position: String, bar: Double, gap: Double, notch: Double) {
        guard on else {
            try? FileManager.default.removeItem(at: memory)
            return
        }
        let known = (try? Data(contentsOf: memory)).flatMap { try? JSONDecoder().decode(Edges.self, from: $0) }
        guard let text = try? String(contentsOf: file, encoding: .utf8), let gaps = read(text) else { return }
        let before = known ?? guess(gaps, taken(position, bar: bar, notch: notch))
        let new = added(gaps, before: before, position, bar: bar, gap: gap, notch: notch)
        guard new != known else { return }
        let next = moved(gaps, from: before, to: new)
        do {
            if next != gaps {
                let copy = file.deletingLastPathComponent().appendingPathComponent("settings.luau.before-dbar")
                if !FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.copyItem(at: file, to: copy) }
                let rights = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
                try Data(write(next, into: text).utf8).write(to: file, options: .atomic)
                if let rights { try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: file.path) }
            }
            try FileManager.default.createDirectory(at: memory.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: memory, options: .atomic)
        } catch { NSLog("dbar could not make room in OmniWM: \(error.localizedDescription)") }
    }
}
