import AppKit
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
