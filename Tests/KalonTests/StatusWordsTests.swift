import AppKit
import Testing

@testable import Kalon

/// The menu of an icon with a status begins with that status as a word. Icons, words and copies are made up; the screen is not copied and no app is asked.
@MainActor @Suite(.serialized) struct AWordStandsForAPicture {
    @MainActor private final class World {
        private(set) var source: MenuBarIconsSource
        private(set) var wishes = 0
        var pid: pid_t = 5, started = Date(timeIntervalSinceNow: -3600), updated: Date?
        private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-words-\(UUID().uuidString)"), before = MenuBarArt.elsewhere
        init(_ colors: IconColors = .macOS) {
            MenuBarArt.elsewhere = folder
            source = MenuBarIconsSource()
            start(colors)
        }
        deinit {
            try? FileManager.default.removeItem(at: folder)
            MainActor.assumeIsolated { MenuBarArt.elsewhere = before }
        }
        /// As after a start of the bar: it knows what is on the disk.
        func start(_ colors: IconColors = .macOS) {
            Rehearsal.unseen = true
            source = MenuBarIconsSource()
            (source.peeks, source.colors, source.settling) = (false, colors, 0)
            source.renew = { [unowned self] _, _ in wishes += 1 }
            source.take([fresh])
        }
        var fresh: MenuBarIcon {
            var icon = MadeUp.icon("Teams", pid: pid, said: "Teams")
            (icon.started, icon.updated) = (started, updated)
            return icon
        }
        var icon: MenuBarIcon { source.icons[0] }
        /// The bar copies the icon while its menu begins with this word, or with another one by the time it is done.
        func copy(_ picture: CGImage, _ word: String?, then after: String?? = nil) {
            _ = MenuBarArt.keep(picture, for: icon)
            source.saw([icon], [.init(icon: icon, before: word, after: after ?? word)])
        }
        func says(_ word: String) { source.hear(word, icon) }
        /// The colour of the disc, or `nil` where no status is shown.
        var disc: String? {
            guard icon.statusFrom != nil, let picture = icon.picture else { return nil }
            let color = Drawn.color(picture, 27, 8)
            return color[0] > 180 && color[1] < 80 ? "red" : color[1] > 140 && color[0] < 120 ? "green" : "\(color)"
        }
        var files: Int { MenuBarArt.words(of: icon).count }
        /// Both words are known, and the icon is green.
        func learned() {
            copy(Drawn.busy, "Busy")
            says("Available")
            copy(Drawn.available, "Available")
            wishes = 0
        }
    }

    /// Changed from available to busy, and the dot was green for eight seconds more.
    @Test func aKnownWordShowsItsPictureAtOnce() {
        let world = World()
        world.copy(Drawn.available, "Available")
        #expect(world.disc == "green" && world.wishes == 0)
        world.says("Busy")
        #expect(world.disc == nil && world.wishes == 1, "nobody knows yet what that looks like, so no color rather than a wrong one, and one copy")
        world.copy(Drawn.busy, "Busy")
        #expect(world.disc == "red")
        for (word, color) in [("Available", "green"), ("Busy", "red"), ("Available", "green")] {
            world.says(word)
            #expect(world.disc == color)
        }
        #expect(world.wishes == 1, "and without a copy from then on")
    }
    @Test func aStartOfTheBarForgetsNothing() {
        let world = World()
        world.learned()
        world.start()
        world.says("Busy")
        #expect(world.disc == "red" && world.wishes == 0)
        world.source.take([])
        world.pid = 6
        world.source.take([world.fresh])
        world.says("Available")
        #expect(world.disc == "green", "nor does a start of the app")
    }
    /// The picture stays true for as long as the word stays the same, so ten minutes later there is still a color, and no copy is needed.
    @Test func theSameWordKeepsTheStatusTrue() {
        let world = World()
        world.learned()
        world.source.believed = 0.1
        Thread.sleep(forTimeInterval: 0.15)
        world.source.take(world.source.icons)
        #expect(world.disc == nil)
        world.says("Available")
        #expect(world.disc == "green" && world.wishes == 0)
    }
    /// With only one word known, the menu may as well begin with "Open".
    @Test func aWordThatNeverChangedProvesNothing() {
        let world = World()
        world.copy(Drawn.available, "Open")
        world.source.believed = 0.1
        Thread.sleep(forTimeInterval: 0.15)
        world.says("Open")
        world.source.take(world.source.icons)
        #expect(world.disc == nil)
    }
    @Test func aChangeDuringTheCopyIsNotLearned() {
        let world = World()
        world.learned()
        world.copy(Drawn.busy, "Available", then: "Away")
        #expect(world.disc == nil && world.wishes == 1)
        world.says("Available")
        #expect(world.disc == "green", "the word did not take over the red picture")
        world.copy(Drawn.available, nil, then: "Busy")
        #expect(world.disc == "red", "what is known for the new word counts, not what was copied on the way")
    }
    /// The app changes the word first and the dot a moment later.
    @Test func aNewWordWithTheOldPictureTakesASecondCopy() {
        let world = World()
        world.learned()
        world.says("Do not disturb")
        world.copy(Drawn.available, "Do not disturb")
        #expect(world.disc == nil && world.wishes == 2 && world.files == 2, "green may be left from before")
        world.copy(Drawn.busy, "Do not disturb")
        #expect(world.disc == "red" && world.files == 3, "the second one is believed")
    }
    @Test func aWordMayShareThePictureOfAnother() {
        let world = World()
        world.learned()
        world.says("In a call")
        for _ in 0..<2 { world.copy(Drawn.busy, "In a call") }
        #expect(world.disc == "red" && world.files == 3)
        world.says("Available")
        world.says("In a call")
        #expect(world.disc == "red")
    }
    @Test func aLaterCopyReplacesAnOlderOne() {
        let world = World()
        world.learned()
        world.copy(Drawn.violet, "Available")
        world.says("Busy")
        world.says("Available")
        #expect(world.icon.picture.map { Drawn.color($0, 8, 20)[2] > 200 } == true)
    }
    /// An unread number in the picture, about which the word says nothing.
    @Test func aWordWithEverOtherPicturesIsGivenUp() {
        let world = World()
        world.learned()
        world.copy(Drawn.plane, "Available")
        world.copy(Drawn.available, "Available")
        #expect(world.files == 0)
        world.copy(Drawn.busy, "Busy")
        #expect(world.disc == "red" && world.files == 0, "from here on it is as before: true for ten minutes after a copy")
        world.says("Available")
        #expect(world.disc == "red" && world.wishes == 0)
    }
    @Test func aClockOrASongIsGivenUp() {
        let world = World()
        for minute in 0..<30 {
            world.says("20:\(minute)")
            world.copy(Drawn.available, "20:\(minute)")
        }
        #expect(world.wishes <= 3 && world.files == 0 && world.disc == "green")
        let other = World()
        other.learned()
        for minute in 0..<30 {
            other.source.look()
            other.says("20:\(minute)")
            for _ in 0..<2 { other.copy(minute % 2 == 0 ? Drawn.available : Drawn.busy, "20:\(minute)") }
            #expect(other.files <= StatusWords.most)
        }
        #expect(other.files == 0)
    }
    /// The language of the app was changed: the words are new, one after the other, and the old ones make room.
    @Test func newWordsPushOutTheOldest() {
        let world = World()
        world.learned()
        for (word, picture) in [("Verfügbar", Drawn.available), ("Beschäftigt", Drawn.busy)] {
            world.says(word)
            for _ in 0..<2 { world.copy(picture, word) }
        }
        world.says("Verfügbar")
        #expect(world.disc == "green" && world.files == 4)
    }
    @Test func anUpdateOfTheAppMayBringOtherPictures() {
        let world = World()
        world.learned()
        (world.updated, world.started) = (Date(timeIntervalSinceNow: 5), Date(timeIntervalSinceNow: 5))
        world.start()
        world.says("Busy")
        #expect(world.files == 0 && world.disc == nil)
    }
    @Test func whatTheMenuSaysIsNotWrittenDown() throws {
        let world = World()
        world.copy(Drawn.available, "Signed in as somebody")
        let names = try FileManager.default.contentsOfDirectory(atPath: MenuBarArt.folder.path)
        #expect(names.count == 2 && !names.contains { $0.contains("somebody") }, "\(names)")
    }
    @Test func twoPicturesAreComparedAsAnEyeWould() throws {
        func look(_ picture: CGImage) throws -> StatusWords.Look { try #require(StatusWords.Look(MenuBarArt.trimmed(picture)!)) }
        func light(_ picture: CGImage) -> CGImage {
            Drawn.icon {
                $0.draw(picture, in: CGRect(x: 0, y: 0, width: 48, height: 48))
                $0.setBlendMode(.sourceAtop)
                $0.setFillColor(Drawn.white)
                $0.fill(CGRect(x: 0, y: 26, width: 48, height: 22))
                $0.fill(CGRect(x: 0, y: 0, width: 22, height: 48))
            }
        }
        let numbered = Drawn.icon {
            $0.draw(Drawn.available, in: CGRect(x: 0, y: 0, width: 48, height: 48))
            $0.setFillColor(Drawn.red)
            $0.fillEllipse(in: CGRect(x: 0, y: 28, width: 20, height: 20))
        }
        let green = try look(Drawn.available), overDark = try look(light(Drawn.available))
        #expect(green.isLike(green) && green.isLike(overDark), "macOS turns black to white over a dark wallpaper")
        for other in [Drawn.busy, numbered, Drawn.plane] {
            let other = try look(other)
            #expect(!green.isLike(other))
        }
    }
}

/// Which apps are asked for their word, and when.
@MainActor @Suite(.serialized) struct OnlyIconsWithAStatusAreAsked {
    private func ask(_ colors: IconColors, hidden: Set<String> = [], _ picture: CGImage, _ check: (MenuBarIconsSource, _ asked: @escaping () -> Int) async throws -> Void) async throws {
        MenuBarArt.elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-words-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: MenuBarArt.folder)
            MenuBarArt.elsewhere = nil
        }
        let icon = MadeUp.icon("Teams", pid: 5)
        _ = MenuBarArt.keep(picture, for: icon)
        let world = IconsAppearByThemselves.World([5: [icon]])
        defer { world.end() }
        var asked = 0
        world.source.apps.word = { _ in
            DispatchQueue.main.sync {
                asked += 1
                return "Available"
            }
        }
        (world.source.colors, world.source.hidden) = (colors, hidden)
        world.source.renew = { _, _ in }
        try await world.until { world.shown == ["Teams"] }
        try await world.settle(0.3)
        try await check(world.source) { asked }
    }
    @Test func nobodyElseIs() async throws {
        for (colors, hidden, picture) in [(IconColors.one, Set<String>(), Drawn.available), (.macOS, ["Teams"], Drawn.available), (.macOS, [], Drawn.plane)] {
            try await ask(colors, hidden: hidden, picture) { source, asked in
                source.awake()
                source.look()
                source.used(5)
                try await Task.sleep(for: .seconds(0.6))
                #expect(asked() == 0, "\(colors) \(hidden)")
            }
        }
    }
    /// The bar is awake every two seconds for the graphs of the control center.
    @Test func onceAMinuteAndWhenThereIsAReason() async throws {
        try await ask(.macOS, Drawn.available) { source, asked in
            let first = asked()
            #expect(first >= 1)
            for _ in 0..<30 { source.awake() }
            for _ in 0..<3 {  // some icons change their width every second
                source.news?.hear()
                try await Task.sleep(for: .seconds(0.4))
            }
            #expect(asked() == first)
            source.look()
            try await Task.sleep(for: .seconds(0.3))
            #expect(asked() > first)
            let second = asked()
            source.used(5)
            try await Task.sleep(for: .seconds(0.6))
            #expect(asked() == second + 1)
            source.used(7)
        }
    }
}
