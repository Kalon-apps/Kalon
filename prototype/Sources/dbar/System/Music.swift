import AppKit

struct Song {
    var title = "", artist = "", album = "", app = "", playing = false, length = 0.0, art: NSImage?
    /// The cover is still that of the song before. Better for a moment than a hole.
    var artIsOld = false
    private var elapsed = 0.0, measured = Date()
    func position(at now: Date) -> Double { min(length, elapsed + (playing ? now.timeIntervalSince(measured) : 0)) }
}
extension Song {
    /// From what macOS says about it, all but the cover.
    init(_ facts: Table) {
        func text(_ key: String) -> String { facts[key] as? String ?? "" }
        func seconds(_ key: String) -> Double? { (facts[key] as? Double).map { $0 / 1_000_000 } }
        title = text("title")
        artist = text("artist")
        album = text("album")
        app = MusicSource.app(facts) ?? ""
        playing = facts["playing"] as? Bool ?? false
        length = seconds("durationMicros") ?? 0
        elapsed = seconds("elapsedTimeMicros") ?? 0
        measured = seconds("timestampEpochMicros").map(Date.init(timeIntervalSince1970:)) ?? Date()
    }
}

/// What is playing: in one chosen player (Spotify unless changed), or in whichever app plays.
///
/// With Spotify or Apple Music no helper stays running, unless something `follows` the song. The player announces each change
/// and its details are read once.
final class MusicSource: Source {
    static let shared = MusicSource()
    static let spotify = "com.spotify.client", any = "any"
    @Published private(set) var song: Song?

    /// An app's bundle identifier, or `any`.
    var player = MusicSource.spotify {
        didSet {
            if running, player != oldValue {
                stop()
                start()
            }
        }
    }
    /// Whether to notice jumps inside a song too. Players do not announce those. macOS knows, but tells only a helper that keeps listening.
    var follows = false {
        didSet { if running, follows != oldValue { listen() } }
    }
    /// How large to keep the cover, in pixels. A bar needs far less than a panel.
    var artSize = 64

    private var announcements: NSObjectProtocol?, quits: AppWatch?
    private var stream: LineProcess?
    /// Players that tell everyone about each change. The others need a helper that keeps listening.
    private static let announcements = [spotify: "com.spotify.client.PlaybackStateChanged", "com.apple.Music": "com.apple.Music.playerInfo"]

    static func app(_ facts: Table) -> String? { facts["parentApplicationBundleIdentifier"] as? String ?? facts["bundleIdentifier"] as? String }
    /// Another app's song is nobody's business. That nothing plays any more matters only for a player that does not say so itself.
    static func concerns(_ facts: Table, _ player: String) -> Bool {
        player == any || app(facts).map { $0 == player } ?? (announcements[player] == nil)
    }
    static func listens(to player: String, following: Bool) -> Bool { following || announcements[player] == nil }
    /// A paused song goes nowhere, so nothing needs to run for it.
    private func listen() { Self.listens(to: player, following: follows && song?.playing == true) ? stream?.start() : stream?.stop() }

    override func start() {
        // A cover is large, so it is sent along only where nothing else fetches it.
        stream = Adapter.stream(covers: Self.announcements[player] == nil) { [weak self] facts in
            if let self, Self.concerns(facts, player) { accept(facts) }
        }
        listen()
        guard player != Self.any else { return }
        read()
        guard let announcement = Self.announcements[player] else { return }
        announcements = DistributedNotificationCenter.default().addObserver(forName: .init(announcement), object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            read()
            fetchCover(of: note.userInfo?["Track ID"] as? String)
            // macOS gets the cover half a second later. By then it is only needed when Spotify's own did not come.
            for wait in [0.7, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.read(last: wait > 1) } }
        }
        quits = AppWatch(ended: { [weak self] in if let self, $0.contains(where: { $0.bundleIdentifier == self.player }) { accept([:]) } })
    }
    override func stop() {
        stream?.stop()
        stream = nil
        quits = nil
        song = nil
        if let token = announcements { DistributedNotificationCenter.default().removeObserver(token) }
        announcements = nil
        track = ""
    }

    // MARK: controls
    func toggle() { player == Self.spotify ? tellSpotify("playpause") : Adapter.send("2") }
    func next() { player == Self.spotify ? tellSpotify("next track") : Adapter.send("4") }
    func previous() { player == Self.spotify ? tellSpotify("previous track") : Adapter.send("5") }
    func seek(to seconds: Double) {
        player == Self.spotify ? tellSpotify("set player position to \(seconds)") : Adapter.seek(seconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.read() }  // nobody announces this
    }
    func openApp() { if let id = song?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { NSWorkspace.shared.open(url) } }
    private func tellSpotify(_ words: String) { run("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to \(words)"]) }

    // MARK: reading
    func read(last: Bool = false) {
        guard running, player != Self.any, !NSRunningApplication.runningApplications(withBundleIdentifier: player).isEmpty else { return }
        Adapter.get(player) { [weak self] in
            self?.accept($0)
            if last, self?.song?.artIsOld == true {
                self?.song?.art = nil
                self?.song?.artIsOld = false
                self?.changed()
            }
        }
    }
    private func accept(_ facts: Table) {
        guard running else { return }
        song = facts["title"] is String ? read(facts) : nil
        listen()
        changed()
    }
    private func read(_ facts: Table) -> Song {
        var new = Song(facts)
        if let art = (facts["artworkData"] as? String).flatMap({ Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }) {
            new.art = NSImage.thumbnail(art, pixels: artSize)
        } else if let old = song {
            new.art = old.art
            new.artIsOld = old.artIsOld || old.title != new.title || old.artist != new.artist
        }
        return new
    }

    // MARK: the cover, from Spotify itself
    private var track = ""
    /// Spotify knows the address of the cover at once, and a small copy is here in a fifth of a second.
    /// Other programs do the work and end, so the bar never loads what the internet needs.
    private func fetchCover(of id: String?) {
        guard player == Self.spotify, let id, id != track else { return }
        track = id
        run("/bin/sh", ["-c", Self.coverScript(pixels: artSize)]) { [weak self] data in
            guard let self, track == id, let art = NSImage.thumbnail(data, pixels: artSize) else { return }
            func show() {
                song?.art = art
                song?.artIsOld = false
                changed()
            }
            // The title may be a moment behind.
            if song?.artIsOld == true || song?.art == nil {
                show()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if self.track == id { show() } }
            }
        }
    }
    /// Spotify keeps each cover in 640, 300 and 64 pixels, told apart by a part of the name. Only its own servers are asked.
    static func coverScript(pixels: Int) -> String {
        let size = pixels <= 64 ? "00004851" : pixels <= 300 ? "00001e02" : "0000b273"
        return """
            u=$(/usr/bin/osascript -e 'tell application "Spotify" to artwork url of current track') || exit
            case "$u" in https://i.scdn.co/image/*|https://*.spotifycdn.com/*) ;; *) exit ;; esac
            s=$(printf %s "$u" | /usr/bin/sed 's#/ab67616d0000b273#/ab67616d\(size)#')
            exec /usr/bin/curl -sf --proto '=https' -m 5 --max-filesize 3000000 -- "$s"
            """
    }

    /// The small open source helper that may read "now playing". macOS refuses this to ordinary apps.
    private enum Adapter {
        private static func path(_ name: String) -> String { Bundle.main.resourceURL!.appendingPathComponent(name).path }
        private static let base = [path("mediaremote-adapter.pl"), path("MediaRemoteAdapter.framework")]
        static func send(_ command: String) { run("/usr/bin/perl", base + ["send", command]) }
        static func seek(_ seconds: Double) { run("/usr/bin/perl", base + ["seek", "\(Int(seconds * 1_000_000))"]) }
        static func get(_ player: String, _ done: @escaping (Table) -> Void) {
            run("/usr/bin/perl", base + ["get", "--micros", "--bundle-id=\(player)"]) {
                done((try? JSONSerialization.jsonObject(with: $0) as? [Table])?.first ?? [:])
            }
        }
        static func stream(covers: Bool, _ heard: @escaping (Table) -> Void) -> LineProcess {
            LineProcess(
                .init(program: "/usr/bin/perl", arguments: base + ["stream", "--micros", "--no-diff", "--debounce=80"] + (covers ? [] : ["--no-artwork"]))
            ) { line in
                if let facts = (try? JSONSerialization.jsonObject(with: line) as? Table)?["payload"] as? Table { heard(facts) }
            }
        }
    }
}

extension NSImage {
    /// Decodes only as many pixels as needed, so a large cover never sits in memory.
    static func thumbnail(_ data: Data, pixels: Int) -> NSImage? {
        let wanted: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, wanted as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    }
}
