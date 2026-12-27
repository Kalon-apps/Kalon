import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// The pocket and the panel with made-up files, in windows nobody sees. `KALON_SHELF_PICTURES=FOLDER` saves what they look like there.
extension UsingTheHomeFolder.FilesAtTheNotch {
    private func save(_ map: NSBitmapImageRep, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["KALON_SHELF_PICTURES"].map({ URL(fileURLWithPath: $0) }) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try map.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
    private final class Backdrop: NSView {
        override func draw(_: NSRect) {
            NSColor(white: 0.72, alpha: 1).setFill()
            bounds.fill()
        }
    }

    @Test(arguments: [
        (true, Pocket.Field?.none, "pocket"), (true, .keep, "pocket-over-keep"), (true, .airDrop, "pocket-over-airdrop"), (false, nil, "pocket-without-airdrop"),
        (false, .keep, "pocket-without-airdrop-over"),
    ])
    func thePocketAsItLooks(_ airDrop: Bool, _ over: Pocket.Field?, _ name: String) throws {
        defer { done() }
        // A notch of 190 by 32 points.
        let full = Pocket.frame(NSRect(x: 0, y: 0, width: 190, height: 32), airDrop: airDrop)
        let pocket = Pocket(Theme(config: try home.config("")), airDrop: airDrop, { _ in }, send: { _ in }, dropped: {})
        let back = Backdrop(frame: NSRect(x: 0, y: 0, width: 470, height: full.height + 20))
        pocket.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: full.size)
        back.addSubview(pocket)
        if let over {
            let fields = Pocket.fields(width: full.width, airDrop: airDrop), box = over == .keep ? fields.keep : fields.airDrop!
            _ = pocket.draggingEntered(MadeDrag(board { _ in }, at: NSPoint(x: box.midX + 20, y: box.midY + 20)))
        }
        #expect(pocket.over == over)
        let map = try #require(back.bitmapImageRepForCachingDisplay(in: back.bounds))
        back.cacheDisplay(in: back.bounds, to: map)
        try save(map, name)
    }

    @Test(arguments: ["light", "dark"])
    func thePanelWithFilesChosen(_ mode: String) async throws {
        let before = Skin.config
        defer {
            done()
            if let before { Skin.use(before) }
        }
        let names = ["Invoice March.pdf", "Holiday by the sea.png", "notes.txt", "Budget.csv", "Talk, second draft.key", "letter.rtf", "data.json"]
        for name in names { home.write("made up", to: "made/" + name) }
        held.load(names.map { home.folder.appendingPathComponent("made/" + $0).path })
        let config = try home.config("[theme]\nmode = \"\(mode)\"\ncolors = \"\(home.folder.path)/none.json\"\n")
        let shelf = ShownShelf(config, dressed: true)
        shelf.window.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
        defer { shelf.close() }
        #expect(await wait(3) { !shelf.found(ShelfKeys.Area.self).isEmpty })
        let keys = try #require(shelf.found(ShelfKeys.Area.self).first)
        for (name, presses) in [("one", [ShelfKey.step(.right), .step(.right)]), ("all", [.all])] {
            Skin.use(config)
            for key in presses {
                keys.press(key)
                try await Task.sleep(for: .milliseconds(60))
            }
            try await Task.sleep(for: .milliseconds(700))
            let map = try #require(shelf.view.bitmapImageRepForCachingDisplay(in: shelf.view.bounds))
            shelf.view.cacheDisplay(in: shelf.view.bounds, to: map)
            try save(map, "panel-\(mode)-\(name)-chosen")
        }
    }
}
