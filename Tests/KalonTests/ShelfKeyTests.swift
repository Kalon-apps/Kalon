import AppKit
import SwiftUI
import Testing

@testable import Kalon

extension UsingTheHomeFolder.FilesAtTheNotch {
    @Test func theArrowKeysChoose() {
        let files = ["a", "b", "c", "d", "e", "f", "g"]  // five to a row: two rows
        var choice = ShelfChoice()
        #expect(choice.files(in: files).isEmpty)
        func press(_ steps: ShelfChoice.Step...) -> [String] {
            steps.forEach { choice.move($0, in: files, columns: 5) }
            return choice.files(in: files)
        }
        #expect(press(.right) == ["a"], "the first one, whichever arrow")
        #expect(press(.left) == ["a"] && press(.up) == ["a"])  // nothing beyond the edge
        #expect(press(.right, .right) == ["c"] && press(.left) == ["b"])
        #expect(press(.down) == ["g"] && press(.down) == ["g"] && press(.up) == ["b"])
        #expect(press(.right, .right, .down) == ["g"], "the row below is shorter")
        #expect(press(.right) == ["g"])
        choice.all(files)
        #expect(choice.files(in: files) == files)
        #expect(press(.left) == ["f"], "an arrow goes back to one")
        choice.pick("c")
        #expect(choice.files(in: files) == ["c"])
        choice.keep(["a", "b"])
        #expect(choice.files(in: ["a", "b"]).isEmpty && choice.at == nil)
    }

    private func press(_ area: NSView, _ code: Int, _ letter: String = "", command: Bool = false) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: 0, windowNumber: area.window?.windowNumber ?? 0,
            context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: UInt16(code))!
        if command { return area.performKeyEquivalent(with: event) }
        area.keyDown(with: event)
        return true
    }

    @Test func theKeysDoWhatTheySay() async throws {
        let notes = Notebook(), before = (Skin.config, Bridges.current, ShelfPanel.open, held.clipboard)
        var opened: [[String]] = []
        let clipboard = NSPasteboard.withUniqueName()
        defer {
            done()
            (Bridges.current, ShelfPanel.open, held.clipboard) = (before.1, before.2, before.3)
            clipboard.releaseGlobally()
            if let config = before.0 { Skin.use(config) }
        }
        Bridges.current = notes
        ShelfPanel.open = { opened.append($0.map(\.lastPathComponent)) }
        held.clipboard = clipboard
        home.write("2", to: "two")
        let paths = [home.file.path, home.folder.appendingPathComponent("two").path]
        held.load(paths)
        let shelf = ShownShelf(try home.config("[shelf]\nkeep = false\n"))
        defer { shelf.close() }
        #expect(await wait(3) { !shelf.found(ShelfKeys.Area.self).isEmpty })
        let keys = try #require(shelf.found(ShelfKeys.Area.self).first)
        #expect(keys.acceptsFirstResponder)
        let (enter, delete, right) = (36, 51, 124)
        func pause() async throws { try await Task.sleep(for: .milliseconds(100)) }
        // Nothing chosen: the keys have nothing to work on.
        _ = press(keys, enter)
        _ = press(keys, delete)
        _ = press(keys, 8, "c", command: true)
        #expect(opened.isEmpty && notes.said.isEmpty && clipboard.pasteboardItems?.isEmpty != false)

        _ = press(keys, right)
        _ = press(keys, right)
        try await pause()
        _ = press(keys, enter)
        #expect(opened == [["two"]])
        #expect(press(keys, 8, "c", command: true))
        let copied = clipboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        #expect(copied?.map(\.path) == [paths[1]] && notes.said.isEmpty, "copying takes nothing off the shelf")
        #expect(press(keys, 0, "a", command: true))
        try await pause()
        #expect(press(keys, 8, "c", command: true))
        #expect((clipboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.path) == paths)
        #expect(press(keys, 9, "v", command: true) && notes.said == ["held paste"])
        notes.said = []
        _ = press(keys, delete)
        #expect(notes.said == ["held remove(\(paths))"])
        #expect(!press(keys, 12, "q", command: true), "other shortcuts go their own way")
        // A click chooses, so that the keys work on what was last touched.
        notes.said = []
        let tile = try #require(shelf.found(DragArea.Area.self).first { $0.look.paths() == [paths[0]] })
        tile.look.clicked(1)
        try await pause()
        _ = press(keys, delete)
        #expect(notes.said == ["held remove([\"\(paths[0])\"])"])
        opened = []
        tile.look.clicked(2)
        #expect(opened == [["kalon.toml"]], "a double click opens as before")
    }

    @Test func copiedFilesArePutOnTheShelf() {
        let told = Told(), before = held.clipboard, clipboard = NSPasteboard.withUniqueName()
        defer {
            told.restore()
            held.clipboard = before
            clipboard.releaseGlobally()
            done()
        }
        held.clipboard = clipboard
        clipboard.clearContents()
        clipboard.setString("just words", forType: .string)
        held.perform(.paste)
        #expect(held.paths.isEmpty && told.said == ["Nothing to put on the shelf: There are no copied files on the clipboard."])
        clipboard.clearContents()
        clipboard.writeObjects([home.file as NSURL])
        held.perform(.paste)
        #expect(held.paths == [home.file.path] && told.said.count == 1)
        #expect(clipboard.readObjects(forClasses: [NSURL.self])?.count == 1, "the clipboard is as it was")
    }

    @Test func thereIsACommandForIt() {
        let notes = Notebook(), before = Bridges.current
        defer {
            Bridges.current = before
            done()
        }
        Bridges.current = notes
        let action = Actions.all.first { $0.name == "shelf.paste" }
        #expect(action?.title == "Put copied files on the shelf" && action?.launcher == true)
        Actions.perform("shelf.paste")
        #expect(notes.said == ["held paste"])
    }
}
