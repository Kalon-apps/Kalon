import AppKit
@preconcurrency import ScreenCaptureKit

/// Takes one picture, and does with it what was asked.
enum Screenshot {
    /// From the picture to the last line. What it gives back is how the program ends: 0, or 1 when there was a problem.
    static func run(
        _ plan: Plan, on board: NSPasteboard = .general, say: (String) -> Void, take: () async throws -> Still
    ) async -> Int32 {
        do {
            try keep(await take(), plan, on: board, say: say)
            return 0
        } catch {
            say("problem \(error.localizedDescription)")
            return 1
        }
    }

    static func take(_ target: Target, _ plan: Plan) async throws -> Still {
        let sight = try await Sight(target, plan)
        return Still(try await SCScreenshotManager.captureImage(contentFilter: sight.filter, configuration: setup(sight.size, sight.part)), scale: sight.scale)
    }
    /// Every dot, in the colors of the display, which macOS keeps to when no others are named.
    static func setup(_ size: CGSize, _ part: CGRect?) -> SCStreamConfiguration {
        let setup = SCStreamConfiguration()
        (setup.width, setup.height) = (max(1, Int(size.width.rounded())), max(1, Int(size.height.rounded())))
        if let part { setup.sourceRect = part }
        setup.captureResolution = .best
        setup.pixelFormat = kCVPixelFormatType_32BGRA  // has room for what is see-through, such as a window's round corners
        setup.ignoreShadowsSingleWindow = true
        setup.showsCursor = false
        return setup
    }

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
