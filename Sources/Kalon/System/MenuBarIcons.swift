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
    /// Its place in the menu bar of macOS, measured from the left.
    var middle: CGFloat = 0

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

struct MenuBarApps {
    var allowed: () -> Bool = AXIsProcessTrusted
}

/// The menu bar icons of all running apps. Nothing is asked regularly: it reads when an app starts or quits, when the
/// pointer comes to the bar, and when macOS shows its own menu bar.
final class MenuBarIconsSource: Source {
    static let shared = MenuBarIconsSource()
    @Published private(set) var icons: [MenuBarIcon] = []
    /// The person may not want it.
    var peeks = true
    /// The other apps. Tests have made-up ones.
    var apps = MenuBarApps()
    private var watch: AppWatch?, peeking: DispatchWorkItem?, peeked = Date.distantPast, tries = 0, uncopied: Set<String> = []
    /// Icons whose words change. Those are shown, because a picture of them is old at once.
    private var live: Set<String> = []
    private var drawing: Set<String> = [], last = Date.distantPast
    /// What the pictures on show were made from. Making them anew takes far longer than looking whether that is needed.
    private var shown: [[String]]?
    private let queue = DispatchQueue(label: "menu bar icons", qos: .utility)

    /// Reading other apps' menu bar items needs the Accessibility permission.
    var allowed: Bool { apps.allowed() }
    func ask() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    override func start() {
        watch = AppWatch(
            started: { [weak self] _ in for delay in [0.5, 3, 12] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.read() } } },  // many add their icon late
            ended: { [weak self] _ in self?.read() })
        read()
    }
    override func stop() {
        watch = nil
        peeking?.cancel()
        peeking = nil
        icons = []
        shown = nil
    }
    /// Apps also add, remove and change icons without telling anyone. Someone who looks at the bar should see the truth.
    func look() {
        if Date().timeIntervalSince(last) > 2 { read() }
        copyFromScreen()
    }

    private func read() {
        guard running else { return }
        guard allowed else {
            shown = nil
            changed()
            return
        }
        last = Date()
        let own = Set(["com.apple.controlcenter", Bundle.main.bundleIdentifier ?? ""])
        let known = icons
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map { !own.contains($0) } ?? false }
        queue.async { [weak self] in
            let found = apps.flatMap { app in Self.icons(of: app) ?? known.filter { $0.pid == app.processIdentifier }.map { ($0.element.middle, $0) } }
            let sorted = found.sorted { $0.0 < $1.0 }.map(\.1)
            let missing = MenuBarArt.missing(sorted, among: apps)
            DispatchQueue.main.async {
                self?.show(sorted)
                self?.draw(missing)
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
        let facts = found.map { $0.facts + ["\(live.contains($0.id))"] + MenuBarArt.dates(of: $0) }
        if facts == shown {
            icons = zip(found, icons).map { new, old in
                var new = new
                new.picture = old.picture
                return new
            }
            return
        }
        shown = facts
        icons = found.map { icon in
            var icon = icon
            icon.picture = live.contains(icon.id) && icon.words != nil ? nil : MenuBarArt.picture(of: icon) ?? icon.picture
            return icon
        }
        changed()
        SeenIcon.remember(icons)
        // Once for each new icon: some can never be copied, for example those macOS hides behind the notch.
        let new = lasting.filter { !MenuBarArt.copied($0) && !uncopied.contains($0.edition) }
        if !new.isEmpty {
            uncopied.formUnion(new.map(\.edition))
            peek(after: 1.5)
        }
    }
    /// Those of which a picture stays true for a while.
    private var lasting: [MenuBarIcon] { icons.filter { !live.contains($0.id) } }
    /// `nil` when the app is too busy to answer. Its icons then stay as they are.
    private static func icons(of app: NSRunningApplication) -> [(CGFloat, MenuBarIcon)]? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let bundle = app.bundleIdentifier else { return [] }
        let bar: AXUIElement
        switch element.ask("AXExtrasMenuBar") {
        case .success(let found?): bar = found
        case .success(nil): return []
        case .failure: return nil
        }
        let name = app.localizedName ?? ""
        let updated = app.bundleURL.flatMap(MenuBarArt.updated)
        let all = bar.icons
        return all.enumerated().compactMap { index, item in
            let middle = item.middle
            guard middle > 0 || item.size.width > 0 else { return nil }  // hidden by its app
            let title = item.text("AXTitle") ?? ""
            let said = item.about
            var icon = MenuBarIcon(
                id: MenuBarIcon.name(bundle, index, of: all.count), name: name, bundle: bundle, pid: app.processIdentifier, index: index, element: item,
                hint: said.map { $0.contains(name) ? $0 : "\(name): \($0)" } ?? name, title: title, updated: updated)
            icon.count = all.count
            icon.said = item.said
            if !title.isEmpty {
                if let symbol = NSImage(systemSymbolName: title, accessibilityDescription: nil) {
                    icon.picture = symbol
                } else if title.count <= 16, title != name {
                    icon.words = title
                }
            }
            return (middle, icon)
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
            if Self.keep(MenuBarArt.capture(first), as: icons) { DispatchQueue.main.async { self?.redraw() } }
        }
    }
    /// Copies the icons while the menu bar is hidden, as soon as that disturbs nobody. `rest` is how long the last copies stay good.
    /// Only for a reason: macOS shows its recording dot for half a minute each time, as it should.
    func peek(after delay: Double, rest: Double = 0) {
        guard peeks, peeking == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            peeking = nil
            guard running, !icons.isEmpty, Date().timeIntervalSince(peeked) > rest else { return }
            guard MenuBarPeek.allowed else {
                if tries < 5, CGPreflightScreenCaptureAccess() {
                    tries += 1
                    peek(after: 6, rest: rest)
                }
                return
            }
            tries = 0
            peeked = Date()
            let icons = lasting
            queue.async { [weak self] in
                if Self.keep(MenuBarPeek.look(), as: icons) { DispatchQueue.main.async { self?.redraw() } }
            }
        }
        peeking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    private func redraw() { show(icons) }
    /// `true` when at least one picture is new.
    private static func keep(_ found: [(window: MenuBarArt.Window, picture: CGImage)], as icons: [MenuBarIcon]) -> Bool {
        let windows = found.map(\.window)
        let new = icons.filter { icon in
            guard let window = MenuBarArt.window(of: icon, middle: icon.element.middle, among: windows, alone: icon.isAlone) else { return false }
            return found.first { $0.window == window }.map { MenuBarArt.keep($0.picture, for: icon) } ?? false
        }
        return !new.isEmpty
    }
}
