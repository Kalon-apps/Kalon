import AppKit
import Security

/// Opens Galene again when it quits or crashes, as long as it is on its own list "Always Keep Running". Galene does the same for Kalon.
/// It is told when Galene ends and does nothing until then. The rules are those in Galene's guide.
final class GaleneKeeper {
    static let app = "dev.galene.Galene"

    /// What it sees and does. A test brings its own.
    struct Mac {
        var wanted = { listed((try? String(contentsOf: HomeFolder.full("~/.local/state/galene/keep-running"), encoding: .utf8)) ?? "") }
        /// Another window manager that Kalon knows counts too: two of them would fight.
        var runs = { WindowManager.running.contains { WindowManager.inUse(running: [$0], isHere: { _ in false }) != nil } }
        var there = { (app: URL) in FileManager.default.fileExists(atPath: app.path) }, whole = GaleneKeeper.whole
        var open: (URL, @escaping (String?) -> Void) -> Void = GaleneKeeper.open
        var tell: (_ title: String, _ text: String) -> Void = { Notifications.shared.deliver(Note(app: "Galene", title: $0, body: $1)) }
        /// An installer touches this file before it ends and replaces one of the apps.
        var paused = {
            try? FileManager.default.attributesOfItem(atPath: HomeFolder.full("~/Library/Caches/keep-running-paused").path)[.modificationDate] as? Date
        }
        /// Outlives Kalon: Galene opens it again too, and both would go round for ever if each new one began to count at one.
        var read = { UserDefaults.standard.array(forKey: "galene.ends") as? [Date] ?? [] }
        var write = { (ends: [Date]) in UserDefaults.standard.set(ends, forKey: "galene.ends") }
        var now = { Date() }
        var after: (Double, @escaping () -> Void) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) }
    }
    private let mac: Mac
    private var place: URL?, turn = 0, looks = 0
    /// When macOS said that it logs out, restarts or shuts down. The person can still cancel that, so it holds as long as a pause.
    var leaving: Date?

    init(_ mac: Mac = Mac()) { self.mac = mac }

    static func listed(_ list: String) -> Bool { list.split(separator: "\n").contains { $0.lowercased() == app.lowercased() } }

    func began(_ apps: [NSRunningApplication]) { apps.first { $0.bundleIdentifier == Self.app }.map { began(at: $0.bundleURL) } }
    func ended(_ apps: [NSRunningApplication]) { if apps.contains(where: { $0.bundleIdentifier == Self.app }) { ended() } }
    /// Where it is can only be asked while it runs.
    func began(at place: URL?) { self.place = place ?? self.place }
    func ended() {
        looks = 0
        look(in: 3)  // whoever ended it may open it again
    }

    private func look(in seconds: Double) {
        turn += 1
        mac.after(seconds) { [weak self, turn] in if let self, turn == self.turn { look() } }
    }
    private func look() {
        guard let place, mac.wanted(), !mac.runs() else { return }
        let now = mac.now()
        // A date in the future is no pause: it would never end.
        let waits = [mac.paused(), leaving].compactMap { $0.map { 120 - now.timeIntervalSince($0) } }.filter { $0 > 0 && $0 <= 121 }
        if let left = waits.max() { return look(in: left) }
        guard mac.whole(place) else {
            looks += 1
            if looks < 24 {
                look(in: 5)
            } else if mac.there(place) {
                mac.tell("Galene was not opened again", "Some of its files are missing or were changed. Install it again and open it.")
            }
            return
        }
        let ends = mac.read().filter { abs(now.timeIntervalSince($0)) < 60 } + [now]
        mac.write(ends)
        guard ends.count < 3 else {
            if ends.count == 3 {
                mac.tell("Galene keeps ending", "It ended three times within a minute, so Kalon has stopped opening it again. Open it yourself when it works.")
            }
            return
        }
        mac.open(place) { [mac] problem in if let problem { mac.tell("Galene could not be opened again", problem) } }
    }
}

extension GaleneKeeper {
    /// The signature names every file of an app, so one that is still being copied is noticed.
    static func whole(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckNestedCode), nil) == errSecSuccess
    }
    /// Behind the other windows, and never a second copy. `done` gets the reason when macOS does not do it.
    private static func open(_ app: URL, _ done: @escaping (String?) -> Void) {
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        how.addsToRecentItems = false
        how.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: app, configuration: how) { _, error in DispatchQueue.main.async { done(error?.localizedDescription) } }
    }
}
