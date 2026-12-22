import AppKit

struct Song {
    var title = "", artist = "", album = "", app = "", playing = false, length = 0.0, art: NSImage?
    fileprivate(set) var elapsed = 0.0, measured = Date()
    func position(at now: Date) -> Double { min(length, elapsed + (playing ? now.timeIntervalSince(measured) : 0)) }
}

/// What is playing: in one chosen player (Spotify unless changed), or in whichever app plays.
///
/// With Spotify or Apple Music no helper stays running. The player announces each change and its details are read once.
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
    /// How large to keep the cover, in pixels. A bar needs far less than a panel.
    var artSize = 64

    private var announcements: NSObjectProtocol?, quits: AppWatch?
    private lazy var stream = Adapter.stream { [weak self] facts in
        guard let self else { return }
        let app = facts["parentApplicationBundleIdentifier"] as? String ?? facts["bundleIdentifier"] as? String
        if player == Self.any || app == player || app == nil { accept(facts) }  // another app's song is nobody's business
    }
    /// Players that tell everyone about each change. The others need a helper that keeps listening.
    private static let announcements = [spotify: "com.spotify.client.PlaybackStateChanged", "com.apple.Music": "com.apple.Music.playerInfo"]

    override func start() {
        guard player != Self.any else {
            stream.start()
            return
        }
        guard let announcement = Self.announcements[player] else {
            stream.start()
            read()
            return
        }
        announcements = DistributedNotificationCenter.default().addObserver(forName: .init(announcement), object: nil, queue: .main) { [weak self] _ in
            for wait in [0.15, 1.2] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self?.read() } }  // the cover arrives a little later
        }
        quits = AppWatch(ended: { [weak self] in if let self, $0.contains(where: { $0.bundleIdentifier == self.player }) { accept([:]) } })
        read()
    }
    override func stop() {
        stream.stop()
        quits = nil
        song = nil
        if let token = announcements { DistributedNotificationCenter.default().removeObserver(token) }
        announcements = nil
    }

    // MARK: controls
    func toggle() { player == Self.spotify ? tellSpotify("playpause") : Adapter.send("2") }
    func next() { player == Self.spotify ? tellSpotify("next track") : Adapter.send("4") }
    func previous() { player == Self.spotify ? tellSpotify("previous track") : Adapter.send("5") }
    func seek(to seconds: Double) { player == Self.spotify ? tellSpotify("set player position to \(seconds)") : Adapter.seek(seconds) }
    func openApp() { if let id = song?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { NSWorkspace.shared.open(url) } }
    private func tellSpotify(_ words: String) { run("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to \(words)"]) }

    // MARK: reading
    private func read() {
        guard running, !NSRunningApplication.runningApplications(withBundleIdentifier: player).isEmpty else { return }
        Adapter.get(player) { [weak self] in self?.accept($0) }
    }
    private func accept(_ facts: Table) {
        guard running else { return }
        song = facts["title"] is String ? read(facts) : nil
        changed()
    }
    /// With or without parts of a second.
    static func time(_ text: String) -> Date? {
        let reader = ISO8601DateFormatter()
        if let whole = reader.date(from: text) { return whole }
        reader.formatOptions.insert(.withFractionalSeconds)
        return reader.date(from: text)
    }
    private func read(_ facts: Table) -> Song {
        func text(_ key: String) -> String? { facts[key] as? String }
        var new = Song(
            title: text("title") ?? "", artist: text("artist") ?? "", album: text("album") ?? "",
            app: text("parentApplicationBundleIdentifier") ?? text("bundleIdentifier") ?? "",
            playing: facts["playing"] as? Bool ?? false, length: facts["duration"] as? Double ?? 0)
        new.elapsed = facts["elapsedTime"] as? Double ?? 0
        if let at = text("timestamp").flatMap(Self.time) { new.measured = at }
        if let art = text("artworkData").flatMap({ Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }) {
            new.art = NSImage.thumbnail(art, pixels: artSize)
        } else if let old = song, old.title == new.title, old.artist == new.artist {
            new.art = old.art
        }
        return new
    }

    /// The small open source helper that may read "now playing". macOS refuses this to ordinary apps.
    private enum Adapter {
        private static func path(_ name: String) -> String { Bundle.main.resourceURL!.appendingPathComponent(name).path }
        private static let base = [path("mediaremote-adapter.pl"), path("MediaRemoteAdapter.framework")]
        static func send(_ command: String) { run("/usr/bin/perl", base + ["send", command]) }
        static func seek(_ seconds: Double) { run("/usr/bin/perl", base + ["seek", "\(Int(seconds * 1_000_000))"]) }
        static func get(_ player: String, _ done: @escaping (Table) -> Void) {
            run("/usr/bin/perl", base + ["get", "--bundle-id=\(player)"]) { done((try? JSONSerialization.jsonObject(with: $0) as? [Table])?.first ?? [:]) }
        }
        static func stream(_ heard: @escaping (Table) -> Void) -> LineProcess {
            LineProcess(.init(program: "/usr/bin/perl", arguments: base + ["stream", "--no-diff", "--debounce=80"])) { line in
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
