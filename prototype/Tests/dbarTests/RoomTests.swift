import AppKit
import Testing

@testable import dbar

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
            let new = WindowRoom.added(gaps, before: before, edge, bar: 45, gap: gap, notch: 32)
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
        #expect(WindowRoom.added(own, before: [:], "left", bar: 0, gap: 20, notch: 32)["left"] == 0)  // a bar that hides itself takes nothing
    }
    @Test func roundTheScreenAndBack() throws {
        let start = try #require(WindowRoom.read(file))
        #expect(start == ["top": 46, "bottom": 8, "left": 14, "right": 15.5])
        func taken(_ edge: String) -> WindowRoom.Edges { WindowRoom.taken(edge, bar: ["left", "right"].contains(edge) ? 45 : 39, notch: 32) }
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
        let taken = WindowRoom.taken("left", bar: 45, notch: 0)
        #expect(WindowRoom.moved(gaps, from: WindowRoom.guess(gaps, taken), to: taken) == ["top": 8, "bottom": 8, "left": 53, "right": 8])
    }
    @Test(arguments: ["", "gaps = {}", "gaps = { outer = { top = 1 } }", "gaps = { outer = { top = x, bottom = 1, left = 1, right = 1 } }"])
    func aFileItDoesNotKnowIsLeftAlone(_ text: String) {
        #expect(WindowRoom.read(text) == nil)
    }
    /// Reads the person's real files, when there are any, and writes nothing.
    @Test func theRealFileIsUnderstood() throws {
        for manager in WindowManager.known {
            guard let text = try? String(contentsOf: HomeFolder.full(manager.settings), encoding: .utf8) else { continue }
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
