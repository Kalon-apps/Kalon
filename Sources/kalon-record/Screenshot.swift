import AppKit

/// What becomes of a screenshot once it is taken.
enum Screenshot {
    /// Copies and saves it as asked, and says a line for each. What can be done is done before a problem is told.
    static func keep(_ picture: Still, _ plan: Plan, on board: NSPasteboard = .general, say: (String) -> Void) throws {
        guard let png = picture.png() else { throw Problem("The screenshot could not be made.") }
        Still.thumb(of: picture, to: plan.thumb)
        var copied = false
        if plan.copy {
            // Handed over as it is, not promised, so it stays when this program has ended.
            board.clearContents()
            copied = board.setData(png, forType: .png)
            if copied { say("copied") }
        }
        if plan.save {
            let file = try plan.newFile()
            do { try png.write(to: file, options: .withoutOverwriting) } catch CocoaError.fileWriteFileExists {
                throw Problem("The screenshot could not be saved. Try again.")
            } catch {
                try? FileManager.default.removeItem(at: file)  // a disk that is full leaves half of it
                throw error
            }
            say("saved \(file.path)")
        }
        if plan.copy, !copied { throw Problem("The screenshot could not be copied.") }
    }
}
