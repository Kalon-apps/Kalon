import AppKit

/// One notification.
struct Note: Codable, Identifiable, Equatable {
    var id = UUID().uuidString, app: String
    /// Where the app is, for its icon and to open it.
    var path: String?
    var title: String, body: String, at = Date()
    /// Buttons it came with, such as "Reply".
    var buttons: [String] = []
}
enum NoteAct: Codable, Equatable {
    case open
    case press(String)
    case remove, clear, seen
    case quiet(Bool)
}

/// The notifications of today, newest first. They live only in the bar's memory: nothing anyone writes to you is saved to disk.
final class NoteSource: Source {
    static let shared = NoteSource()
    static let most = 60
    @Published private(set) var notes: [Note] = []
    @Published private(set) var unread = 0
    /// Collects them without showing any.
    @Published private(set) var quiet = false
    struct State: Codable { let notes: [Note], unread: Int, quiet: Bool }
    var state: State { State(notes: notes, unread: unread, quiet: quiet) }
    func load(_ state: State) {
        notes = state.notes
        unread = state.unread
        quiet = state.quiet
    }

    func add(_ note: Note) {
        notes = Array(([note] + notes).prefix(Self.most))
        unread += 1
        changed()
    }
    func remove(_ id: String?) {
        notes = id.map { id in notes.filter { $0.id != id } } ?? []
        unread = min(unread, notes.count)
        changed()
    }
    func seen() {
        if unread > 0 {
            unread = 0
            changed()
        }
    }
    func set(quiet new: Bool) {
        if quiet != new {
            quiet = new
            changed()
        }
    }
}

/// Carries notifications from macOS or a script to the person. Lives in the bar.
final class Notifications {
    static let shared = Notifications()
    private let banners = AppleBanners(), source = NoteSource.shared
    private var config: Config?, live: [String: AppleBanners.Banner] = [:]
    /// Hands a note to whatever draws it.
    var show: (Note) -> Void = { _ in }

    func use(_ config: Config) {
        self.config = config
        let leave = Set((config.root.get(["notifications", "leave_alone"]) as? [Any] ?? []).compactMap { $0 as? String })
        if config.flag("notifications", "enabled"), !Rehearsal.quiet || Rehearsal.banners {
            banners.start(leaving: leave) { [weak self] in self?.take($0) }
        } else {
            banners.stop()
        }
    }
    func stop() { banners.stop() }
    private func take(_ banner: AppleBanners.Banner) {
        if Rehearsal.banners {
            print("heard", banner.note)
            fflush(stdout)
        }
        live[banner.note.id] = banner
        live = live.filter { Date().timeIntervalSince($0.value.note.at) < 600 }
        deliver(banner.note)
    }
    func deliver(_ note: Note) {
        source.add(note)
        if !source.quiet { show(note) }
    }

    /// Those of macOS still wait where nobody sees them, so they go as well.
    private func close(_ banners: [AppleBanners.Banner]) { DispatchQueue.global(qos: .utility).async { banners.forEach { _ = $0.press("Close") } } }
    func perform(_ act: NoteAct, on id: String?) {
        let note = source.notes.first { $0.id == id }
        switch act {
        case .open:
            if let banner = id.flatMap({ live[$0] }), banner.press(nil) {
            } else if let path = note?.path {
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
            }
            source.remove(id)
        case .press(let button):
            _ = id.flatMap { live[$0] }?.press(button)
            source.remove(id)
        case .remove:
            close(id.flatMap { live[$0] }.map { [$0] } ?? [])
            source.remove(id)
        case .clear:
            close(Array(live.values))
            live = [:]
            source.remove(nil)
        case .seen: source.seen()
        case .quiet(let on): source.set(quiet: on)
        }
    }
}
