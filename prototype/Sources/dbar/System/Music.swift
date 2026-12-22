import AppKit

/// Music. Either one chosen player (default Spotify), or whatever is playing.
final class MusicSource: Source {
    /// An app's bundle identifier, or "any".
    static var player = "com.spotify.client"
    private var tokens: [(NotificationCenter, Any)] = []
    static let script = Bundle.main.resourceURL!.appendingPathComponent("mediaremote-adapter.pl").path
    static let framework = Bundle.main.resourceURL!.appendingPathComponent("MediaRemoteAdapter.framework").path
    static func send(_ command: Int) {
        if player == "com.spotify.client" { tell(command == 4 ? "next track" : command == 5 ? "previous track" : "playpause"); return }
        run("/usr/bin/perl", [script, framework, "send", "\(command)"])
    }
    private static func tell(_ s: String) { run("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to \(s)"]) }
    static func seek(_ seconds: Double) {
        if player == "com.spotify.client" { tell("set player position to \(seconds)"); return }
        run("/usr/bin/perl", [script, framework, "seek", "\(Int(seconds * 1_000_000))"])
    }
    private lazy var stream = LineProcess("/usr/bin/perl", [Self.script, Self.framework, "stream", "--no-diff", "--debounce=80"]) { line in
        if let j = try? JSONSerialization.jsonObject(with: line) as? Table, let p = j["payload"] as? Table { MusicSource.accept(p) }
    }
    private static func accept(_ p: Table) {
        let s = Store.shared
        guard let title = p["title"] as? String else { s.music = nil; s.changed(.music); return }
        var m = Music()
        m.title = title; m.artist = p["artist"] as? String ?? ""; m.album = p["album"] as? String ?? ""
        m.bundle = p["parentApplicationBundleIdentifier"] as? String ?? p["bundleIdentifier"] as? String ?? ""
        m.playing = p["playing"] as? Bool ?? false
        m.duration = p["duration"] as? Double ?? 0; m.elapsed = p["elapsedTime"] as? Double ?? 0
        if let t = p["timestamp"] as? String, let d = ISO8601DateFormatter().date(from: t) { m.stamp = d }
        if let b = p["artworkData"] as? String, let d = Data(base64Encoded: b, options: .ignoreUnknownCharacters) { m.art = thumbnail(d) }
        else if let old = s.music, old.title == m.title { m.art = old.art }
        s.music = m; s.changed(.music)
    }
    static func thumbnail(_ d: Data) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil), let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240] as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    }
    /// One player: no helper stays running. Spotify announces each change; then its details are read once.
    func start() {
        if Self.player == "any" { stream.start(); return }
        guard tokens.isEmpty else { return }
        let d = DistributedNotificationCenter.default(), w = NSWorkspace.shared.notificationCenter
        tokens.append((d, d.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] _ in
            for wait in [0.15, 1.2] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self?.read() } }     // artwork arrives a little later
        }))
        tokens.append((w, w.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.player { Self.accept([:]) }
        }))
        read()
    }
    private func read() {
        guard !tokens.isEmpty, !NSRunningApplication.runningApplications(withBundleIdentifier: Self.player).isEmpty else { return }
        run("/usr/bin/perl", [Self.script, Self.framework, "get", "--bundle-id=\(Self.player)"]) { data in
            Self.accept((try? JSONSerialization.jsonObject(with: data) as? [Table])?.first ?? [:])
        }
    }
    func stop() { stream.stop(); tokens.forEach { $0.0.removeObserver($0.1) }; tokens = []; Store.shared.music = nil }
}
