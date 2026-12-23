import AppKit
import Testing

@testable import Kalon

extension UsingTheHomeFolder {
    @MainActor @Suite(.serialized) struct FilesAtTheNotch {
        private let home = Home("x"), held = HeldFiles.shared
        init() {
            HomeFolder.path = home.folder.path
            held.load([])
        }
        private func done() {
            HomeFolder.path = UsingTheHomeFolder.nowhere
            held.load([])
        }
        private func board(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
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
