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
        forgetKept(plan)
        var copied = false, saved = false
        // With nothing done the one before is still the last, and the panel may not show this one in its place.
        defer { if !copied, !saved { Still.thumb(of: nil, to: plan.thumb) } }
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
            saved = true
            say("saved \(file.path)")
        }
        if plan.copy, !copied { throw Problem("The screenshot could not be copied.") }
        if !plan.save, let file = kept(png, plan) { say("kept \(file.path)") }
    }

    /// The extension can write into that folder, so nothing there is followed: a link is deleted and not what it leads to, and a new file
    /// is never written through one.
    private static func forgetKept(_ plan: Plan) {
        guard let keep = plan.keep else { return }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: keep)) ?? [] where name.hasPrefix("Screenshot ") && name.hasSuffix(".png") {
            try? FileManager.default.removeItem(atPath: keep + "/" + name)
        }
    }
    /// Only the person may read it. Without room for it there is none, which is no problem: it was copied.
    private static func kept(_ png: Data, _ plan: Plan) -> URL? {
        guard let keep = plan.keep, let file = try? plan.newFile(in: URL(fileURLWithPath: keep, isDirectory: true)) else { return nil }
        let number = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard number >= 0 else { return nil }
        do {
            try FileHandle(fileDescriptor: number, closeOnDealloc: true).write(contentsOf: png)
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }
}
