import AppKit
import Testing

@testable import Kalon

/// Stands in for macOS: it shows nothing and moves nothing, and time only goes on when a test says so.
private final class PretendMac: ZoomEngine, ZoomSenses {
    // The engine
    var factor: CGFloat? = 1
    var shown: [ZoomView] = []
    /// How many requests are taken without anything happening, as was seen once on a real Mac.
    var deaf = 0
    var refuses = false
    var asked: () -> Void = {}
    func show(_ view: ZoomView, sharp _: Bool) -> Bool {
        asked()
        shown.append(view)
        if refuses { return false }
        if deaf > 0 { deaf -= 1 } else { factor = view.factor }
        return true
    }
    // The senses
    var screen = CGRect(x: 0, y: 0, width: 1000, height: 600)
    var hand = CGPoint(x: 250, y: 150)
    /// macOS says which point of the picture is under the pointer, not where on the glass the pointer is.
    var pointer: CGPoint { shown.last { $0.factor == factor }?.content(under: hand) ?? hand }
    var still = false, now = 0.0, slept = 0.0
    private(set) var moved: ((CGSize) -> Void)?, away: (() -> Void)?
    private var frame: (() -> Void)?, plans: [(at: Double, work: () -> Void)] = []
    func start(moved: @escaping (CGSize) -> Void, away: @escaping () -> Void) { (self.moved, self.away) = (moved, away) }
    func stop() { (moved, away, frame) = (nil, nil, nil) }
    func nextFrame(_ work: @escaping () -> Void) { frame = work }
    func after(_ seconds: Double, _ work: @escaping () -> Void) { plans.append((now + seconds, work)) }
    func sleep(_ seconds: Double) { slept += seconds }

    var isListening: Bool { moved != nil }
    var isBusy: Bool { frame != nil || !plans.isEmpty }
    /// Lets time go on, a hundredth of a second at a time.
    func run(_ seconds: Double) {
        for _ in 0..<Int((seconds * 100).rounded()) {
            now += 0.01
            let due = frame
            frame = nil
            due?()
            let ripe = plans.filter { $0.at <= now + 0.0001 }
            plans.removeAll { $0.at <= now + 0.0001 }
            ripe.forEach { $0.work() }
        }
    }
    func move(to spot: CGPoint, by push: CGSize = .zero) {
        hand = spot
        moved?(push)
    }
}
private final class Slip { var range: [Double]? }

@MainActor @Suite struct ZoomingTheScreen {
    private let mac = PretendMac(), slip = Slip()
    private final class Count { var opened = 0, told: [String] = [] }
    private let count = Count()
    private func zoom(_ settings: String = "animation = 0", missing: Bool = false) throws -> Zoom {
        let zoom = Zoom(
            open: { [mac, count] in
                count.opened += 1
                return missing ? nil : mac
            }, senses: mac, left: ZoomLeftover(read: { [slip] in slip.range }, write: { [slip] in slip.range = $0 }))
        zoom.told = { [count] title, _ in count.told.append(title) }
        zoom.use(try Home().config("[zoom]\n" + settings), restart: false)
        return zoom
    }

    // MARK: steps
    @Test func eachPressIsOneStep() throws {
        let zoom = try zoom()
        var seen: [CGFloat] = []
        for order in [Zoom.Order.in, .in, .in, .in, .out, .out, .out, .out] {
            zoom.obey(order)
            mac.run(0.1)
            seen.append(mac.factor!)
        }
        #expect(seen == [2, 3, 5, 5, 3, 2, 1, 1])
    }
    @Test func onePressGoesBackToNormalFromAnywhere() throws {
        let zoom = try zoom()
        for _ in 1...3 { zoom.obey(.in) }
        zoom.obey(.reset)
        #expect(mac.factor == 1)
    }
    @Test func theSwitchGoesBetweenNormalAndTheFirstStep() throws {
        let zoom = try zoom("animation = 0\nsteps = [4, 1.5]")
        zoom.obey(.toggle)
        #expect(mac.factor == 1.5)
        zoom.obey(.in)
        #expect(mac.factor == 4)
        zoom.obey(.toggle)
        #expect(mac.factor == 1)
    }
    /// Pressed quickly, each press counts, also while the screen still moves.
    @Test func quickPressesAddUp() throws {
        let zoom = try zoom("animation = 0.2")
        zoom.obey(.in)
        mac.run(0.05)
        zoom.obey(.in)
        mac.run(0.5)
        #expect(mac.factor == 3)
        zoom.obey(.out)
        zoom.obey(.out)
        mac.run(0.5)
        #expect(mac.factor == 1 && !mac.isListening)
    }
    @Test func itGrowsWithoutAJumpAndInItsTime() throws {
        let zoom = try zoom("animation = 0.2")
        zoom.obey(.in)
        mac.run(0.15)
        let way = mac.shown.map(\.factor)
        #expect(way.count > 10 && way == way.sorted() && way.last! < 2)
        #expect(zip(way, way.dropFirst()).allSatisfy { $1 - $0 < 0.2 })
        mac.run(0.07)
        #expect(mac.factor == 2)
    }
    @Test func whoGetsSickFromMovementSeesNone() throws {
        mac.still = true
        try zoom("animation = 0.5").obey(.in)
        #expect(mac.shown.map(\.factor) == [2])
    }

    // MARK: what it costs
    @Test func nothingHappensBeforeTheFirstZoom() throws {
        _ = try zoom()
        #expect(count.opened == 0 && !mac.isListening && !mac.isBusy && mac.shown.isEmpty)
    }
    @Test func nothingIsLeftRunningAtNormalSize() throws {
        let zoom = try zoom()
        zoom.obey(.in)
        #expect(mac.isListening)
        mac.run(1)
        #expect(!mac.isBusy, "at rest while zoomed nothing runs either")
        zoom.obey(.reset)
        mac.run(0.01)
        #expect(!mac.isListening && !mac.isBusy && slip.range == nil)
    }
    @Test func manyMovementsAreOneRequestForAFrame() throws {
        let zoom = try zoom()
        zoom.obey(.in)
        mac.run(0.1)
        let before = mac.shown.count
        for x in 0..<50 { mac.move(to: CGPoint(x: 300 + x, y: 150)) }
        #expect(mac.shown.count == before)
        mac.run(0.01)
        #expect(mac.shown.count == before + 1)
        mac.move(to: mac.hand)
        mac.run(0.01)
        #expect(mac.shown.count == before + 1, "the same view is not asked for twice")
    }

    // MARK: never stuck
    @Test func aRequestThatDoesNothingIsRepeated() throws {
        let zoom = try zoom()
        zoom.obey(.in)
        mac.deaf = 3
        zoom.obey(.reset)
        #expect(mac.factor == 2 && slip.range != nil)
        mac.run(1)
        #expect(mac.factor == 1 && slip.range == nil && !mac.isListening && count.told.isEmpty)
    }
    @Test func itGivesUpAfterAWhileAndSaysSo() throws {
        let zoom = try zoom()
        zoom.obey(.in)
        mac.deaf = 1000
        zoom.obey(.reset)
        mac.run(5)
        let asked = mac.shown.count
        #expect(asked < 12 && count.told.count == 1 && !mac.isBusy && !mac.isListening && slip.range != nil)
        mac.deaf = 0
        zoom.obey(.reset)
        #expect(mac.factor == 1 && slip.range == nil, "the next press tries again")
    }
    @Test func aZoomThatDoesNotArriveIsTakenBack() throws {
        let zoom = try zoom()
        mac.refuses = true
        zoom.obey(.in)
        mac.run(5)
        #expect(!mac.isListening && !mac.isBusy && slip.range == nil && count.told.count == 1)
        zoom.obey(.in)
        mac.run(5)
        #expect(count.told.count == 1, "once is enough")
    }
    @Test func quittingWaitsUntilItIsNormal() throws {
        let zoom = try zoom()
        zoom.obey(.in)
        mac.deaf = 2
        zoom.stop()
        #expect(mac.factor == 1 && mac.slept > 0 && slip.range == nil && !mac.isListening)
    }
    @Test func quittingDoesNotWaitForever() throws {
        let zoom = try zoom()
        zoom.obey(.in)
        mac.deaf = 1000
        zoom.stop()
        #expect(mac.slept < 2 && slip.range != nil, "the next start takes it back")
    }
    @Test func quittingInTheMiddleOfAnAnimation() throws {
        let zoom = try zoom("animation = 0.3")
        zoom.obey(.in)
        mac.run(0.1)
        zoom.stop()
        mac.run(1)
        #expect(mac.factor == 1 && !mac.isBusy)
    }
    @Test func quittingAtNormalSizeTouchesNothing() throws {
        try zoom().stop()
        #expect(count.opened == 0 && mac.slept == 0)
    }
    @Test func aRestartOfTheBarAndNewSettingsGoBackToNormal() throws {
        let zoom = try zoom(), same = try Home().config("[zoom]\nanimation = 0")
        zoom.obey(.in)
        zoom.use(same, restart: false)
        #expect(mac.factor == 2, "the bar reads its settings again for many reasons")
        zoom.use(same, restart: true)
        #expect(mac.factor == 1)
        zoom.obey(.in)
        zoom.use(try Home().config("[zoom]\nanimation = 0\nsteps = [4]"), restart: false)
        #expect(mac.factor == 1)
        zoom.obey(.in)
        #expect(mac.factor == 4)
    }
    @Test func itIsNormalWhenAScreenComesOrGoes() throws {
        let zoom = try zoom(), same = try Home().config("[zoom]\nanimation = 0")
        zoom.obey(.in)
        mac.screen.size.width = 2000
        zoom.use(same, restart: false)
        #expect(mac.factor == 1 && !mac.isListening)
    }
    /// On the lock screen the shortcuts of Kalon do nothing.
    @Test func itIsNormalWhenTheScreenLocks() throws {
        let zoom = try zoom("animation = 0.3")
        zoom.obey(.in)
        mac.run(0.5)
        mac.away?()
        #expect(mac.factor == 1 && !mac.isListening)
    }

    /// The old wish is still waiting to be repeated when the next one comes.
    @Test func aNewWishEndsTheOldOne() throws {
        let zoom = try zoom("animation = 0.4")
        zoom.obey(.in)
        mac.run(0.2)
        mac.deaf = 22  // the rest of the way, and the first tries at its end
        mac.run(0.25)
        zoom.obey(.reset)
        let before = mac.shown.count
        mac.run(0.35)
        let way = mac.shown.dropFirst(before).map(\.factor)
        #expect(way.count > 10 && zip(way, way.dropFirst()).allSatisfy { $0 > $1 }, "each picture is asked for once")
    }

    // MARK: what was left behind
    /// If Kalon were killed at that moment, the next start would know.
    @Test func itIsWrittenDownBeforeTheScreenChanges() throws {
        let zoom = try zoom("animation = 0.2")
        var written: [[Double]?] = []
        mac.asked = { [mac, slip] in if mac.factor == 1 { written.append(slip.range) } }
        zoom.obey(.in)
        mac.run(0.02)
        #expect(!written.isEmpty && written.allSatisfy { $0 == [1, 2] })
        mac.run(1)
        #expect(slip.range == [2, 2])
    }
    @Test func aZoomThatKalonLeftBehindIsUndoneAtTheNextStart() throws {
        (slip.range, mac.factor) = ([1, 3], 2.4)  // ended in the middle of a step
        _ = try zoom()
        #expect(mac.factor == 1 && slip.range == nil)
    }
    @Test func aZoomOfThePersonIsLeftAlone() throws {
        (slip.range, mac.factor) = ([2, 2], 4.5)
        _ = try zoom()
        #expect(mac.factor == 4.5 && slip.range == nil && mac.shown.isEmpty)
    }
    @Test func aZoomThatIsGoneIsForgotten() throws {
        slip.range = [2, 2]
        _ = try zoom()
        #expect(mac.shown.isEmpty && slip.range == nil)
    }
    @Test func itStaysOutOfTheZoomOfMacOS() throws {
        let zoom = try zoom()
        mac.factor = 4.5
        zoom.obey(.in)
        zoom.obey(.toggle)
        #expect(mac.factor == 4.5 && mac.shown.isEmpty && count.told.count == 1 && !mac.isListening)
        zoom.obey(.reset)
        #expect(mac.factor == 1, "who asks for normal gets it")
    }
    @Test func withoutTheFunctionsItSaysSoOnce() throws {
        let zoom = try zoom(missing: true)
        for order in [Zoom.Order.in, .out, .toggle, .in, .reset] { zoom.obey(order) }
        zoom.stop()
        #expect(count.told.count == 1 && mac.shown.isEmpty && !mac.isListening)
    }
    /// The tests are not the app, so the zoom of this Mac is out of their reach.
    @Test func theRealOneIsOutOfReach() {
        #expect(SkyLightZoom.ifAllowed() == nil)
        #expect(!HotKeys.isAllowed)
    }
}

/// Where the picture stands on the screen. The pointer keeps its place on the glass, and the picture moves under it.
@MainActor @Suite struct TheZoomedView {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private func view(_ factor: CGFloat, _ hand: CGPoint) -> ZoomView {
        var view = ZoomView(screen: screen)
        view.zoom(to: factor, hand: hand)
        return view
    }
    private func seen(_ view: ZoomView) -> CGRect {
        CGRect(x: view.centre.x - 500 / view.factor, y: view.centre.y - 300 / view.factor, width: 1000 / view.factor, height: 600 / view.factor)
    }
    @Test(arguments: [CGPoint(x: 250, y: 150), CGPoint(x: 0, y: 0), CGPoint(x: 999, y: 599), CGPoint(x: 500, y: 590)])
    func whatIsUnderThePointerStaysThere(_ hand: CGPoint) {
        var view = view(2, hand)
        #expect(abs(view.content(under: hand).x - hand.x) <= 0.5 && abs(view.content(under: hand).y - hand.y) <= 0.5)
        view.zoom(to: 5, hand: hand)
        #expect(abs(view.content(under: hand).x - hand.x) <= 1 && abs(view.content(under: hand).y - hand.y) <= 1)
        view.zoom(to: 1, hand: hand)
        #expect(seen(view) == screen)
    }
    @Test func thePlaceOnTheGlassIsFoundFromThePicture() {
        let view = view(5, CGPoint(x: 700, y: 100)), hand = CGPoint(x: 320, y: 40), found = view.hand(over: view.content(under: hand))
        #expect(abs(found.x - hand.x) < 0.001 && abs(found.y - hand.y) < 0.001)
    }
    @Test func itNeverShowsWhatIsBesideTheScreen() {
        for factor in [1.01, 2, 3, 5, 20] as [CGFloat] {
            for x in stride(from: 0, through: 999, by: 111) {
                for y in stride(from: 0, through: 599, by: 59) {
                    var view = view(factor, CGPoint(x: x, y: y))
                    for follow in ZoomFollow.allCases {
                        view.follow(follow, hand: CGPoint(x: 999 - x, y: 599 - y), push: CGSize(width: 5000, height: -5000))
                        #expect(screen.insetBy(dx: -0.01, dy: -0.01).contains(seen(view)), "\(factor) at \(x), \(y)")
                    }
                }
            }
        }
    }
    @Test func withThePointerEveryCornerIsReached() {
        var view = view(4, CGPoint(x: 500, y: 300))
        view.follow(.pointer, hand: .zero, push: .zero)
        #expect(seen(view).origin == .zero)
        view.follow(.pointer, hand: CGPoint(x: 1000, y: 600), push: .zero)
        #expect(seen(view).maxX == 1000 && seen(view).maxY == 600)
    }
    @Test func atTheEdgeItMovesOnlyWhenThePointerPushes() {
        let start = view(5, CGPoint(x: 500, y: 300))
        var view = start
        view.follow(.edge, hand: CGPoint(x: 900, y: 300), push: CGSize(width: 40, height: 0))
        #expect(view == start, "not there yet")
        view.follow(.edge, hand: CGPoint(x: 999, y: 300), push: CGSize(width: -40, height: 30))
        #expect(view == start, "away from it, or along it")
        // Five small pushes are as much as one large one, though each is less than a point of the picture.
        for _ in 1...5 { view.follow(.edge, hand: CGPoint(x: 999, y: 300), push: CGSize(width: 10, height: 0)) }
        #expect(view.centre == CGPoint(x: start.centre.x + 10, y: start.centre.y))
        view.follow(.edge, hand: CGPoint(x: 500, y: 0), push: CGSize(width: 0, height: -50))
        #expect(view.centre.y == start.centre.y - 10)
    }
    /// However hard it was pushed, the way back begins at once.
    @Test func aPushBeyondTheEdgeIsNotSavedUp() {
        var view = view(2, CGPoint(x: 500, y: 300))
        view.follow(.edge, hand: CGPoint(x: 999, y: 300), push: CGSize(width: 9000, height: 0))
        #expect(view.centre.x == 750)
        view.follow(.edge, hand: CGPoint(x: 0, y: 300), push: CGSize(width: -20, height: 0))
        #expect(view.centre.x == 740)
    }
    @Test func stillMeansStill() {
        let start = view(3, CGPoint(x: 100, y: 100))
        var view = start
        view.follow(.still, hand: CGPoint(x: 999, y: 599), push: CGSize(width: 50, height: 50))
        #expect(view == start)
    }
    /// macOS cuts off what is behind the comma, so a view at the far edge has to be rounded up to reach it.
    @Test func bothFarEdgesAreReachedInWholeNumbers() {
        let odd = CGRect(x: 0, y: 0, width: 1512, height: 982)
        for hand in [CGPoint.zero, CGPoint(x: 1512, y: 982)] {
            var view = ZoomView(screen: odd)
            view.zoom(to: 5, hand: hand)
            view.follow(.pointer, hand: hand, push: .zero)
            let whole = view.request, near = hand == .zero
            #expect(whole.x == whole.x.rounded() && whole.y == whole.y.rounded())
            #expect(near ? whole.x < view.centre.x && whole.y < view.centre.y : whole.x > view.centre.x && whole.y > view.centre.y)
        }
    }
}

@MainActor @Suite struct TheSettingsOfZoom {
    @Test func theyStartAsPromised() throws {
        let zoom = ZoomSettings(try Home().config(""))
        #expect(zoom.steps == [2, 3, 5] && zoom.follow == .pointer && !zoom.sharp && zoom.seconds > 0 && zoom.seconds <= 0.2)
    }
    @Test func theyAreReadFromTheFile() throws {
        let zoom = ZoomSettings(try Home().config("[zoom]\nsteps = [8, 1.5, 8, 4]\nanimation = 0\nfollow = \"edge\"\npixels = \"sharp\""))
        #expect(zoom.steps == [1.5, 4, 8] && zoom.follow == .edge && zoom.sharp && zoom.seconds == 0)
    }
    @Test(arguments: ["[1]", "[]", "[0.5, 2]", "[21]", "2", "[\"2\"]", "[-3]"]) func wrongStepsAreLeftOutAndExplained(_ steps: String) throws {
        let config = try Home().config("[zoom]\nsteps = \(steps)")
        #expect(ZoomSettings(config).steps == [2, 3, 5])
        #expect(config.problems.count == 1 && config.problems[0].contains("“steps” in [zoom] needs"), "\(config.problems)")
    }
    @Test(arguments: [
        ("5, 2, 3", [2, 3, 5]), ("2x, 4×", [2, 4]), ("3,3", [3]), ("1, 2, 100", [2, 20]), ("1.5 , 2.5", [1.5, 2.5]), ("", nil), ("abc", nil), ("1", nil),
    ] as [(String, [Double]?)]) func whatIsTypedBecomesSteps(_ text: String, _ steps: [Double]?) throws {
        #expect(Project.ready)
        #expect(try #require(SettingsList.of("zoom").first { $0.key == "steps" }).numbers(text) == steps)
    }
    @Test func everyShortcutHasASettingAndAnAction() throws {
        let config = try Home().config("")
        let keys = Zoom.shortcuts(config)
        #expect(keys.map(\.action) == ["zoom.in", "zoom.out", "zoom.reset", "zoom.toggle"])
        #expect(keys.allSatisfy { Actions.isNamed($0.action) && Keys.hot($0.keys) != nil } && Set(keys.map(\.keys)).count == 4)
        #expect(Zoom.shortcuts(try Home().config("[zoom]\nzoom_out = \"\"")).map(\.keys)[1].isEmpty)
    }
    /// Those are on for everybody who uses the zoom of macOS.
    @Test func theyAreNotThoseOfMacOS() throws {
        let taken = ["alt+cmd+=", "alt+cmd+-", "alt+cmd+8"].compactMap(Keys.hot)
        for one in Zoom.shortcuts(try Home().config("")) { #expect(!taken.contains { $0 == Keys.hot(one.keys)! }, "\(one.keys)") }
    }
    @Test func aWrongOneIsExplained() throws {
        let config = try Home().config("[zoom]\nzoom_in = \"a\"")
        #expect(config.problems.count == 1 && config.problems[0].contains("“zoom_in” in [zoom] needs keys such as"), "\(config.problems)")
        #expect(try Home().config("[zoom]\nzoom_in = \"\"").problems.isEmpty)
    }
}
