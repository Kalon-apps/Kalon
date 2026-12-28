import AppKit

/// Files to macOS's own AirDrop window. Whoever gets them is chosen there, by the person: nothing is sent by itself.
/// The bar asks whether AirDrop can take what is carried; the window belongs to the panel program, which ends again afterwards.
final class AirDrop: NSObject, NSSharingServiceDelegate {
    static let shared = AirDrop()
    private static var service: NSSharingService? { NSSharingService(named: .sendViaAirDrop) }
    static var can: ([URL]) -> Bool = { service?.canPerform(withItems: $0) == true }
    static var perform: (NSSharingService, [URL]) -> Void = { $0.perform(withItems: $1) }
    /// Kalon has no Dock icon and is not the app in front, so the window would open behind that one.
    static var front: () -> Void = { NSApp.activate(ignoringOtherApps: true) }

    /// Whether the pocket shows its AirDrop field for what is carried.
    static func offered(_ board: NSPasteboard, _ config: Config) -> Bool {
        guard config.flag("shelf", "airdrop") else { return false }
        let files = files(on: board)
        if !files.isEmpty { return can(files) }
        // What is promised is a file that is not there yet. Kalon's own program stands in for it.
        let promised = board.types?.contains { NSFilePromiseReceiver.readableDraggedTypes.contains($0.rawValue) } == true
        return promised && can([URL(fileURLWithPath: CommandLine.arguments[0])])
    }
    private static func files(on board: NSPasteboard) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    /// What was let go on the field, as files. Promised ones have to arrive first.
    static func take(_ board: NSPasteboard, _ send: @escaping ([String]) -> Void) -> Bool {
        let files = files(on: board)
        if !files.isEmpty {
            send(files.map(\.path))
            return true
        }
        guard let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty else { return false }
        // Not the shelf's folder: these are not held, and macOS empties this one by itself.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-airdrop-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        gather(promises, into: folder, send)
        return true
    }
    static func gather(_ promises: [NSFilePromiseReceiver], into folder: URL, _ send: @escaping ([String]) -> Void) {
        var arrived: [String] = []
        HeldFiles.receive(promises, into: folder, failed: "Not sent with AirDrop", { arrived.append($0) }) { if !arrived.isEmpty { send(arrived) } }
    }

    /// Hands the files on, or says that AirDrop will not have them. In the bar, which can say it.
    static func hand(_ paths: [String], to window: ([String]) -> Void) {
        if can(paths.map { URL(fileURLWithPath: $0) }) { return window(paths) }
        HeldFiles.shared.told("Not sent with AirDrop", "AirDrop cannot take this.")
    }

    // MARK: the window, in the panel program
    /// Those whose window is open: a second send can begin while the first is still there. Nobody else holds on to them.
    private var open: [NSSharingService] = [], ended: () -> Void = {}, round = 0
    var busy: Bool { !open.isEmpty }
    func send(_ paths: [String], ended: @escaping () -> Void) {
        let files = paths.map { URL(fileURLWithPath: $0) }
        guard Self.can(files), let service = Self.service else { return ended() }
        open.append(service)
        self.ended = ended
        service.delegate = self
        Self.front()
        Self.perform(service, files)
        round += 1
        // Should macOS never say that the window is gone, the program still ends one day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3600) { [weak self, round] in if self?.round == round { self?.finish(nil) } }
    }
    /// nil is all of them.
    private func finish(_ service: NSSharingService?) {
        guard busy else { return }
        if let service { open.remove(at: open.firstIndex { $0 === service } ?? 0) } else { open = [] }
        if !busy { ended() }
    }
    func sharingService(_ service: NSSharingService, didShareItems _: [Any]) { finish(service) }
    func sharingService(_ service: NSSharingService, didFailToShareItems _: [Any], error _: any Error) { finish(service) }
}
