import AppKit
import Testing

@testable import Kalon

/// Made-up apps with made-up icons. Nothing here reads or presses a real one.
@MainActor enum MadeUp {
    static func icon(_ name: String, pid: pid_t, _ index: Int = 0, of count: Int = 1, middle: CGFloat = 100, said: String = "") -> MenuBarIcon {
        var icon = MenuBarIcon(
            id: MenuBarIcon.name("test.\(name)", index, of: count), name: name, bundle: "test.\(name)", pid: pid, index: index,
            element: AXUIElementCreateApplication(pid), hint: name, title: said)
        icon.count = count
        icon.said = said
        icon.middle = middle
        return icon
    }
    /// The widget with these icons in it, and what a click on it opens.
    final class Tray {
        let widget: MenuBarIconsWidget, source = MenuBarIconsSource.shared
        private(set) var opened: [MenuBarIcon] = []
        init(_ icons: [MenuBarIcon], _ settings: String = "") throws {
            #expect(Project.ready)
            Rehearsal.unseen = true
            source.apps.allowed = { true }
            source.take(icons)
            let config = Config(user: try Toml.parse(settings), dir: URL(fileURLWithPath: "/nowhere"))
            widget = MenuBarIconsWidget(
                Style(name: "tray", look: Look(config: config, theme: Theme(config: config, dark: true), vertical: false, thickness: 32)), MenuBarIconsKind.self)
            widget.opens = { [unowned self] icon, _, _ in opened.append(icon) }
            widget.refresh()
            fit()
        }
        deinit { MainActor.assumeIsolated { source.take([]) } }
        /// As the bar does it after news.
        func fit() { widget.frame = NSRect(x: 0, y: 0, width: widget.length, height: 32) }
        func news(_ icons: [MenuBarIcon]) {
            source.take(icons)
            widget.refresh()
            fit()
        }
        func pointer(_ on: Bool) {
            let event = NSEvent.enterExitEvent(
                with: on ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                trackingNumber: 0, userData: nil)!
            on ? widget.mouseEntered(with: event) : widget.mouseExited(with: event)
        }
        func click(_ place: Int) {
            let box = widget.parts[place].box
            widget.clicked(at: NSPoint(x: box.midX, y: box.midY))
        }
        var names: [String] { widget.parts.map(\.name) }
    }
}

@MainActor @Suite(.serialized) struct EachIconOpensItsOwnApp {
    /// What happened with Telegram and Rex. The pointer arrives, which makes the bar read the icons again, and while the hand is on its way
    /// the answer moves another icon under it.
    @Test func whatLiesUnderThePointerStaysThere() throws {
        let rex = MadeUp.icon("Rex", pid: 501)
        let telegram = MadeUp.icon("Telegram", pid: 502)
        let tray = try MadeUp.Tray([rex, telegram])
        tray.pointer(true)
        let seen = tray.widget.parts[1].box
        tray.news([telegram, rex])
        tray.widget.clicked(at: NSPoint(x: seen.midX, y: seen.midY))
        #expect(tray.opened.map(\.name) == ["Telegram"], "it was drawn there when the hand set out")
        tray.pointer(false)
        tray.widget.refresh()
        #expect(tray.names == ["Telegram", "Rex"], "the new order shows as soon as the pointer is gone")
    }
    @Test func oneThatComesOrGoesWaitsForThePointerToo() throws {
        let (rex, telegram, teams) = (MadeUp.icon("Rex", pid: 501), MadeUp.icon("Telegram", pid: 502), MadeUp.icon("Teams", pid: 503))
        let tray = try MadeUp.Tray([rex, telegram])
        tray.pointer(true)
        tray.news([teams, rex, telegram])
        tray.click(0)
        tray.news([telegram])
        tray.click(1)
        tray.click(0)
        #expect(tray.opened.map(\.name) == ["Rex", "Telegram"], "Rex is gone by the last click, so nothing opens in its place")
        tray.pointer(false)
        tray.widget.refresh()
        #expect(tray.names == ["Telegram"])
    }
    /// The number of the program and the place among its icons are those of now, not those when it was drawn.
    @Test func anAppThatStartedAgainIsFound() throws {
        let tray = try MadeUp.Tray([MadeUp.icon("Rex", pid: 501), MadeUp.icon("Telegram", pid: 502)])
        tray.pointer(true)
        tray.news([MadeUp.icon("Rex", pid: 777), MadeUp.icon("Telegram", pid: 502, 1, of: 2)])
        tray.click(0)
        tray.click(1)
        #expect(tray.opened.map(\.pid) == [777, 502] && tray.opened.last?.index == 1)
    }

    // MARK: in the panel, which asks the app again
    private func menu(_ index: Int, of count: Int, _ said: String) -> PanelRequest.AppMenu {
        .init(pid: 1, index: index, name: "A", count: count, said: said)
    }
    @Test func anIconIsFoundAgainAmongThoseOfItsApp() {
        #expect(menu(0, of: 1, "x").place(among: ["x"]) == 0)
        #expect(menu(0, of: 1, "x").place(among: ["new", "x"]) == 1, "another one came before it")
        #expect(menu(1, of: 2, "x").place(among: ["x"]) == 0, "the one before it went")
        #expect(menu(0, of: 1, "40°").place(among: ["41°"]) == 0, "the same icon says something else now")
        #expect(menu(1, of: 2, "x").place(among: ["y"]) == nil && menu(0, of: 1, "x").place(among: []) == nil, "it is gone, and no other takes its place")
        #expect(menu(1, of: 2, "").place(among: ["", "", ""]) == nil, "nobody can say which of these it was")
        #expect(menu(0, of: 1, "x").place(among: ["y", "z"]) == nil)
    }
    private let entries = [MenuEntry(title: "Open", enabled: true, checked: false, opens: false, element: AXUIElementCreateApplication(1))]
    /// Rex took a while to answer. By then Telegram had been clicked, and the menu of Rex came down anyway.
    @Test func aLateAnswerOpensNothing() {
        let rex = menu(0, of: 1, "Rex")
        var wanted = true
        func outcome(_ entries: [MenuEntry]) -> String {
            switch rex.outcome(icons: ["Rex"], entries: { _ in entries }, wanted: { wanted }) {
            case .entries: "menu"
            case .press(let place): "press \(place)"
            case .nothing: "nothing"
            }
        }
        #expect(outcome([]) == "press 0" && outcome(entries) == "menu")
        wanted = false
        #expect(outcome([]) == "nothing" && outcome(entries) == "nothing")
    }
}

/// Made-up apps whose icons come, go and change, and a window server that tells about it. `asked` is who had to answer.
@MainActor @Suite(.serialized) struct IconsAppearByThemselves {
    final class World {
        let source = MenuBarIconsSource()
        var icons: [pid_t: [MenuBarIcon]] = [:], silent: Set<pid_t> = [], windows: [UInt32: String] = [:]
        var badges: [pid_t: AppBadge] = [:], seed: UInt32 = 1
        private(set) var counted = 0
        private(set) var asked: [pid_t] = [], looked = 0
        init(_ icons: [pid_t: [MenuBarIcon]]) {
            #expect(Project.ready)
            Rehearsal.unseen = true
            self.icons = icons
            source.peeks = false
            func app(_ pid: pid_t) -> MenuBarApp { MenuBarApp(pid: pid, bundle: "test.\(pid)", name: { "\(pid)" }, url: { nil }, started: { nil }) }
            source.apps = MenuBarApps(
                allowed: { true }, running: { [unowned self] some in self.icons.keys.filter { some?.contains($0) ?? true }.sorted().map(app) },
                icons: { [unowned self] app in
                    DispatchQueue.main.sync {
                        asked.append(app.pid)
                        return silent.contains(app.pid) ? nil : self.icons[app.pid]
                    }
                },
                badges: { [unowned self] apps in
                    DispatchQueue.main.sync {
                        counted += 1
                        return badges.filter { apps.contains($0.key) }
                    }
                }, seed: { [unowned self] in seed },
                windows: { [unowned self] in
                    DispatchQueue.main.sync {
                        looked += 1
                        return windows
                    }
                }, middle: { $0.middle })
            source.turn(on: true)
        }
        /// What the window server says: the icons have another width now, and not whose.
        func tell() { source.news?.hear() }
        func set(_ pid: pid_t, _ new: [MenuBarIcon], windows: [UInt32: String]) {
            (icons[pid], self.windows) = (new, windows)
            tell()
        }
        var shown: [String] { source.icons.map(\.name) }
        func settle(_ seconds: Double = 0.6) async throws { try await Task.sleep(for: .seconds(seconds)) }
        /// Other tests keep this Mac busy at the same time, so it may take a while.
        func until(_ ready: () -> Bool) async throws {
            let end = Date(timeIntervalSinceNow: 30)
            while !ready(), Date() < end { try await settle(0.03) }
        }
        func forget() { asked = [] }
        func end() { source.turn(on: false) }
    }
    private func icon(_ pid: pid_t, _ middle: CGFloat?, said: String = "") -> MenuBarIcon {
        var icon = MadeUp.icon("\(pid)", pid: pid, said: said)
        icon.middle = middle
        return icon
    }

    /// Teams was running for a while before it added its icon, and the bar found out when the pointer happened to come.
    @Test func oneThatComesLateIsThereWithinASecond() async throws {
        let world = World([1: [icon(1, 300)], 2: [], 3: []])
        defer { world.end() }
        try await world.until { world.shown == ["1"] && world.looked == 1 }
        #expect(world.shown == ["1"] && Set(world.asked) == [1, 2, 3])
        world.forget()
        world.set(2, [icon(2, 200)], windows: [77: "Item-0"])
        try await world.until { world.shown.count == 2 }
        #expect(world.shown == ["2", "1"], "in the order of the menu bar")
        #expect(world.asked == [1, 2, 3], "macOS does not say whose it is, so each has to answer once")
    }
    /// The bar asked an app that had an icon no more, and so never saw its second one.
    @Test func aSecondOneOfTheSameAppComesAndGoes() async throws {
        let world = World([1: [icon(1, 300)], 2: []])
        defer { world.end() }
        world.windows = [70: "Item-0"]
        try await world.until { world.shown == ["1"] && world.looked == 1 }
        let two = [MadeUp.icon("1", pid: 1, 0, of: 2, middle: 300), MadeUp.icon("1", pid: 1, 1, of: 2, middle: 200)]
        world.set(1, two, windows: [70: "Item-0", 71: "Item-1"])
        try await world.until { world.shown.count == 2 }
        #expect(world.shown.count == 2)
        world.forget()
        world.set(1, [icon(1, 300)], windows: [70: "Item-0"])
        try await world.until { world.shown.count == 1 }
        #expect(world.shown == ["1"] && world.asked == [1], "only apps with an icon can lose one")
    }
    @Test func oneThatSaysSomethingElseIsHeardToo() async throws {
        let world = World([1: [icon(1, 300, said: "40°")], 2: []])
        defer { world.end() }
        world.windows = [70: ""]
        try await world.until { world.shown == ["1"] && world.looked == 1 }
        world.forget()
        world.set(1, [icon(1, 290, said: "104°")], windows: [70: ""])
        try await world.until { world.source.icons.first?.said == "104°" }
        #expect(world.source.icons.first?.said == "104°" && world.asked == [1])
    }
    /// It works without the window server too, for as long as an app usually takes to start.
    @Test func anAppThatStartedIsAskedAFewTimesEvenWithAnIcon() async throws {
        let world = World([1: [icon(1, 300)], 2: []])
        defer { world.end() }
        try await world.until { world.shown == ["1"] }
        world.forget()
        world.source.follow(1)
        try await world.until { world.asked.count == 4 }
        #expect(world.asked == [1, 1, 1, 1] && MenuBarIconsSource.looks[3] > 5)
    }
    /// What the bar must not cost: what macOS itself puts there asks nobody, and as long as nothing is heard nobody looks at all.
    @Test func whatIsApplesAsksNobody() async throws {
        let world = World([1: [icon(1, 300)]])
        defer { world.end() }
        world.windows = [70: "Item-0", 80: "Clock"]
        try await world.until { world.shown == ["1"] && world.looked == 1 }
        world.forget()
        try await world.settle(1)
        #expect(world.looked == 1)
        world.set(1, [icon(1, 300)], windows: [70: "Item-0", 80: "Clock", 81: "Recording", 82: "AudioVideoModule"])
        try await world.until { world.looked == 2 }
        world.set(1, [icon(1, 300)], windows: [70: "Item-0", 80: "Clock"])
        try await world.until { world.looked == 3 }
        try await world.settle()
        #expect(world.asked.isEmpty && world.looked == 3)
    }
    /// The speed of the network changes every second. Then the bar takes its time, but still sees who comes.
    @Test func aRestlessIconSlowsTheBarDown() async throws {
        let queue = DispatchQueue(label: "restless")
        var heard: [MenuBarNews.News] = []
        var windows: [UInt32: String] = [70: "Item-0"]
        let news = MenuBarNews(on: queue, icons: { DispatchQueue.main.sync { windows } }, pause: 0.01, refill: 2) { heard.append($0) }
        defer { news.stop() }
        func restless(_ seconds: Double) async throws {
            let end = Date(timeIntervalSinceNow: seconds)
            while Date() < end {
                news.hear()
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        let start = Date()
        while heard.count < MenuBarNews.patience { try await restless(0.05) }
        try await restless(0.5)
        #expect(Double(heard.count) <= Double(MenuBarNews.patience) + Date().timeIntervalSince(start) / 2, "\(heard.count)")
        windows[71] = "Item-0"
        let end = Date(timeIntervalSinceNow: 20)
        while !heard.contains(.new), Date() < end { try await restless(0.05) }
        #expect(heard.last == .new)
        #expect(Double(heard.count) <= Double(MenuBarNews.patience) + Date().timeIntervalSince(start) / 2, "\(heard.count)")
    }
    /// An app that is busy starting answers for its icon, but not where it is. That put it in front of all others, and moved those along.
    @Test func aBusyAppStaysInItsPlace() async throws {
        let world = World([1: [icon(1, 300)], 2: [icon(2, 400)], 3: [icon(3, 500)]])
        defer { world.end() }
        try await world.until { world.shown.count == 3 }
        try await world.until { world.looked == 1 }
        world.icons[2] = [icon(2, nil)]
        world.silent = [3]
        world.forget()
        world.tell()
        try await world.until { Set(world.asked) == [1, 2, 3] }
        try await world.settle(0.1)
        #expect(world.shown == ["1", "2", "3"])
        // It is asked a few times more, and not for ever.
        try await world.until { world.asked.filter { $0 == 3 }.count == 4 }
        #expect(world.asked.filter { $0 == 1 }.count == 1 && world.shown == ["1", "2", "3"])
    }
    /// Teams adds its icon and is then busy for seconds, so it answers nobody at first.
    @Test func aBusyAppIsAskedUntilItAnswers() async throws {
        let world = World([1: [icon(1, 300)], 2: []])
        defer { world.end() }
        try await world.until { world.shown == ["1"] && world.looked == 1 }
        world.forget()
        world.silent = [2]
        world.set(2, [icon(2, 200)], windows: [77: "Item-0"])
        try await world.until { world.asked.filter { $0 == 2 }.count == 2 }
        world.silent = []
        try await world.until { world.shown.count == 2 }
        #expect(world.shown == ["2", "1"] && world.asked == [1, 2, 2, 2], "only the one that said nothing")
    }
    @Test func offMeansOff() async throws {
        let world = World([1: [icon(1, 300)]])
        try await world.settle()
        #expect(MenuBarNews.isListening)
        world.end()
        #expect(!MenuBarNews.isListening && world.source.news == nil && world.source.icons.isEmpty)
    }
}

@MainActor @Suite(.serialized) struct UnreadNumbers {
    @Test func whatAnAppMeans() {
        #expect(AppBadge("23") == .number(23) && AppBadge("23")?.text == "23" && AppBadge("100")?.text == "99+" && AppBadge("99")?.text == "99")
        #expect(AppBadge("1,234") == .number(1234) && AppBadge("99+")?.text == "99" && AppBadge(" 7 ") == .number(7))
        #expect(AppBadge("•") == .dot && AppBadge("!") == .dot && AppBadge("new") == .dot && AppBadge("•")?.text == nil)
        #expect(AppBadge(nil) == nil && AppBadge("") == nil && AppBadge(" ") == nil && AppBadge("0") == nil)
    }
    private func world() -> IconsAppearByThemselves.World {
        IconsAppearByThemselves.World([1: [MadeUp.icon("Mail", pid: 1)], 2: [MadeUp.icon("Telegram", pid: 2)]])
    }
    /// The bar is awake for something else every now and then. As long as macOS counts no change, that asks for nothing.
    @Test func aNumberComesAndGoesByItself() async throws {
        let world = world()
        defer { world.end() }
        try await world.until { world.counted == 1 }
        #expect(world.counted == 1 && world.source.badges.isEmpty)
        for _ in 0..<100 { world.source.awake() }
        try await world.settle(0.1)
        #expect(world.counted == 1, "nothing changed on this Mac")
        (world.badges[2], world.seed) = (.number(23), 2)
        world.source.awake()
        try await world.until { !world.source.badges.isEmpty }
        #expect(world.source.badges == [2: .number(23)] && world.counted == 2)
        (world.badges[2], world.seed) = (nil, 3)
        world.source.awake()
        try await world.until { world.source.badges.isEmpty }
        #expect(world.source.badges.isEmpty)
    }
    @Test func switchedOffNobodyAsks() async throws {
        let world = world()
        defer { world.end() }
        world.badges[2] = .number(23)
        try await world.until { world.source.badges.count == 1 }
        #expect(world.source.badges.count == 1)
        world.source.counts = false
        #expect(world.source.badges.isEmpty)
        let before = world.counted
        world.seed = 9
        world.source.awake()
        try await world.settle(0.1)
        #expect(world.counted == before && world.source.badges.isEmpty)
        world.source.counts = true
        try await world.until { world.source.badges.count == 1 }
        #expect(world.source.badges.count == 1)
    }
    /// macOS itself, asked about this test program, which has no place in the Dock.
    @Test func macOSKnowsTheNumber() async throws {
        let seed = try #require(AppBadge.seed())
        #expect(AppBadge.of([getpid()]).isEmpty)
        _ = NSApplication.shared
        NSApp.dockTile.badgeLabel = "23"
        defer { NSApp.dockTile.badgeLabel = nil }
        for _ in 0..<20 where AppBadge.of([getpid()]).isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(AppBadge.of([getpid()]) == [getpid(): .number(23)] && AppBadge.seed() != seed)
    }
    @Test func theIconMakesRoomForIt() throws {
        let icon = Icons.letter("T", size: 16, color: .white)
        let widths = ["7", "23", "99+"].map { Icons.badged(icon, $0, size: 16, ground: .red, ink: .white).size.width }
        #expect(widths == widths.sorted() && widths[0] < widths[1] && widths[2] < 40)
        #expect(Icons.badged(icon, nil, size: 16, ground: .red, ink: .white).size.width < widths[0])
        let tray = try MadeUp.Tray([MadeUp.icon("Mail", pid: 1)])
        #expect(tray.names == ["Mail"])
    }
}

/// Icons drawn here, like those apps have.
@MainActor enum Drawn {
    /// Paints 48 pixels high, as the saved copies are.
    static func icon(_ size: Int = 48, _ paint: (CGContext) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint(context)
        return context.makeImage()!
    }
    static let black = CGColor(gray: 0, alpha: 1), white = CGColor(gray: 1, alpha: 1)
    static let green = CGColor(srgbRed: 0.3, green: 0.7, blue: 0.2, alpha: 1), red = CGColor(srgbRed: 0.85, green: 0.15, blue: 0.2, alpha: 1)
    /// Two black figures and a disc at the lower right, with a white mark in it.
    static func people(_ disc: CGColor, mark: (CGContext) -> Void) -> CGImage {
        icon {
            $0.setFillColor(black)
            $0.fillEllipse(in: CGRect(x: 8, y: 28, width: 16, height: 16))
            $0.fill(CGRect(x: 2, y: 6, width: 26, height: 20))
            $0.fillEllipse(in: CGRect(x: 30, y: 30, width: 12, height: 12))
            $0.setBlendMode(.clear)
            $0.fillEllipse(in: CGRect(x: 23, y: -1, width: 26, height: 26))
            $0.setBlendMode(.normal)
            $0.setFillColor(disc)
            $0.fillEllipse(in: CGRect(x: 26, y: 2, width: 20, height: 20))
            $0.setStrokeColor(white)
            $0.setLineWidth(3)
            $0.setLineCap(.round)
            mark($0)
        }
    }
    static let available = people(green) {
        $0.addLines(between: [CGPoint(x: 31, y: 12), CGPoint(x: 35, y: 8), CGPoint(x: 41, y: 16)])
        $0.strokePath()
    }
    static let busy = people(red) {
        $0.addLines(between: [CGPoint(x: 31, y: 12), CGPoint(x: 41, y: 12)])
        $0.strokePath()
    }
    /// A paper plane, black on nothing.
    static let plane = icon {
        $0.setFillColor(black)
        $0.addLines(between: [CGPoint(x: 2, y: 22), CGPoint(x: 46, y: 42), CGPoint(x: 38, y: 4), CGPoint(x: 24, y: 14), CGPoint(x: 18, y: 4), CGPoint(x: 16, y: 18)])
        $0.fillPath()
    }
    /// All of it has a colour: a violet box with a white sign.
    static let violet = icon {
        $0.setFillColor(CGColor(srgbRed: 0.45, green: 0.3, blue: 0.9, alpha: 1))
        $0.addPath(CGPath(roundedRect: CGRect(x: 3, y: 3, width: 42, height: 42), cornerWidth: 10, cornerHeight: 10, transform: nil))
        $0.fillPath()
        $0.setFillColor(white)
        $0.fill(CGRect(x: 14, y: 20, width: 20, height: 7))
    }
    static func image(_ picture: CGImage) -> NSImage { NSImage(cgImage: picture, size: NSSize(width: picture.width / 2, height: picture.height / 2)) }
    /// Red, green, blue and strength at a spot measured from the lower left, from 0 to 255.
    static func color(_ image: NSImage, _ x: Int, _ y: Int) -> [Int] {
        let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        var one = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &one, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: -x, y: -y, width: 48, height: 48))
        context.flush()
        return one.map(Int.init)
    }
}

@MainActor @Suite struct IconsKeepTheirColours {
    private let ink = NSColor(srgbRed: 0.9, green: 0.9, blue: 1, alpha: 1)
    private func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 12 } }
    private let bright = [230, 230, 255, 255], green = [77, 179, 51, 255], white = [255, 255, 255, 255], body = (12, 16), disc = (28, 12), mark = (35, 8)
    private func paint(_ colors: IconColors, _ picture: CGImage, fresh: Bool = true) -> NSImage { colors.paint(Drawn.image(picture), ink: ink, fresh: fresh) }

    @Test(arguments: [IconColors.status, .macOS]) func aStatusKeepsItsColour(_ colors: IconColors) {
        let done = paint(colors, Drawn.available)
        #expect(near(Drawn.color(done, body.0, body.1), bright), "black follows the bar")
        #expect(near(Drawn.color(done, disc.0, disc.1), green), "\(Drawn.color(done, disc.0, disc.1))")
        #expect(near(Drawn.color(done, mark.0, mark.1), white), "what is white inside the green stays white")
    }
    @Test func inOneColourAllOfItFollowsTheBar() {
        let done = paint(.one, Drawn.available)
        #expect(near(Drawn.color(done, body.0, body.1), bright) && near(Drawn.color(done, disc.0, disc.1), bright))
        #expect(Drawn.color(done, mark.0, mark.1)[3] < 90, "the mark is cut out")
    }
    /// The bar said "available" for days while Teams showed the person as offline.
    @Test(arguments: [IconColors.one, .status, .macOS]) func aStatusThatMayBeOverIsLeftOut(_ colors: IconColors) {
        for picture in [Drawn.available, Drawn.busy] {
            let done = paint(colors, picture, fresh: false)
            #expect(near(Drawn.color(done, body.0, body.1), bright))
            for (x, y) in [disc, mark, (45, 12), (36, 21)] { #expect(Drawn.color(done, x, y)[3] == 0, "\(x) \(y)") }
        }
    }
    @Test func anIconThatIsAllColour() {
        #expect(near(Drawn.color(paint(.macOS, Drawn.violet), 8, 24), [115, 77, 230, 255]) && near(Drawn.color(paint(.macOS, Drawn.violet), 24, 23), white))
        #expect(near(Drawn.color(paint(.status, Drawn.violet), 8, 24), bright), "that is the icon itself, no status")
        #expect(near(Drawn.color(paint(.macOS, Drawn.violet, fresh: false), 8, 24), [115, 77, 230, 255]))
    }
    @Test func aPlainIconIsTheSameEverywhere() {
        #expect(IconParts(Drawn.plane)?.hasStatus == false && IconParts(Drawn.violet)?.hasStatus == false && IconParts(Drawn.available)?.hasStatus == true)
        for colors in [IconColors.one, .status, .macOS] { #expect(near(Drawn.color(paint(colors, Drawn.plane, fresh: false), 38, 30), bright)) }
    }
    /// Black with a coloured ring around it, and air between them: the black part lies on the bar and would not be seen there.
    @Test func blackInsideARingFollowsTheBar() {
        let picture = Drawn.icon {
            $0.setStrokeColor(Drawn.green)
            $0.setLineWidth(5)
            $0.strokeEllipse(in: CGRect(x: 4, y: 4, width: 40, height: 40))
            $0.setFillColor(Drawn.black)
            $0.fillEllipse(in: CGRect(x: 16, y: 16, width: 16, height: 16))
        }
        #expect(near(Drawn.color(paint(.macOS, picture), 24, 24), bright) && near(Drawn.color(paint(.macOS, picture), 24, 4), green))
    }
    @Test func theOldSettingStillCounts() throws {
        #expect(Project.ready)
        func colors(_ text: String) throws -> IconColors {
            let config = Config(user: try Toml.parse(text), dir: URL(fileURLWithPath: "/nowhere"))
            #expect(config.problems.isEmpty)
            return IconColors(config)
        }
        #expect(try colors("") == .one && colors("[widget.tray]\nmonochrome = true") == .one && colors("[widget.tray]\nmonochrome = false") == .macOS)
        #expect(try colors("[widget.tray]\nmonochrome = false\nicon_colors = \"one color\"") == .one)
        #expect(try colors("[widget.tray]\nmonochrome = true\nicon_colors = \"status\"") == .status)
        #expect(SettingsList.of("widget.tray").first { $0.key == "icon_colors" }!.options.allSatisfy { IconColors(rawValue: $0) != nil })
        #expect(["one color", "macOS"].map(SettingRow.spoken) == ["One color", "macOS"])
    }
}

/// When a status is believed, and what makes the bar look again. Nothing here copies the screen; the wish to do so is only written down.
@MainActor @Suite(.serialized) struct AStatusIsTrueOrNotThere {
    private func with(_ colors: IconColors, _ check: (MenuBarIconsSource, _ wishes: () -> Int) throws -> Void) rethrows {
        let before = MenuBarArt.elsewhere
        MenuBarArt.elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-icons-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: MenuBarArt.folder)
            MenuBarArt.elsewhere = before
        }
        Rehearsal.unseen = true
        let source = MenuBarIconsSource()
        source.peeks = false
        source.colors = colors
        var wishes = 0
        source.renew = { _, _ in wishes += 1 }
        try check(source) { wishes }
    }
    private func teams(pid: pid_t = 5, said: String = "Teams", started: Date? = Date(timeIntervalSinceNow: -3600)) -> MenuBarIcon {
        var icon = MadeUp.icon("Teams", pid: pid, said: said)
        icon.started = started
        return icon
    }
    private func copy(_ icon: MenuBarIcon, age: Double) throws {
        #expect(MenuBarArt.keep(Drawn.available, for: icon))
        let file = MenuBarArt.folder.appendingPathComponent("\(icon.id).copy.png")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: file.path)
    }

    @Test func anOldPictureSaysNothing() throws {
        try with(.status) { source, _ in
            try copy(teams(), age: 86400 * 4)
            source.take([teams()])
            #expect(source.icons[0].hasStatus && source.icons[0].statusFrom == nil && source.icons[0].picture != nil)
            source.saw(source.icons)
            #expect(source.icons[0].statusFrom != nil, "the same picture, but seen just now")
        }
    }
    @Test func oneFromBeforeTheAppStartedSaysNothingEither() throws {
        try with(.status) { source, _ in
            try copy(teams(), age: 120)
            source.take([teams()])
            #expect(source.icons[0].statusFrom != nil)
            source.take([teams(started: Date(timeIntervalSinceNow: -60))])
            #expect(source.icons[0].statusFrom == nil)
        }
    }
    /// It quits, its icon goes, and it comes back signed in, maybe with another status.
    @Test func anAppThatStartsAgainIsAReasonToLook() throws {
        try with(.status) { source, wishes in
            try copy(teams(), age: 120)
            source.take([teams()])
            #expect(source.icons[0].statusFrom != nil && wishes() == 0)
            source.take([])
            source.take([teams(pid: 6, started: Date())])
            #expect(source.icons[0].statusFrom == nil && wishes() == 1)
            source.take([teams(pid: 6, said: "Teams", started: Date())])
            #expect(wishes() == 1)
        }
    }
    @Test func aNewWordEndsItAndIsAReasonToLook() throws {
        try with(.status) { source, wishes in
            source.apps = MenuBarApps(allowed: { true }, running: { _ in [] }, icons: { _ in [] }, badges: { _ in [:] }, seed: { 1 })
            source.take([teams(said: "Available")])
            try copy(teams(), age: 0)
            source.saw(source.icons)
            #expect(source.icons[0].statusFrom != nil && wishes() == 0)
            source.take([teams(said: "Busy")])
            #expect(source.icons[0].statusFrom == nil && wishes() == 1)
            for word in 0..<20 { source.take([teams(said: "\(word)")]) }
            #expect(wishes() == 3, "one that never stops is no reason any more")
            source.look()
            source.take([teams(said: "Away")])
            #expect(wishes() == 5, "somebody came to look, and then it changed")
        }
    }
    /// macOS shows its recording dot for each copy, so nobody gets one who has not asked for the colours or does not see the icon.
    @Test func withoutTheColoursNothingIsCopiedAgain() throws {
        for (colors, hidden, expected) in [(IconColors.one, Set<String>(), 0), (.status, ["Teams"], 0), (.status, [], 1), (.macOS, [], 1)] {
            try with(colors) { source, wishes in
                source.hidden = hidden
                source.apps = MenuBarApps(allowed: { true }, running: { _ in [] }, icons: { _ in [] }, badges: { _ in [:] }, seed: { 1 })
                try copy(teams(), age: 7200)
                source.take([teams()])
                let before = wishes()
                source.look()
                #expect(before == expected && wishes() == 2 * expected, "\(colors) \(hidden)")
            }
        }
    }
    @Test func theHintSaysSinceWhen() throws {
        try with(.status) { source, _ in
            try copy(teams(), age: 60)
            source.take([teams()])
            let tray = try MadeUp.Tray(source.icons, "[widget.tray]\nicon_colors = \"status\"")
            #expect(tray.widget.hints.first?.contains("as seen at") == true)
        }
    }
}
