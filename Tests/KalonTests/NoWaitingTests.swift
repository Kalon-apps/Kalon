import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// What is pressed or dragged answers at once, and what changes is seen to change.
@MainActor @Suite(.serialized) struct NothingWaits {
    private typealias Entry = SettingsModel.Entry
    init() { #expect(Project.ready) }

    // MARK: moving widgets
    /// The lanes the way the settings page draws them.
    private func frames(_ lanes: [String: [Entry]]) -> [String: CGRect] {
        var all = ["lanes": CGRect(x: 0, y: 0, width: 324, height: 400), "out": CGRect(x: 0, y: 440, width: 324, height: 60)]
        for (index, side) in SettingsModel.sides.enumerated() {
            let x = CGFloat(index) * 112
            all["lane:" + side] = CGRect(x: x, y: 0, width: 100, height: 230)
            var y: CGFloat = 30
            for entry in lanes[side]! {
                let start = y
                if entry.group != nil {
                    y += 28
                    for widget in entry.widgets {
                        all["w:" + widget] = CGRect(x: x + 8, y: y, width: 84, height: 32)
                        y += 37
                    }
                    if entry.widgets.isEmpty { y += 26 }
                    y += 3
                    all[entry.id] = CGRect(x: x, y: start, width: 100, height: y - start)
                } else {
                    y += 32
                    all[entry.id] = CGRect(x: x, y: start, width: 100, height: 32)
                }
                y += 6
            }
        }
        return all
    }
    private let lanes = [
        "left": [Entry(group: nil, widgets: ["clock"]), Entry(group: nil, widgets: ["music"]), Entry(group: nil, widgets: ["ai"])],
        "center": [],
        "right": [Entry(group: nil, widgets: ["tray"]), Entry(group: "sys", widgets: ["volume", "wifi"]), Entry(group: nil, widgets: ["battery"])],
    ]
    private func words(_ lanes: [String: [Entry]]) -> String {
        func one(_ entry: Entry) -> String {
            let inside = entry.widgets.joined(separator: " ")
            return entry.group.map { "\($0)(\(inside))" } ?? inside
        }
        return SettingsModel.sides.map { side in lanes[side]!.map(one).joined(separator: " ") }.joined(separator: " | ")
    }
    private func dropped(_ item: String, _ x: CGFloat, _ y: CGFloat) -> String {
        let place = SettingsModel.place(of: item, at: CGPoint(x: x, y: y), in: lanes, frames(lanes))
        return place.map { SettingsModel.arranged(lanes, item, to: $0).map(words) ?? "stays" } ?? "nowhere"
    }

    @Test func itLandsWhereItIsLetGo() {
        // Between the first and the second, in the space that belongs to neither.
        #expect(dropped("w:battery", 50, 65) == "clock battery music ai |  | tray sys(volume wifi)")
        #expect(dropped("w:battery", 50, 5) == "battery clock music ai |  | tray sys(volume wifi)")
        #expect(dropped("w:clock", 160, 300) == "music ai | clock | tray sys(volume wifi) battery", "below a lane is still that lane")
        #expect(dropped("w:clock", 270, 105) == "music ai |  | tray sys(clock volume wifi) battery")
        #expect(dropped("w:clock", 270, 130) == "music ai |  | tray sys(volume clock wifi) battery")
        #expect(dropped("w:wifi", 50, 390) == "clock music ai wifi |  | tray sys(volume) battery")
        #expect(dropped("g:sys", 270, 390) == "clock music ai |  | tray battery sys(volume wifi)")
        #expect(dropped("g:sys", 50, 65) == "clock sys(volume wifi) music ai |  | tray battery")
        #expect(dropped("w:tray", 100, 460) == "clock music ai |  | sys(volume wifi) battery")
        #expect(dropped("w:tray", 100, 420) == "nowhere" && dropped("w:tray", -40, 100) == "nowhere")
    }
    /// The others make room for it, which moves what is under the pointer. Judged again there, the answer has to be the same.
    @Test(arguments: ["w:clock", "w:volume", "w:battery", "g:sys", "w:new"]) func placesDoNotFlicker(_ item: String) {
        for x in stride(from: CGFloat(2), to: 324, by: 24) {
            for y in stride(from: CGFloat(0), to: 400, by: 3) {
                let spot = CGPoint(x: x, y: y)
                var now = lanes
                var seen: [String] = []
                for _ in 0..<4 {
                    if let place = SettingsModel.place(of: item, at: spot, in: now, frames(now)), let new = SettingsModel.arranged(now, item, to: place) {
                        now = new
                    }
                    seen.append(words(now))
                }
                #expect(seen[2] == seen[3] && seen[1] == seen[2], "\(item) at \(x), \(y): \(seen)")
            }
        }
    }
    @Test func aLineOfThingsKeepsItsOrder() {
        let list = ["a", "b", "c", "d"]
        let frames = [
            "a": CGRect(x: 0, y: 0, width: 50, height: 30), "b": CGRect(x: 57, y: 0, width: 80, height: 30), "c": CGRect(x: 0, y: 37, width: 60, height: 30),
            "d": CGRect(x: 67, y: 37, width: 40, height: 30),
        ]
        func moved(_ item: String, _ x: CGFloat, _ y: CGFloat) -> String { Carry.moved(item, to: CGPoint(x: x, y: y), in: list, frames).joined() }
        #expect(moved("a", 110, 10) == "bacd" && moved("d", 60, 10) == "adbc" && moved("a", 300, 90) == "bcda" && moved("b", 60, 10) == "abcd")
        #expect(moved("a", 10, 34) == "bacd", "between two lines")
    }
    /// With real mouse events, in a window nobody sees.
    @Test func aThingFollowsThePointerAndDrops() async throws {
        final class Heard { var over: [String] = [], drops = 0, taps = 0 }
        let heard = Heard()
        let carry = Carry()
        let view = CarryArea(carry: carry) {
            ["a", "b"]
        } over: { item, spot in
            heard.over.append("\(item) \(Int(spot.x))")
        } drop: {
            heard.drops += 1
            return nil
        } held: { _ in
            Color.red
        } content: {
            HStack(spacing: 0) {
                ForEach(["a", "b"], id: \.self) { name in
                    Color.blue.frame(width: 100, height: 40).onTapGesture { heard.taps += 1 }.slot(name, in: carry, radius: 5)
                }
            }
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        window.orderFrontRegardless()
        defer { window.close() }
        #expect(await wait(2) { carry.frames.count == 2 })
        func send(_ kind: NSEvent.EventType, _ x: CGFloat) async throws {
            window.sendEvent(
                NSEvent.mouseEvent(
                    with: kind, location: NSPoint(x: x, y: 20), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            try await Task.sleep(for: .milliseconds(20))
        }
        try await send(.leftMouseDown, 30)
        try await send(.leftMouseUp, 30)
        #expect(await wait(1) { heard.taps == 1 } && carry.item == nil && heard.drops == 0, "a click stays a click")
        try await send(.leftMouseDown, 30)
        for x in [40, 80, 150] { try await send(.leftMouseDragged, CGFloat(x)) }
        #expect(carry.item == "a" && heard.over.last == "a 150", "\(heard.over)")
        try await send(.leftMouseUp, 150)
        #expect(heard.drops == 1 && heard.taps == 1)
        #expect(await wait(2) { carry.item == nil }, "and it lies down")
    }

    /// Coming from another app, the first click used to be lost on everything that scrolls.
    @Test func theFirstClickCounts() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = EagerHost(rootView: ScrollView { Color.blue.frame(width: 200, height: 300).onTapGesture {} })
        window.contentView = host
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!window.isKeyWindow)
        func event(_ kind: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(
                with: kind, location: NSPoint(x: 100, y: 50), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let spot = NSPoint(x: 100, y: 50)
        #expect(host.taker(at: spot, of: event(.mouseMoved))?.acceptsFirstMouse(for: nil) == false, "what scrolls would refuse it")
        let taker = try #require(host.taker(at: spot, of: event(.leftMouseDown)))
        #expect(taker === host && taker.acceptsFirstMouse(for: nil))
    }

    // MARK: scrolling
    @Test func whatScrollsStopsWhereItEnds() async throws {
        final class Shown: ObservableObject { @Published var rows = 30 }
        struct List: View {
            @ObservedObject var shown: Shown
            var body: some View { Scroller { VStack { ForEach(0..<shown.rows, id: \.self) { Text("\($0)").frame(height: 20) } } } }
        }
        let shown = Shown()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: List(shown: shown))
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        defer { window.close() }
        for rows in [30, 40] {
            shown.rows = rows
            #expect(await wait(1) { window.contentView.flatMap(ScrollCheck.find)?.documentView.map { $0.frame.height >= CGFloat(rows * 20) } ?? false })
            let scroll = try #require(window.contentView.flatMap(ScrollCheck.find))
            var reached: CGFloat = 0
            func push(_ distance: Double, _ times: Int, phase: Int64 = 0, gliding: Int64 = 0) async throws {
                for _ in 0..<times {
                    GlideCheck.push(scroll, distance, phase: phase, gliding: gliding)
                    try await Task.sleep(for: .milliseconds(8))
                    reached = max(reached, scroll.contentView.bounds.minY)
                }
            }
            // Let go before the end, so that the glide runs into it. After that, fingers that go on pushing.
            scroll.contentView.scroll(to: .zero)
            try await push(-2, 1, phase: 1)
            try await push(-40, 8, phase: 2)
            try await push(0, 1, phase: 4)
            try await push(-60, 1, gliding: 1)
            try await push(-60, 20, gliding: 2)
            try await push(0, 1, gliding: 3)
            try await push(-2, 1, phase: 1)
            try await push(-40, 10, phase: 2)
            try await push(0, 1, phase: 4)
            let end = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
            #expect(abs(reached - end) < 1, "it got to \(reached), and ends at \(end)")
        }
    }

    // MARK: the bar
    private func bar(_ text: String, after old: Bar? = nil) throws -> Bar {
        let config = try Home().config(text)
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil, after: old)
        bar.layoutSubtreeIfNeeded()
        CATransaction.flush()
        return bar
    }
    private func layout(_ left: String, _ more: String = "") -> String {
        "[bar]\nanimation = 0.3\nleft = [\(left)]\n\(more)\n" + ["a", "b", "c"].map { "[widget.\($0)]\ntype = \"text\"\ntext = \"Words of \($0)\"\n" }.joined()
    }
    @Test func aChangedBarGoesOnFromTheOldOne() throws {
        let first = try bar(layout("\"a\", \"b\""))
        let next = try bar(layout("\"b\", \"c\""), after: first)
        defer { next.remove() }
        #expect(next.panel === first.panel && next.panel.contentView === next, "the window stays, so nothing flashes")
        let moves = Dictionary(uniqueKeysWithValues: next.widgets.map { ($0.name, $0.layer?.animationKeys() ?? []) })
        #expect(moves["b"]?.contains("slide") == true && moves["c"]?.contains("arrive") == true, "\(moves)")
        let slide = next.widgets[0].layer?.animation(forKey: "slide") as? CABasicAnimation
        let from = (slide?.fromValue as? CGPoint)?.x ?? 0
        #expect(from > 20 && slide?.isAdditive == true, "it comes from the right, where it was: \(from)")
        #expect(first.widgets[0].superview === next, "what is gone fades out in its place")
    }
    @Test func newColoursOrAnotherEdgeGetANewWindow() throws {
        let first = try bar(layout("\"a\""))
        let other = try bar(layout("\"a\"", "position = \"bottom\"\n[theme]\nmode = \"light\""), after: first)
        #expect(other.panel !== first.panel)
        let dark = try bar(layout("\"a\"", "position = \"bottom\"\n[theme]\nsource = \"nord\"\nmode = \"dark\""), after: other)
        defer { dark.remove() }
        #expect(dark.panel !== other.panel, "colours blend over")
    }
    @Test func aChangeIsAnnounced() async throws {
        let home = Home("[bar]\ngap = 4\n")
        var heard: [String] = []
        let ear = DistributedNotificationCenter.default().addObserver(forName: SettingsFile.changed, object: nil, queue: .main) { note in
            MainActor.assumeIsolated { heard.append(note.object as? String ?? "") }
        }
        defer { DistributedNotificationCenter.default().removeObserver(ear) }
        try SettingsFile(home.file).put("bar", "gap", 9.0)
        let path = home.file.real.path
        #expect(await wait(2) { heard.contains(path) })
    }

    // MARK: switches
    @Test func aSwitchAnswersBeforeTheMacDoes() async throws {
        final class Radio: ObservableObject {
            @Published var on = false
            var asked = 0, shown: Bool?, press: () -> Void = {}
        }
        struct Stand: View {
            @ObservedObject var radio: Radio
            var body: some View {
                Prompt(on: radio.on) {
                    radio.asked += 1
                } content: { on, press in
                    let _ = (radio.shown, radio.press) = (on, press)
                    Color.clear.frame(width: 10, height: 10)
                }
            }
        }
        let radio = Radio()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 20, height: 20), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Stand(radio: radio))
        Rehearsal.unseen = true
        Rehearsal.hide(window)
        window.orderFrontRegardless()
        defer { window.close() }
        #expect(await wait(1) { radio.shown == false })
        radio.press()
        #expect(await wait(0.2) { radio.shown == true } && !radio.on && radio.asked == 1, "it shows what was asked for")
        radio.on = true
        try await Task.sleep(for: .milliseconds(100))
        radio.on = false
        #expect(await wait(0.3) { radio.shown == false }, "from then on the Mac decides")
        radio.press()
        #expect(await wait(0.2) { radio.shown == true })
        #expect(await wait(4) { radio.shown == false }, "and it goes back when nothing came of it")
    }
}
