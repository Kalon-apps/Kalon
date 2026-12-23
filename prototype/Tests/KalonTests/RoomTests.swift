import AppKit
import Testing

@testable import Kalon

/// The bar at another edge: the window manager's gaps go along, and what the person chose stays.
@Suite struct RoomForTheBar {
    private let file = """
        local settings = {
            dwindle = { useGlobalGaps = true },
            gaps = {
                fullscreenUsesOuterGaps = true,
                outer = {
                    bottom = 8,
                    left = 14,
                    right = 15.5,
                    top = 46,
                },
                size = 10,
            },
            monitorGapOverrides = {},
            other = { top = 3 },
        }
        """
    @Test func theSpaceBesideTheBarIsTheOneAskedFor() {
        let own: WindowRoom.Edges = ["top": 14, "bottom": 8, "left": 14, "right": 15]
        func go(_ gaps: WindowRoom.Edges, _ before: WindowRoom.Edges, _ edge: String, _ gap: Double) -> (WindowRoom.Edges, WindowRoom.Edges) {
            let new = WindowRoom.added(gaps, before: before, [edge: 45], gap: gap, notch: 32)
            return (WindowRoom.moved(gaps, from: before, to: new), new)
        }
        var (gaps, added) = go(own, [:], "left", 6)
        #expect(gaps == ["top": 46, "bottom": 8, "left": 51, "right": 15])
        (gaps, added) = go(gaps, added, "left", 20)
        #expect(gaps["left"] == 65)
        let again = go(gaps, added, "left", 20)
        #expect(again.0 == gaps && again.1 == added)
        (gaps, added) = go(gaps, added, "right", 0)
        #expect(gaps == ["top": 46, "bottom": 8, "left": 14, "right": 45])
        (gaps, added) = go(gaps, added, "top", 10)
        #expect(gaps == ["top": 55, "bottom": 8, "left": 14, "right": 15])
        #expect(WindowRoom.added(own, before: [:], [:], gap: 20, notch: 32)["left"] == 0)  // a bar that hides itself takes nothing
    }
    /// Bars at three edges, one more, one less, and none at all: each edge has room for what stands there, and the person's own gaps come back.
    @Test func severalBarsAtOnce() {
        let own: WindowRoom.Edges = ["top": 14, "bottom": 8, "left": 14, "right": 15]
        var (gaps, before): (WindowRoom.Edges, WindowRoom.Edges) = (own, [:])
        for (bars, wanted) in [
            (["top": 40.0, "left": 46], ["top": 46.0, "bottom": 8, "left": 52, "right": 15]), (["top": 80, "left": 46, "bottom": 30], ["top": 86, "bottom": 36, "left": 52, "right": 15]),
            (["bottom": 30], ["top": 46, "bottom": 36, "left": 14, "right": 15]), ([:], ["top": 46, "bottom": 8, "left": 14, "right": 15]),
        ] {
            let added = WindowRoom.added(gaps, before: before, bars, gap: 6, notch: 32)
            (gaps, before) = (WindowRoom.moved(gaps, from: before, to: added), added)
            #expect(gaps == wanted, "\(bars)")
        }
        #expect(WindowRoom.moved(gaps, from: before, to: [:]) == own)
    }
    @Test func roundTheScreenAndBack() throws {
        let start = try #require(WindowRoom.read(file))
        #expect(start == ["top": 46, "bottom": 8, "left": 14, "right": 15.5])
        func taken(_ edge: String) -> WindowRoom.Edges { WindowRoom.taken([edge: ["left", "right"].contains(edge) ? 45 : 39], notch: 32) }
        // The gap at the top has room for the bar already, so turning it on changes nothing.
        let known = WindowRoom.guess(start, taken("top"))
        #expect(WindowRoom.moved(start, from: known, to: taken("top")) == start)
        let left = WindowRoom.moved(start, from: known, to: taken("left"))
        #expect(left == ["top": 39, "bottom": 8, "left": 59, "right": 15.5])  // still below the notch
        let right = WindowRoom.moved(left, from: taken("left"), to: taken("right"))
        #expect(right["left"] == 14 && right["right"] == 60.5)
        let text = WindowRoom.write(right, into: file)
        #expect(WindowRoom.read(text) == right && text.contains("other = { top = 3 }") && text.contains("right = 60.5,") && text.contains("size = 10"))
        #expect(WindowRoom.write(WindowRoom.moved(right, from: taken("right"), to: taken("top")), into: text) == file)
    }
    @Test func smallGapsAreMadeLarger() {
        let gaps = ["top": 8.0, "bottom": 8, "left": 8, "right": 8]
        let taken = WindowRoom.taken(["left": 45], notch: 0)
        #expect(WindowRoom.moved(gaps, from: WindowRoom.guess(gaps, taken), to: taken) == ["top": 8, "bottom": 8, "left": 53, "right": 8])
    }
    @Test(arguments: ["", "gaps = {}", "gaps = { outer = { top = 1 } }", "gaps = { outer = { top = x, bottom = 1, left = 1, right = 1 } }"])
    func aFileItDoesNotKnowIsLeftAlone(_ text: String) {
        #expect(WindowRoom.read(text) == nil)
    }
    /// A folder with a settings file in it, or without one, and a bar that asks for room there.
    private final class Place {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("room-\(UUID().uuidString)")
        var file: URL { folder.appendingPathComponent("galene/settings.luau") }
        lazy var room = WindowRoom(memory: folder.appendingPathComponent("memory.json"), delay: 0.05) { [unowned self] in file }
        var gaps: WindowRoom.Edges? { (try? String(contentsOf: file, encoding: .utf8)).flatMap(WindowRoom.read) }

        func put(_ text: String) throws {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: .atomic)
        }
        func ask(_ edge: String) { room.use(true, bars: [edge: 45], gap: 6, notch: 32) }
        @MainActor func become(_ wanted: WindowRoom.Edges) async throws -> Bool {
            for _ in 0..<100 where gaps != wanted { try await Task.sleep(for: .milliseconds(20)) }
            return gaps == wanted
        }
        deinit { try? FileManager.default.removeItem(at: folder) }
    }
    private func text(_ top: Double, _ bottom: Double, _ left: Double, _ right: Double) -> String {
        WindowRoom.write(["top": top, "bottom": bottom, "left": left, "right": right], into: file)
    }
    @MainActor @Test(arguments: ["top", "bottom", "left", "right"]) func everyEdgeIsKeptClearAlsoAfterAChangeByHand(_ edge: String) async throws {
        let place = Place()
        try place.put(text(14, 8, 14, 15))
        var kept: WindowRoom.Edges = ["top": 46, "bottom": 8, "left": 14, "right": 15]
        kept[edge] = 51
        place.ask(edge)
        #expect(place.gaps == kept)
        try place.put(text(14, 8, 14, 15))
        #expect(try await place.become(kept), "\(edge): someone wrote other gaps, now \(place.gaps ?? [:])")
        place.ask(edge)
        #expect(place.gaps == kept)
        place.ask(edge == "top" ? "bottom" : "top")
        #expect(place.gaps?[edge] == ["bottom": 8, "left": 14, "right": 15, "top": 46][edge], "the person's own gap comes back")
    }
    @MainActor @Test func aFileThatComesLaterIsUnderstoodToo() async throws {
        let place = Place()
        place.ask("left")
        #expect(place.gaps == nil)
        try place.put(text(8, 8, 8, 8))
        #expect(try await place.become(["top": 40, "bottom": 8, "left": 51, "right": 8]))
        // The settings of one window manager copied to another: the numbers say that there is room already.
        try FileManager.default.removeItem(at: place.file.deletingLastPathComponent())
        try await Task.sleep(for: .milliseconds(150))
        try place.put(text(40, 8, 51, 8))
        place.ask("right")
        #expect(place.gaps == ["top": 40, "bottom": 8, "left": 8, "right": 51])
    }
    @MainActor @Test func offLeavesTheGapsAlone() async throws {
        let place = Place()
        try place.put(text(14, 8, 14, 15))
        place.ask("left")
        place.room.use(false, bars: ["left": 45], gap: 6, notch: 32)
        try place.put(text(1, 2, 3, 4))
        try await Task.sleep(for: .milliseconds(200))
        #expect(place.gaps == ["top": 1, "bottom": 2, "left": 3, "right": 4])
    }
    /// The one that runs reads the file, so that is the one to write to.
    @Test func theWindowManagerInUseIsTheOneThatRuns() {
        func settings(_ running: [String], here: [String] = ["galenectl", "omniwmctl"]) -> String? {
            WindowManager.inUse(running: ["com.apple.finder"] + running) { here.contains($0.tool) }?.settings
        }
        #expect(settings(["dev.galene.Galene"]) == "~/.config/galene")
        #expect(settings(["dev.galene.Galene.dev"]) == "~/.config/galene-dev")
        #expect(settings(["com.barut.OmniWM"]) == "~/.config/omniwm")
        #expect(settings(["com.barut.OmniWM.dev"]) == "~/.config/omniwm-dev")
        #expect(settings([]) == "~/.config/galene")
        #expect(settings([], here: ["omniwmctl"]) == "~/.config/omniwm")
        #expect(settings([], here: []) == nil)
    }
    /// Reads the person's real files, when there are any, and writes nothing.
    @Test func theRealFileIsUnderstood() throws {
        for manager in WindowManager.known {
            guard let text = try? String(contentsOf: manager.file, encoding: .utf8) else { continue }
            #expect(WindowRoom.write(try #require(WindowRoom.read(text)), into: text) == text)
        }
    }
}

@MainActor @Suite struct LongLines {
    init() { #expect(Project.ready) }
    private func widget(_ feed: String, vertical: Bool = false, style: Table = [:]) -> ContentWidget {
        let config = Config(user: ["style": style], dir: Project.store)
        let look = Look(config: config, theme: Theme(config: config), vertical: vertical, thickness: 40)
        let name = "line-\(UUID().uuidString)"
        FeedSource.shared.accept(Feed(Data(feed.utf8)), for: name)
        let widget = ContentWidget(Style(name: name, look: look), ExtensionKind.self)
        widget.refresh()
        widget.setFrameSize(vertical ? NSSize(width: 40, height: widget.length) : NSSize(width: widget.length, height: 40))
        widget.layout()
        return widget
    }
    private func moving<T>(_ widget: ContentWidget, _: T.Type) -> T? { widget.layer?.sublayers?.lazy.compactMap { $0 as? T }.first }
    private let long = String(repeating: "Now we are one in everlasting peace ", count: 3)

    /// What fades out beside the picture must not run under it, however close the two stand.
    @Test(arguments: [0.0, 3, 6, 16]) func aLineNeverRunsUnderItsPicture(_ gap: Double) throws {
        guard !Motion.still else { return }
        for side in ["before", "after"] {
            let long = widget(#"{"text":"\#(long)","seconds":5,"icon":"wave"}"#, style: ["icon_gap": gap, "icon_side": side])
            let line = try #require(moving(long, GlideLayer.self)).frame
            let wave = try #require(moving(long, WaveLayer.self))
            let picture = NSRect(origin: wave.position, size: .zero).insetBy(dx: -WaveLayer.Shape.small.size.width / 2, dy: 0)
            #expect(side == "before" ? line.minX >= picture.maxX + gap / 2 - 0.01 : line.maxX <= picture.minX - gap / 2 + 0.01, "\(line) \(picture)")
        }
    }
    @Test func onlyALineThatIsTooLongGlides() {
        let gliding = widget(#"{"text":"\#(long)","seconds":5}"#)
        let first = moving(gliding, GlideLayer.self)
        #expect(first != nil || Motion.still)
        gliding.refresh()
        gliding.layout()
        #expect(moving(gliding, GlideLayer.self) === first, "the same line must not begin again")
        FeedSource.shared.accept(Feed(Data(#"{"text":"\#(long)","seconds":4}"#.utf8)), for: gliding.name)
        gliding.refresh()
        gliding.layout()
        #expect(moving(gliding, GlideLayer.self) !== first || Motion.still, "sung a second time")
        #expect(moving(widget(#"{"text":"Short","seconds":5}"#), GlideLayer.self) == nil)
        #expect(moving(widget(#"{"text":"\#(long)"}"#), GlideLayer.self) == nil)
        for seconds in [0.3, 2, 5, 60] {
            let times = GlideLayer.times(distance: 200, seconds: seconds)
            #expect(times.wait > 0 && times.move > 0 && times.wait + times.move < seconds)
        }
    }
    @Test func aWaveCanBeTheIcon() {
        let short = widget(#"{"text":"Short","icon":"wave","wave":true}"#)
        let wave = moving(short, WaveLayer.self)
        #expect(wave?.dances == true && short.length > widget(#"{"text":"Short"}"#).length)
        #expect((wave?.frame.maxX ?? 99) < short.length / 2, "it stands before the words")
        let both = widget(#"{"text":"\#(long)","icon":"wave","wave":true,"seconds":5}"#)
        #expect(moving(both, WaveLayer.self) != nil && (moving(both, GlideLayer.self) != nil || Motion.still))
        let alone = widget(#"{"icon":"wave","wave":false}"#)
        #expect(moving(alone, WaveLayer.self)?.dances == false && alone.length > 0)
        #expect(widget(#"{"text":"Short","icon":"cover"}"#).length > widget(#"{"text":"Short"}"#).length)  // a note until the cover is there
    }
    @Test func aBarAtTheSideShowsAWave() {
        let playing = widget(#"{"text":"\#(long)","seconds":5,"wave":true}"#, vertical: true)
        #expect(moving(playing, WaveLayer.self)?.dances == true && playing.length < 60)
        #expect(moving(widget(#"{"wave":false}"#, vertical: true), WaveLayer.self)?.dances == false)
        #expect(moving(widget(#"{"text":"\#(long)","wave":true}"#), WaveLayer.self) == nil)
        #expect(widget(#"{"wave":true}"#).length == 0)  // at the top there is nothing to say
    }
}
