import AppKit
import ScreenCaptureKit
import Testing

@testable import kalon_record

/// `kalon-record screen shot=yes …`: what is asked for. Nothing here looks at the screen.
@Suite struct ScreenshotProgramPlan {
    @Test func theWordsAreRead() {
        let plan = Plan(["window", "shot=yes", "delay=5", "copy=yes", "save=no", "thumb=/x/last-shot.png"])
        #expect(plan.what == .window && plan.shot && plan.countdown == 5 && plan.copy && !plan.save && plan.thumb == "/x/last-shot.png")
        #expect(!Plan(["screen"]).shot && Plan([]).thumb == nil)
        #expect(Plan(["shot=yes"]).copy && Plan(["shot=yes"]).save, "both, when nothing is said")
        #expect(!Plan(["shot=yes", "copy=no"]).copy)
    }
    @Test func aPictureThatIsKeptNowhereIsCopied() {
        let plan = Plan(["shot=yes", "copy=no", "save=no"])
        #expect(plan.copy && !plan.save)
    }
    /// The bar passes the settings for films along too. None of them is about a screenshot, and the other way round.
    @Test func filmsAndScreenshotsKeepTheirOwnCountdown() {
        #expect(Plan(["shot=yes", "countdown=3"]).countdown == 0)
        #expect(Plan(["shot=yes", "countdown=3", "delay=10"]).countdown == 10)
        #expect(Plan(["delay=10", "countdown=3"]).countdown == 3 && Plan(["delay=10"]).countdown == 0)
        #expect(Plan(["shot=yes", "delay=none"]).countdown == 0 && Plan(["shot=yes", "delay=inf"]).countdown == 0 && Plan(["shot=yes", "delay=1e9"]).countdown == 60)
        let sound = Plan(["shot=yes", "sound=both"])
        #expect(!sound.microphone && !sound.macSound, "or macOS would ask for the microphone")
    }
    /// The whole screen could be taken unnoticed. Regions and windows are chosen by hand.
    @Test func fromOutsideOnlyTheWholeScreenHasToCountDown() {
        #expect(Plan(["screen", "shot=yes", "announce=outside"]).countdown == 3)
        #expect(Plan(["screen", "shot=yes", "announce=outside", "delay=10"]).countdown == 10)
        #expect(Plan(["region", "shot=yes", "announce=outside"]).countdown == 0)
        #expect(Plan(["announce=outside", "shot=yes", "window"]).countdown == 0)
        #expect(Plan(["region", "announce=outside"]).countdown == 3, "a film from outside always does")
    }
    @Test func theNameSaysWhatItIsAndIsNeverOneThatIsThere() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-shot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let plan = Plan(["shot=yes", "folder=\(folder.path)"])
        let day = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 18, minute: 3, second: 12)))
        let first = try plan.newFile(at: day)
        #expect(first.lastPathComponent == "Screenshot 2026-12-27 at 18.03.12.png")
        try Data().write(to: first)
        #expect(try plan.newFile(at: day).lastPathComponent == "Screenshot 2026-12-27 at 18.03.12 2.png")
        let gone = #expect(throws: Problem.self) { try Plan(["shot=yes", "folder=/dev/null/x"]).newFile() }
        #expect(gone?.errorDescription == "The screenshot cannot be saved in /dev/null/x.")
    }
}

/// Choosing what a screenshot is of, as if the mouse and keys did it. Nothing is shown.
@MainActor @Suite struct ScreenshotProgramChoosing {
    /// Without a window, a place in it is the place in the view.
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    private func drag(_ view: PickView, to x: CGFloat, _ y: CGFloat) {
        view.mouseDown(with: mouse(.leftMouseDown, 100, 100))
        view.mouseDragged(with: mouse(.leftMouseDragged, x, y))
        view.mouseUp(with: mouse(.leftMouseUp, x, y))
    }
    @Test func lettingGoTakesTheRegion() {
        let view = PickView(.region, shot: true, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        var got: [CGRect?] = []
        view.picked = { box, window in if window == nil { got.append(box) } }
        view.mouseUp(with: mouse(.leftMouseUp, 5, 5))
        drag(view, to: 105, 104)
        #expect(got.isEmpty && view.box == nil, "a click, or a frame too small to see")
        drag(view, to: 400, 300)
        #expect(got == [CGRect(x: 100, y: 100, width: 300, height: 200)])
    }
    @Test func aFilmStillWaitsForReturn() {
        let view = PickView(.region, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        var got = 0
        view.picked = { _, _ in got += 1 }
        drag(view, to: 400, 300)
        #expect(got == 0 && view.box == CGRect(x: 100, y: 100, width: 300, height: 200))
        #expect(view.words == "300 × 200   Return to record   Esc to leave")
    }
    @Test func theWordsFit() {
        let region = PickView(.region, shot: true, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        #expect(region.words == "Drag a frame.   Esc to leave")
        region.box = CGRect(x: 0, y: 0, width: 300, height: 200)
        #expect(region.words == "300 × 200   Release to take a screenshot   Esc to leave")
        #expect(PickView(.window, shot: true, frame: .zero).words == "Click a window to take a screenshot of it.   Esc to leave")
        #expect(PickView(.window, frame: .zero).words == "Click a window to record it.   Esc to leave")
    }
}

/// Copying, saving and the small picture, with a made-up picture, a folder and a clipboard of its own. One after the other: as many
/// at once as this Mac has cores, all waiting for macOS's clipboards, wait forever.
@Suite(.serialized) final class ScreenshotProgramKeeping {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-shot-\(UUID().uuidString)")
    private let board = NSPasteboard(name: .init("kalon-test-\(UUID().uuidString)"))
    private var said: [String] = []
    private var thumb: URL { folder.appendingPathComponent("last-shot.png") }
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit {
        board.releaseGlobally()
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try? FileManager.default.removeItem(at: folder)
    }

    /// Red, in the colors of a newer display, with a see-through corner at the top left.
    private func picture(_ width: Int, _ height: Int, space: CFString = CGColorSpace.displayP3) throws -> Still {
        let page = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: space)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        page.setFillColor(CGColor(colorSpace: CGColorSpace(name: space)!, components: [1, 0, 0, 1])!)
        page.fill(CGRect(x: 0, y: 0, width: width, height: height))
        page.clear(CGRect(x: 0, y: height * 9 / 10, width: width / 10, height: height / 10))
        return Still(try #require(page.makeImage()), scale: 2)
    }
    private func plan(_ words: String...) -> Plan { Plan(["screen", "shot=yes", "folder=\(folder.path)", "thumb=\(thumb.path)"] + words) }
    private func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    @Test func everyDotItsColorAndTheClearCornerAreKept() throws {
        let data = try #require(try picture(800, 500).png())
        let back = try #require(NSBitmapImageRep(data: data))
        #expect(back.pixelsWide == 800 && back.pixelsHigh == 500)
        #expect(back.size == NSSize(width: 400, height: 250), "as large as it was on the screen")
        #expect(back.cgImage?.colorSpace?.name == CGColorSpace.displayP3)
        #expect(back.colorAt(x: 5, y: 5)?.alphaComponent == 0 && back.colorAt(x: 400, y: 250)?.alphaComponent == 1)
        #expect(back.colorAt(x: 400, y: 250)?.redComponent == 1)
    }
    @Test func copiedThenSavedAndTheSmallPictureBeforeBoth() throws {
        var seen: [Bool] = []
        try Screenshot.keep(picture(800, 500), plan(), on: board) {
            said.append($0)
            seen.append(FileManager.default.fileExists(atPath: thumb.path))
        }
        let name = try #require(try files().first { $0.hasPrefix("Screenshot ") })
        #expect(said == ["copied", "saved \(folder.path)/\(name)"] && seen == [true, true])
        #expect(try board.data(forType: .png) == Data(contentsOf: folder.appendingPathComponent(name)))
        #expect(NSImage(pasteboard: board)?.size == NSSize(width: 400, height: 250))
    }
    @Test func onlyWhatWasAskedForIsDone() throws {
        board.clearContents()
        board.setString("before", forType: .string)
        try Screenshot.keep(picture(100, 100), plan("copy=no"), on: board) { said.append($0) }
        #expect(said.count == 1 && said[0].hasPrefix("saved ") && board.string(forType: .string) == "before")
        said = []
        let before = try files()
        try Screenshot.keep(picture(100, 100), plan("save=no"), on: board) { said.append($0) }
        #expect(try said == ["copied"] && files() == before && board.string(forType: .string) == nil)
    }
    @Test func aFolderThatCannotBeWrittenStillLeavesACopy() throws {
        let shut = folder.appendingPathComponent("shut")
        try FileManager.default.createDirectory(at: shut, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o555])
        let problem = #expect(throws: Problem.self) {
            try Screenshot.keep(picture(100, 100), plan("folder=\(shut.path)"), on: board) { said.append($0) }
        }
        #expect(problem?.errorDescription == "The screenshot cannot be saved in \(shut.path).")
        #expect(said == ["copied"] && board.data(forType: .png) != nil)
    }
    @Test func twoInOneSecondAreTwoFiles() throws {
        for _ in 0..<3 { try Screenshot.keep(picture(60, 60), plan("copy=no"), on: board) { said.append($0) } }
        #expect(Set(said).count == 3)
        #expect(try files().filter { $0.hasPrefix("Screenshot ") }.count == 3)
    }

    // MARK: one that is saved nowhere
    /// It is kept as a file, so that it can be dragged out of the panel: only the last one, and only for the person.
    @Test func withoutSavingTheLastOneIsKept() throws {
        let own = folder.appendingPathComponent("own")
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        func kept() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: own.path).sorted() }
        for name in ["data.json", "last-film.png", "Screenshot 2026-01-01 at 10.00.00.png", "Screenshot 2026-01-01 at 10.00.00 2.png"] {
            try Data("old".utf8).write(to: own.appendingPathComponent(name))
        }
        try Screenshot.keep(picture(100, 100), plan("save=no", "keep=\(own.path)"), on: board) { said.append($0) }
        let name = try #require(try kept().first)
        #expect(try kept() == [name, "data.json", "last-film.png"])
        #expect(name.range(of: #"^Screenshot \d{4}-\d\d-\d\d at \d\d\.\d\d\.\d\d\.png$"#, options: .regularExpression) != nil && !name.contains("2026-01-01"), "\(name)")
        let file = own.appendingPathComponent(name)
        #expect(said == ["copied", "kept \(file.path)"])
        #expect(try board.data(forType: .png) == Data(contentsOf: file))
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try files().filter { $0.hasPrefix("Screenshot") }.isEmpty, "and none in the folder for screenshots")
        // Saved again: that file is enough.
        said = []
        try Screenshot.keep(picture(100, 100), plan("keep=\(own.path)"), on: board) { said.append($0) }
        #expect(said.count == 2 && said.last?.hasPrefix("saved ") == true)
        #expect(try kept() == ["data.json", "last-film.png"])
    }
    /// The extension writes into that folder too. A link it left there leads nowhere: it goes, and what it pointed at stays.
    @Test func whatLiesThereIsNotFollowed() throws {
        let own = folder.appendingPathComponent("own"), other = folder.appendingPathComponent("other")
        for one in [own, other] { try FileManager.default.createDirectory(at: one, withIntermediateDirectories: true) }
        try Data("mine".utf8).write(to: other.appendingPathComponent("Screenshot 1.png"))
        try FileManager.default.createSymbolicLink(at: own.appendingPathComponent("Screenshot 2.png"), withDestinationURL: other)
        try FileManager.default.createSymbolicLink(at: own.appendingPathComponent("Screenshot 3.png"), withDestinationURL: other.appendingPathComponent("Screenshot 1.png"))
        try Screenshot.keep(picture(100, 100), plan("save=no", "keep=\(own.path)"), on: board) { said.append($0) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: own.path).count == 1)
        #expect(try Data(contentsOf: other.appendingPathComponent("Screenshot 1.png")) == Data("mine".utf8))
    }
    /// When that folder is also the one for screenshots, everything in it is the person's.
    @Test func savedOnesAreNeverCleanedUp() throws {
        try Data("saved".utf8).write(to: folder.appendingPathComponent("Screenshot 1.png"))
        try Screenshot.keep(picture(100, 100), plan("save=no", "keep=\(folder.path)"), on: board) { said.append($0) }
        #expect(said == ["copied"])
        #expect(try files().contains("Screenshot 1.png"))
    }
    @Test func oneThatCannotBeKeptIsNoProblem() throws {
        try Screenshot.keep(picture(100, 100), plan("save=no", "keep=/dev/null/x"), on: board) { said.append($0) }
        #expect(said == ["copied"])
    }
    /// The bar still means the one before then, so its panel may not show this one.
    @Test func nothingDoneLeavesNoSmallPicture() throws {
        let shut = folder.appendingPathComponent("shut")
        try FileManager.default.createDirectory(at: shut, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o555])
        #expect(throws: Problem.self) { try Screenshot.keep(picture(100, 100), plan("copy=no", "folder=\(shut.path)"), on: board) { said.append($0) } }
        #expect(said.isEmpty && !FileManager.default.fileExists(atPath: thumb.path))
    }

    @Test func theSmallPictureIsAtMostAsWideAsThePanelNeeds() throws {
        for (width, height, small) in [(2800, 1750, (560, 350)), (3024, 1964, (560, 364)), (300, 200, (300, 200)), (560, 4000, (560, 4000)), (5000, 1, (560, 1))] {
            Still.thumb(of: try picture(width, height), to: thumb.path)
            let made = try #require(NSBitmapImageRep(data: Data(contentsOf: thumb)))
            #expect((made.pixelsWide, made.pixelsHigh) == small, "\(width) × \(height)")
        }
        Still.thumb(of: try picture(1120, 700), to: thumb.path)
        let made = try #require(NSBitmapImageRep(data: Data(contentsOf: thumb)))
        #expect(made.colorAt(x: 3, y: 3)?.alphaComponent == 0 && made.colorAt(x: 280, y: 175)?.redComponent ?? 0 > 0.98)
    }
    /// The panel would show the wrong one.
    @Test func anOldSmallPictureNeverStandsForANewOne() throws {
        try Data("old".utf8).write(to: thumb)
        Still.thumb(of: nil, to: thumb.path)
        #expect(try files().isEmpty)
        Still.thumb(of: try picture(10, 10), to: nil)
        Still.thumb(of: try picture(10, 10), to: "/dev/null/x.png")  // no word, no crash
    }
    @Test func aSmallPictureThatFailsIsNoProblem() throws {
        try Screenshot.keep(picture(100, 100), plan("thumb=/dev/null/x.png"), on: board) { said.append($0) }
        #expect(said.count == 2)
    }
}

/// How macOS is asked for the picture, and how a run ends. The picture itself is made up.
@Suite final class ScreenshotProgramRun {
    private let board = NSPasteboard(name: .init("kalon-test-\(UUID().uuidString)"))
    private var said: [String] = []
    deinit { board.releaseGlobally() }

    @Test func everyDotIsAskedForWithoutThePointer() {
        let whole = Screenshot.setup(CGSize(width: 3024, height: 1964), nil)
        #expect(whole.width == 3024 && whole.height == 1964 && !whole.showsCursor && whole.sourceRect.isEmpty)
        #expect(whole.pixelFormat == kCVPixelFormatType_32BGRA && whole.captureResolution == .best)
        #expect(whole.ignoreShadowsSingleWindow && !whole.shouldBeOpaque, "round corners stay see-through")
        let part = Screenshot.setup(CGSize(width: 599.6, height: 0.2), CGRect(x: 10, y: 20, width: 300, height: 200))
        #expect(part.sourceRect == CGRect(x: 10, y: 20, width: 300, height: 200) && part.width == 600 && part.height == 1)
    }
    @Test func itEndsWellOrWithWords() async throws {
        let page = try #require(
            CGContext(
                data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let still = Still(try #require(page.makeImage()))
        let plan = Plan(["shot=yes", "save=no"])
        #expect(await Screenshot.run(plan, on: board, say: { said.append($0) }) { still } == 0)
        #expect(said == ["copied"])
        let count = board.changeCount
        #expect(await Screenshot.run(plan, on: board, say: { said.append($0) }) { throw Problem("The window is gone.") } == 1)
        #expect(said == ["copied", "problem The window is gone."] && board.changeCount == count, "what was copied before stays")
    }
    /// Only a menu that is still closing is in the way. After a delay it may be what the screenshot is about.
    @Test func afterADelayAnOpenMenuIsInThePicture() {
        #expect(Plan(["shot=yes", "without=43"]).closing == 43)
        #expect(Plan(["shot=yes", "without=43", "delay=5"]).closing == nil)
        #expect(Plan(["without=43", "countdown=5"]).closing == 43, "a film leaves it out for its first second, as ever")
    }
    @Test func theWarningSaysWhatIsComing() {
        #expect(Session.warning(Plan(["shot=yes"]), 3) == "Another program is taking a screenshot in 3. Click here to cancel.")
        #expect(Session.warning(Plan([]), 3) == "Another program started a screen recording. It begins in 3. Click here to cancel.")
    }
}
