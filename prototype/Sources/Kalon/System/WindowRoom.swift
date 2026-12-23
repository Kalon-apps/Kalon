import AppKit

/// Moves the outer gaps of the window manager along with the bar, so no window lies under it.
///
/// Only the four numbers in its settings file are changed, and only by what the bar takes: the person's own gaps stay what they were.
/// It is done again when that file changes, when it appears, and when another window manager starts.
final class WindowRoom {
    typealias Edges = [String: Double]
    static let shared = WindowRoom()
    /// What Kalon added to each edge, and the gaps that came out. A gap that is another one now was changed by someone else.
    private struct Memory: Codable, Equatable { var added: Edges, gaps: Edges }
    private struct Wish { var position: String, bar: Double, gap: Double, notch: Double }

    private let memory: URL, delay: Double, file: () -> URL?
    private var wish: Wish?, files: FileWatch?, apps: AppWatch?

    init(
        memory: URL = HomeFolder.full("~/Library/Application Support/Kalon/wm-room.json"), delay: Double = 0.6,
        file: @escaping () -> URL? = { WindowManager.inUse()?.file }
    ) {
        self.memory = memory
        self.delay = delay
        self.file = file
    }

    /// Off leaves the gaps as they are.
    func use(_ on: Bool, _ position: String, bar: Double, gap: Double, notch: Double) {
        wish = on ? Wish(position: position, bar: bar, gap: gap, notch: notch) : nil
        if !on {
            (files, apps) = (nil, nil)
            try? FileManager.default.removeItem(at: memory)
        } else if apps == nil {
            apps = AppWatch(started: { [weak self] in if $0.contains(where: WindowManager.isOne) { self?.settle() } })
        }
        settle()
    }
    func settle() {
        guard let wish, let file = file() else { return }
        files = FileWatch([file, file.deletingLastPathComponent()], delay: delay) { [weak self] in self?.settle() }
        guard let text = try? String(contentsOf: file, encoding: .utf8), let gaps = Self.read(text) else { return }
        let known = (try? Data(contentsOf: memory)).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
        let guess = Self.guess(gaps, Self.taken(wish.position, bar: wish.bar, notch: wish.notch))
        let before = guess.reduce(into: Edges()) { $0[$1.key] = known?.gaps[$1.key] == gaps[$1.key] ? known?.added[$1.key] : $1.value }
        let added = Self.added(gaps, before: before, wish.position, bar: wish.bar, gap: wish.gap, notch: wish.notch)
        let next = Memory(added: added, gaps: Self.moved(gaps, from: before, to: added))
        do {
            if next.gaps != gaps { try Self.save(Self.write(next.gaps, into: text), to: file.real) }
            guard next != known else { return }
            try FileManager.default.createDirectory(at: memory.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: memory, options: .atomic)
        } catch { NSLog("Kalon could not keep the windows clear of the bar: \(error.localizedDescription)") }
    }
    /// The file as it was before Kalon touched it the first time stays beside it.
    private static func save(_ text: String, to file: URL) throws {
        let copy = file.deletingLastPathComponent().appendingPathComponent("settings.luau.before-kalon")
        if !FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.copyItem(at: file, to: copy) }
        let rights = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
        try Data(text.utf8).write(to: file, options: .atomic)
        if let rights { try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: file.path) }
    }

    // MARK: how much

    /// What is not free at each edge: the bar, and the camera notch when the bar is somewhere else.
    static func taken(_ position: String, bar: Double, notch: Double) -> Edges {
        var all: Edges = ["top": notch, "bottom": 0, "left": 0, "right": 0]
        all[position] = max(all[position] ?? 0, bar)
        return all
    }
    /// Nobody knows whether gaps that Kalon did not write already make room. They do when they are at least as large as what is taken.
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
}
