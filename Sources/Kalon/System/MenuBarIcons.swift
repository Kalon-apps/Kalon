import AppKit
import ApplicationServices

/// One icon another app put in the macOS menu bar.
struct MenuBarIcon: Identifiable {
    let id: String, name: String, bundle: String, pid: pid_t, index: Int, element: AXUIElement
    /// How many its app has.
    var count = 1
    /// What the app says about it, such as "Connected", or else its name.
    var hint: String
    /// The title it has in its app: often nothing, sometimes the name of a symbol of macOS.
    var title = ""
    /// Some apps show words instead of a picture.
    var words: String?
    var picture: NSImage?
    /// When the app was last updated.
    var updated: Date?
    /// What its app said about it, to know it again among the others of that app.
    var said = ""
    /// Its place in the menu bar of macOS, measured from the left. `nil` when its app did not say.
    var middle: CGFloat?
    /// When its app started. A picture from before says nothing about its state now.
    var started: Date?
    /// Whether its picture has a small coloured part, such as a green dot, and when that was last seen to be true. `nil` when it may be over.
    var hasStatus = false, statusFrom: Date?

    /// An app that adds or removes an icon moves its others along. The number of them is therefore part of the name,
    /// or the picture kept for one would turn up on another.
    static func name(_ bundle: String, _ index: Int, of count: Int) -> String { "\(bundle)#\(index)" + (count > 1 ? " of \(count)" : "") }
    func isHidden(by list: Set<String>) -> Bool { list.contains(bundle) || list.contains(name) || list.contains(id) }
    var isAlone: Bool { id == Self.name(bundle, index, of: 1) }
    /// The same icon after an update of its app is worth a new picture.
    var edition: String { "\(id) \(updated?.timeIntervalSince1970 ?? 0)" }
    /// All that decides what is drawn for it and what a click opens, as long as its saved pictures are the same.
    var facts: [String] { [edition, "\(pid)", name, hint, title] }
    /// The same one in a later list, although its app may have started again or have others beside it now.
    func now(among icons: [MenuBarIcon]) -> MenuBarIcon? { icons.first { CFEqual($0.element, element) } ?? icons.first { $0.id == id } }
    /// Whether its words are news, such as a temperature, rather than a fixed name.
    func saysMore(than old: MenuBarIcon) -> Bool { id == old.id && words != nil && old.words != nil && words != old.words }
}

/// One running app, and what is needed to ask it for its icons.
struct MenuBarApp {
    let pid: pid_t, bundle: String
    /// Only wanted from the few that have an icon.
    let name: () -> String, url: () -> URL?, started: () -> Date?
}

/// The other apps on this Mac. Tests have made-up ones.
struct MenuBarApps {
    var allowed: () -> Bool = AXIsProcessTrusted
    /// Those with these numbers, or all.
    var running: (Set<pid_t>?) -> [MenuBarApp] = { some in
        (some.map { $0.compactMap(NSRunningApplication.init) } ?? NSWorkspace.shared.runningApplications).compactMap(MenuBarApp.init)
    }
    /// `nil` when the app is too busy to answer.
    var icons: (MenuBarApp) -> [MenuBarIcon]? = MenuBarIconsSource.icons
    var badges: (Set<pid_t>) -> [pid_t: AppBadge] = AppBadge.of
    /// Another number than last time means that a badge may be new.
    var seed: () -> UInt32? = AppBadge.seed
    /// The windows of the icons in the menu bar, by their numbers.
    var windows: () -> [UInt32: String] = MenuBarNews.windows
    var middle: (MenuBarIcon) -> CGFloat? = { $0.element.answers(["AXPosition", "AXSize"])?.middle }
}
extension MenuBarApp {
    /// Not Kalon itself, nor what macOS puts there: the bar has widgets for that.
    init?(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, id != "com.apple.controlcenter", id != Bundle.main.bundleIdentifier else { return nil }
        self.init(pid: app.processIdentifier, bundle: id, name: { app.localizedName ?? "" }, url: { app.bundleURL }, started: { app.launchDate })
    }
}

/// The menu bar icons of all running apps. Nothing is asked regularly, and only the app that has news is asked: when it started, when one
/// of its icons came, went or changed its width, and when the pointer comes to the bar.
final class MenuBarIconsSource: Source {
    static let shared = MenuBarIconsSource()
    @Published private(set) var icons: [MenuBarIcon] = []
    /// The person may not want it.
    var peeks = true
    /// A status only has to be true where it is shown in its colour, and for the icons the person wants to see.
    var colors = IconColors.one, hidden: Set<String> = []
    /// How much is unread, by the number of the app's program. Nobody asks for them while they are switched off.
    private(set) var badges: [pid_t: AppBadge] = [:]
    var counts = true { didSet { if counts != oldValue { count(anyway: true) } } }
    private var seed: UInt32?
    var apps = MenuBarApps()
    private(set) var news: MenuBarNews?
    private var watch: AppWatch?, peeking: DispatchWorkItem?, peeked = Date.distantPast, tries = 0, uncopied: Set<String> = []
    /// Icons whose words change. Those are shown, because a picture of them is old at once.
    private var live: Set<String> = []
    private var drawing: Set<String> = [], last = Date.distantPast, lastOfAll = Date.distantPast
    /// The pictures on show, and which files they are from.
    private var made: [String: (files: [String], picture: NSImage?, hasStatus: Bool)] = [:]
    /// When an icon was last seen as it is, what its app said about it then, and how often a new word was a reason to look again.
    private var seen: [String: (at: Date, said: String)] = [:], turns: [String: Int] = [:], over: Timer?
    private var away: PointerAway?, resting = Double.infinity
    /// How long a status is believed.
    static let believed = 600.0
    /// What the pictures on show were made from. Making them anew takes far longer than looking whether that is needed.
    private var shown: [[String]]?
    private let queue = DispatchQueue(label: "menu bar icons", qos: .utility)

    /// Reading other apps' menu bar items needs the Accessibility permission.
    var allowed: Bool { apps.allowed() }
    func ask() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    override func start() {
        watch = AppWatch(
            started: { [weak self] in $0.map(\.processIdentifier).forEach { self?.follow($0) } },
            ended: { [weak self] in self?.drop($0.map(\.processIdentifier)) })
        news = MenuBarNews(on: queue, icons: apps.windows) { [weak self] in self?.hear($0) }
        read()
    }
    override func stop() {
        watch = nil
        news?.stop()
        news = nil
        peeking?.cancel()
        peeking = nil
        icons = []
        shown = nil
        (badges, seed) = ([:], nil)
        over?.invalidate()
        away = nil
    }

    /// No app tells anyone about a new badge, and neither does macOS. So the bar compares one number whenever it is awake for something else,
    /// which is every two seconds for the graphs of the control center and every minute for the clock. It never wakes up for this.
    func awake() { if running, counts { count(anyway: false) } }
    private func count(anyway: Bool) {
        guard running else { return }
        guard counts else {
            seed = nil
            tell([:])
            return
        }
        let now = apps.seed()
        guard anyway || now != seed else { return }
        seed = now
        let owners = Set(icons.map(\.pid))
        queue.async { [weak self, apps] in
            let found = apps.badges(owners)
            DispatchQueue.main.async { if let self, self.running, self.counts { self.tell(found) } }
        }
    }
    func tell(_ new: [pid_t: AppBadge]) {
        guard new != badges else { return }
        badges = new
        changed()
    }

    /// Someone who looks at the bar should see the truth, also about an app that changes its icon without a sign.
    func look() {
        news?.patient()
        if Date().timeIntervalSince(last) > 2 { read(Date().timeIntervalSince(lastOfAll) > 30 ? nil : Set(icons.map(\.pid))) }
        copyFromScreen()
        awake()
        for icon in icons where icon.hasStatus { turns[icon.id] = nil }
        // Somebody looks at a status that may be over. That is the moment to find out, once the pointer has left the edge of the screen.
        if colors != .one, icons.contains(where: { $0.hasStatus && $0.statusFrom == nil && !$0.isHidden(by: hidden) }) {
            tries = 0
            renew(1, Self.believed)
        }
    }
    /// Many apps add their icon late, some only once they are signed in, or a second one. The window server tells about it. That is no promise of
    /// macOS, so an app that just started is also asked a few times.
    static let looks = [0.5, 1.5, 3, 6, 12, 25, 50]
    func follow(_ app: pid_t) {
        for delay in Self.looks {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.read([app])
            }
        }
    }
    private func drop(_ gone: [pid_t]) { if icons.contains(where: { gone.contains($0.pid) }) { take(icons.filter { !gone.contains($0.pid) }) } }
    private func hear(_ news: MenuBarNews.News) { read(news == .new ? nil : Set(icons.map(\.pid))) }

    /// Asks these apps, or all, and puts their answers in place of what was known about them.
    /// One that is busy is asked again after 1, 2 and 4 seconds, for an app is busiest when it just started.
    private func read(_ some: Set<pid_t>? = nil, again: Double = 1) {
        guard running else { return }
        guard allowed else {
            shown = nil
            changed()
            return
        }
        last = Date()
        if some == nil { lastOfAll = last }
        let asked = apps.running(some)
        let known = icons
        queue.async { [weak self, apps] in
            var silent: Set<pid_t> = []
            var found: [MenuBarIcon] = []
            for app in asked { if let answer = apps.icons(app) { found += answer } else { silent.insert(app.pid) } }
            // One that does not say where it is stays where it was. At the front it would push all others along.
            let lost = Set(found.filter { $0.middle == nil }.map(\.pid))
            for index in found.indices where found[index].middle == nil { found[index].middle = known.first { $0.id == found[index].id }?.middle }
            // One that came or went moves the others along.
            let others = known.filter { some?.contains($0.pid) == false }
            var places: [String: CGFloat] = [:]
            let still = others + known.filter { silent.contains($0.pid) } + found
            if !others.isEmpty, Set(still.map(\.id)) != Set(known.map(\.id)) { for icon in others { places[icon.id] = apps.middle(icon) } }
            let missing = MenuBarArt.missing(found, among: asked)
            DispatchQueue.main.async {
                guard let self else { return }
                let answered = (some ?? Set(asked.map(\.pid) + known.map(\.pid))).subtracting(silent)
                let rest = self.icons.filter { !answered.contains($0.pid) }.map { icon in
                    var icon = icon
                    icon.middle = places[icon.id] ?? icon.middle
                    return icon
                }
                self.show((rest + found).sorted { ($0.middle ?? 0) < ($1.middle ?? 0) })
                self.draw(missing)
                let more = silent.union(lost)
                if again <= 4, !more.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + again) { self.read(more, again: again * 2) } }
            }
        }
    }
    private func draw(_ apps: [URL]) {
        let new = apps.filter { drawing.insert($0.path).inserted }
        guard !new.isEmpty else { return }
        MenuBarArt.draw(new) { [weak self] in
            self?.drawing.subtract(new.map(\.path))
            if let self { show(icons) }
        }
    }
    private func show(_ found: [MenuBarIcon]) { if running { take(found) } }
    /// Tells the bar only when something about them is different.
    func take(_ found: [MenuBarIcon]) {
        for icon in found where !live.contains(icon.id) && icons.contains(where: { icon.saysMore(than: $0) }) {
            live.insert(icon.id)
            MenuBarArt.forget(icon)  // or the next start would show those words
        }
        let old = icons
        icons = found.map(dressed)
        waitForTheEnd()
        let facts = icons.map { $0.facts + ["\(live.contains($0.id))", "\($0.statusFrom != nil)"] + MenuBarArt.dates(of: $0) }
        guard facts != shown else { return }
        shown = facts
        if Set(old.map(\.pid)) != Set(icons.map(\.pid)) { count(anyway: true) }
        changed()
        renewIfNeeded(after: old)
        SeenIcon.remember(icons)
        // Once for each new icon: some can never be copied, for example those macOS hides behind the notch.
        let new = lasting.filter { !MenuBarArt.copied($0) && !uncopied.contains($0.edition) }
        if !new.isEmpty {
            uncopied.formUnion(new.map(\.edition))
            peek(after: 1.5)
        }
    }
    /// With its picture, and whether the status in that is still true.
    private func dressed(_ icon: MenuBarIcon) -> MenuBarIcon {
        var icon = icon
        if live.contains(icon.id), icon.words != nil {
            icon.picture = nil
            return icon
        }
        let files = MenuBarArt.dates(of: icon)
        if made[icon.id]?.files != files {
            let picture = MenuBarArt.picture(of: icon)
            // Only a copy of the real icon can hold a state of now.
            let parts = MenuBarArt.copyDate(icon) == nil ? nil : picture?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(IconParts.init)
            made[icon.id] = (files, picture, parts?.hasStatus ?? false)
        }
        icon.picture = made[icon.id]?.picture ?? icon.picture
        icon.hasStatus = made[icon.id]?.hasStatus ?? false
        if icon.hasStatus, let at = seen[icon.id]?.at ?? MenuBarArt.copyDate(icon) {
            let same = (seen[icon.id]?.said ?? icon.said) == icon.said
            icon.statusFrom = same && at >= icon.started ?? .distantPast && Date().timeIntervalSince(at) < Self.believed ? at : nil
        }
        return icon
    }
    /// One look at the clock when the next status is over, and none when there is none.
    private func waitForTheEnd() {
        over?.invalidate()
        guard let next = icons.compactMap({ $0.hasStatus ? $0.statusFrom : nil }).min() else { return }
        over = .scheduledTimer(withTimeInterval: max(1, next.timeIntervalSinceNow + Self.believed), repeats: false) { [weak self] _ in self?.redraw() }
        over?.tolerance = 20
    }
    /// An app that starts again or says something new about an icon has probably changed its picture. One that always says something new is left alone.
    private func renewIfNeeded(after old: [MenuBarIcon]) {
        guard colors != .one else { return }
        let changed = lasting.filter { icon in
            guard !icon.isHidden(by: hidden) else { return false }
            guard let before = old.first(where: { $0.id == icon.id }), before.pid == icon.pid else { return icon.hasStatus && icon.statusFrom == nil }
            guard before.said != icon.said else { return false }
            turns[icon.id, default: 0] += 1
            return turns[icon.id]! <= 3
        }
        // One that only just started may still be signing in.
        if !changed.isEmpty { renew(old.count < icons.count ? 10 : 1.5, 60) }
    }
    /// Copies the icons anew after so many seconds, unless the last copies are younger than the second number says. Tests only count.
    lazy var renew: (Double, Double) -> Void = { [weak self] in self?.peek(after: $0, rest: $1) }
    /// Those of which a picture stays true for a while.
    private var lasting: [MenuBarIcon] { icons.filter { !live.contains($0.id) } }
    /// `nil` when the app is too busy to answer. Its icons then stay as they are.
    static func icons(of app: MenuBarApp) -> [MenuBarIcon]? {
        let element = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(element, 0.25)
        let bar: AXUIElement
        switch element.ask("AXExtrasMenuBar") {
        case .success(let found?): bar = found
        case .success(nil): return []
        case .failure: return nil
        }
        // Everything about one icon in a single question.
        var all: [(item: AXUIElement, facts: AXUIElement.Answers)] = []
        for item in bar.children {
            guard let facts = item.answers(["AXRole", "AXPosition", "AXSize", "AXTitle", "AXHelp", "AXDescription"]) else { return nil }
            if facts.text("AXRole") == "AXMenuBarItem" { all.append((item, facts)) }
        }
        let name = all.isEmpty ? "" : app.name()
        let started = all.isEmpty ? nil : app.started()
        let updated = all.isEmpty ? nil : app.url().flatMap(MenuBarArt.updated)
        return all.enumerated().compactMap { index, one in
            guard one.facts.middle != nil || (one.facts.size?.width ?? 0) > 0 else { return nil }  // hidden by its app
            let title = one.facts.text("AXTitle") ?? ""
            var icon = MenuBarIcon(
                id: MenuBarIcon.name(app.bundle, index, of: all.count), name: name, bundle: app.bundle, pid: app.pid, index: index, element: one.item,
                hint: one.facts.about.map { $0.contains(name) ? $0 : "\(name): \($0)" } ?? name, title: title, updated: updated)
            icon.count = all.count
            icon.started = started
            icon.said = one.facts.said
            icon.middle = one.facts.middle
            if !title.isEmpty {
                if let symbol = NSImage(systemSymbolName: title, accessibilityDescription: nil) {
                    icon.picture = symbol
                } else if title.count <= 16, title != name {
                    icon.words = title
                }
            }
            return icon
        }
    }

    // MARK: the real pictures
    /// While macOS shows its own menu bar, every icon there is the real thing, in the state it has right now. Keeps a copy of each.
    private func copyFromScreen() {
        guard !icons.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        let icons = lasting
        queue.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            let first = MenuBarArt.windows()
            guard !first.isEmpty else { return }
            Thread.sleep(forTimeInterval: 0.25)
            guard MenuBarArt.windows() == first else { return }  // still sliding in or out
            let found = Self.keep(MenuBarArt.capture(first), as: icons)
            DispatchQueue.main.async { self?.saw(found) }
        }
    }
    /// Copies the icons while the menu bar is hidden, as soon as that disturbs nobody. `rest` is how long the last copies stay good.
    /// Only for a reason: macOS shows its recording dot for half a minute each time, as it should.
    func peek(after delay: Double, rest: Double = 0) {
        guard peeks else { return }
        resting = min(resting, rest)  // one copy is enough for all who want one
        guard peeking == nil, away == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            peeking = nil
            let rest = resting
            resting = .infinity
            guard running, !icons.isEmpty, Date().timeIntervalSince(peeked) > rest else { return }
            guard MenuBarPeek.allowed else {
                if MenuBarPeek.isInTheWay {
                    resting = rest
                    away = PointerAway({ !MenuBarPeek.isInTheWay }) { [weak self] in
                        self?.away = nil
                        self?.peek(after: 0.1, rest: rest)
                    }
                } else if tries < 5, CGPreflightScreenCaptureAccess() {
                    tries += 1
                    peek(after: min(6, pow(2, Double(tries - 1))), rest: rest)  // the menu bar of macOS is gone a moment after the pointer
                }
                return
            }
            tries = 0
            peeked = Date()
            let icons = lasting
            queue.async { [weak self] in
                let found = Self.keep(MenuBarPeek.look(), as: icons)
                DispatchQueue.main.async { self?.saw(found) }
            }
        }
        peeking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    private func redraw() { if !icons.isEmpty { take(icons) } }
    /// These were just seen as they are.
    func saw(_ found: [MenuBarIcon]) {
        for icon in found { seen[icon.id] = (Date(), icon.said) }
        redraw()
    }
    /// Those that were found, each with its picture saved.
    private static func keep(_ found: [(window: MenuBarArt.Window, picture: CGImage)], as icons: [MenuBarIcon]) -> [MenuBarIcon] {
        let windows = found.map(\.window)
        return icons.filter { icon in
            guard let window = MenuBarArt.window(of: icon, middle: icon.element.middle, among: windows, alone: icon.isAlone),
                let own = found.first(where: { $0.window == window })
            else { return false }
            _ = MenuBarArt.keep(own.picture, for: icon)
            return true
        }
    }
}
