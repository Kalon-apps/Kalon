import AppKit
import Testing

@testable import Kalon

@MainActor @Suite(.serialized) struct WallpaperThatChanges {
    private let home = Home()
    init() {
        #expect(Project.ready)
        for name in ["b.jpg", "a.png", "c 10.heic", "c 9.heic", "notes.txt", ".hidden.jpg"] { home.write("x", to: "all/\(name)") }
        for name in ["night 1.jpg", "night 2.jpg"] { home.write("x", to: "dark/\(name)") }
    }
    private func plan(_ more: String = "") throws -> Wallpapers {
        let config = try home.config("[wallpaper]\nfolder = \"\(home.folder.path)/all\"\n" + more)
        #expect(config.problems.isEmpty, "\(config.problems)")
        return Wallpapers(config)
    }
    private func names(_ urls: [URL]) -> [String] { urls.map(\.lastPathComponent) }

    @Test func onlyPicturesInTheOrderOfTheirNames() throws {
        #expect(names(Wallpapers.pictures(in: home.folder.appendingPathComponent("all"))) == ["a.png", "b.jpg", "c 9.heic", "c 10.heic"])
        #expect(Wallpapers.pictures(in: home.folder.appendingPathComponent("nowhere")) == [])
    }
    @Test func itStaysUntilAPersonChoosesATime() throws {
        #expect(try plan().seconds == nil)
        #expect(try plan("change = \"30 minutes\"").seconds == 1800)
        #expect(try plan("change = \"1 day\"").seconds == 86400)
        let choices = try #require(SettingsList.of("wallpaper").first { $0.key == "change" }).options
        for choice in choices where choice != "never" { #expect(try plan("change = \"\(choice)\"").seconds ?? 0 > 0, "\(choice)") }
    }
    @Test func theNextOneInOrderAndRoundAgain() throws {
        let wallpapers = try plan("order = \"by name\"")
        let all = Wallpapers.pictures(in: home.folder.appendingPathComponent("all"))
        #expect(wallpapers.next(after: all[1], isDark: false) == all[2] && wallpapers.next(after: all[3], isDark: false) == all[0])
        #expect(wallpapers.next(after: URL(fileURLWithPath: "/elsewhere.jpg"), isDark: true) == all[0])
    }
    @Test func aRandomOneIsNeverTheSameAgain() throws {
        let wallpapers = try plan("order = \"random\"")
        let now = Wallpapers.pictures(in: home.folder.appendingPathComponent("all"))[1]
        for _ in 0..<40 { #expect(wallpapers.next(after: now, isDark: false) != now) }
    }
    @Test func lightAndDarkCanEachHaveAFolder() throws {
        let wallpapers = try plan("dark_folder = \"\(home.folder.path)/dark\"\norder = \"by name\"")
        #expect(wallpapers.next(after: nil, isDark: true)?.lastPathComponent == "night 1.jpg")
        #expect(wallpapers.next(after: nil, isDark: false)?.lastPathComponent == "a.png")
        // Turning dark must bring a dark picture, but one that is already from there may stay.
        let day = home.folder.appendingPathComponent("all/a.png")
        let night = home.folder.appendingPathComponent("dark/night 2.jpg")
        #expect(wallpapers.misplaced(day, isDark: true) && !wallpapers.misplaced(night, isDark: true) && wallpapers.misplaced(night, isDark: false))
        #expect(try !plan().misplaced(night, isDark: true), "one folder for both changes nothing")
    }
    @Test func aFolderWithNothingInItChangesNothing() throws {
        #expect(Wallpapers(try home.config("[wallpaper]\nfolder = \"/nowhere\"")).next(after: nil, isDark: false) == nil)
        home.write("x", to: "one/only.jpg")
        let only = home.folder.appendingPathComponent("one/only.jpg")
        #expect(Wallpapers(try home.config("[wallpaper]\nfolder = \"\(home.folder.path)/one\"")).next(after: only, isDark: false) == nil)
    }
    @Test func theTimerAndTheTurnToDarkBringTheNextOne() async throws {
        let key = "wallpaper changed"
        let soonest = WallpaperTurn.soonest
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            WallpaperTurn.soonest = soonest
        }
        WallpaperTurn.soonest = 0.1
        var started = 0
        let turn = WallpaperTurn { _, _ in
            started += 1
            return nil
        }
        // A side of its own, so that it is the same on a Mac that is dark.
        func use(_ text: String, _ mode: String = "light") throws {
            turn.use(try home.config("[wallpaper]\nfolder = \"\(home.folder.path)/all\"\n\(text)\n[theme]\nmode = \"\(mode)\""), home.file)
        }
        try use("")
        UserDefaults.standard.set(Date().addingTimeInterval(-400), forKey: key)
        try use("change = \"5 minutes\"")
        #expect(await wait(2) { started == 1 }, "it was due")
        try use("change = \"5 minutes\"")
        try await Task.sleep(for: .milliseconds(300))
        #expect(started == 1, "and not again before its time")
        try use("change = \"never\"")
        #expect(UserDefaults.standard.object(forKey: key) == nil)
        let folders = "dark_folder = \"\(home.folder.path)/dark\""
        try use(folders)
        #expect(started == 1)
        try use(folders, "dark")
        #expect(started == 2)
    }
    /// The time goes on while the bar starts again, and a Mac that slept through it changes soon after it wakes.
    @Test func theTimeIsCountedFromTheLastChange() {
        let now = Date()
        #expect(abs(WallpaperTurn.wait(1800, since: now.addingTimeInterval(-600), now: now) - 1200) < 1)
        #expect(WallpaperTurn.wait(1800, since: now.addingTimeInterval(-9000), now: now) <= 5)
        #expect(WallpaperTurn.wait(1800, since: nil, now: now) == 1800)
        #expect(WallpaperTurn.wait(1800, since: now.addingTimeInterval(9000), now: now) == 1800, "the clock was set back")
    }
}
