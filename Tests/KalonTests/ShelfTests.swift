import SwiftUI
import Testing

@testable import Kalon

extension UsingTheHomeFolder {
    @MainActor @Suite(.serialized) struct FilesAtTheNotch {
        let home = Home("x"), held = HeldFiles.shared
        init() {
            HomeFolder.path = home.folder.path
            held.load([])
        }
        func done() {
            HomeFolder.path = UsingTheHomeFolder.nowhere
            held.load([])
        }
        func board(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
            let board = NSPasteboard.withUniqueName()
            board.clearContents()
            fill(board)
            return board
        }

        @Test func withoutANotchItHangsBelowTheBar() {
            let screen = NSRect(x: 100, y: 0, width: 1000, height: 800)
            #expect(NotchShelf.plain(screen, bar: nil) == NSRect(x: 570, y: 800, width: 60, height: 0))
            #expect(NotchShelf.plain(screen, bar: NSRect(x: 110, y: 760, width: 980, height: 30)).maxY == 760)
        }
        @Test func filesWaitAndSurviveARestart() {
            defer { done() }
            let one = home.file.path
            let two = home.folder.appendingPathComponent("two").path
            home.write("2", to: "two")
            held.perform(.add([one]))
            held.perform(.add([two, one]))
            #expect(held.paths == [two, one])  // newest first, none twice
            held.load([])
            held.read()
            #expect(held.paths == [two, one])
            try? FileManager.default.removeItem(atPath: two)
            held.read()
            #expect(held.paths == [one])  // gone from disk, gone from the shelf
            held.perform(.remove([one]))
            #expect(held.paths.isEmpty && FileManager.default.fileExists(atPath: one))  // the file itself is never touched
        }
        /// All of them at once, or one. What arrived leaves the shelf, unless it is set to keep them.
        @Test func filesAreDraggedOffIt() throws {
            defer { done() }
            let notes = Notebook(), before = (Skin.config, Bridges.current)
            defer {
                Bridges.current = before.1
                if let config = before.0 { Skin.use(config) }
            }
            Bridges.current = notes
            Skin.use(try home.config("[shelf]\nkeep = false\n"))
            home.write("2", to: "two")
            let paths = [home.file.path, home.folder.appendingPathComponent("two").path]
            held.load(paths)
            let request = PanelRequest(kind: "shelf", anchor: .zero, bar: .zero, edge: "top")
            let view = NSHostingView(rootView: ShelfPanel.view(request))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = view
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            view.layoutSubtreeIfNeeded()
            func areas(_ view: NSView) -> [DragArea.Area] { (view as? DragArea.Area).map { [$0] } ?? view.subviews.flatMap(areas) }
            let all = areas(view)
            #expect(all.map { $0.look.paths().count }.sorted() == [1, 1, 2])
            let one = try #require(all.first { $0.look.paths() == [paths[1]] })
            #expect(one.bounds.size == CGSize(width: 88, height: 96) && one.look.allowed.contains(.move) && one.look.picture == nil)
            #expect(view.hitTest(view.convert(NSPoint(x: one.bounds.midX, y: one.bounds.midY), from: one)) === one, "it hears the pointer")
            one.ended([])
            #expect(notes.said.isEmpty, "let go nowhere")
            one.ended(.copy)
            #expect(notes.said == ["held remove([\"\(paths[1])\"])"])
        }
        @Test func whatCanBeDropped() {
            defer { done() }
            var got: [String] = []
            func take(_ board: NSPasteboard) -> Bool { HeldFiles.canTake(board) && HeldFiles.take(board) { got += $0 } }
            #expect(take(board { $0.writeObjects([home.file as NSURL]) }) && got == [home.file.path])
            got = []
            #expect(take(board { $0.setString("../../evil: words", forType: .string) }))
            #expect(got.count == 1 && URL(fileURLWithPath: got[0]).deletingLastPathComponent().path == HeldFiles.folder.path)
            got = []
            #expect(take(board { $0.setString("https://example.com/a", forType: .URL) }) && got[0].hasSuffix("example com.webloc"))
            got = []
            // Text of signs only has nothing to be named after.
            #expect(take(board { $0.setString("-> (!)", forType: .string) }))
            #expect(got.first.map { URL(fileURLWithPath: $0).lastPathComponent } == "Text.txt")
            got = []
            let picture = NSImage(size: NSSize(width: 4, height: 4), flipped: false) {
                NSColor.red.setFill()
                $0.fill()
                return true
            }
            #expect(
                take(board { $0.setData(picture.tiffRepresentation!, forType: .tiff) }) && got[0].hasSuffix("Picture.png")
                    && NSImage(contentsOfFile: got[0]) != nil)
            got = []
            #expect(take(board { $0.setData(picture.tiffRepresentation!, forType: .tiff) }) && got[0].hasSuffix("Picture 2.png"))
            #expect(
                !HeldFiles.canTake(
                    board {
                        $0.setString("", forType: HeldFiles.own)
                        $0.setString("file:///x", forType: .fileURL)
                    }), "a drag out of the shelf must not open it again")
            #expect(!HeldFiles.canTake(board { $0.setString("x", forType: .init("some.private.kind")) }))
        }
    }
}
