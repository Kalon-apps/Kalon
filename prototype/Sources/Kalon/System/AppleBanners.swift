import AppKit
import ApplicationServices

/// Reads the banners macOS shows and moves them out of sight, so Kalon can show them its own way.
///
/// macOS gives nobody another app's notifications. But its banners are windows, and a program with the Accessibility
/// permission may read and move windows. The banner itself lives on where it cannot be seen, so its buttons still work.
final class AppleBanners {
    struct Banner {
        let note: Note, element: AXUIElement
        /// Presses the banner, or one of its buttons. `false` when macOS has taken it away already.
        func press(_ button: String?) -> Bool {
            AXUIElementSetMessagingTimeout(element, 1)  // the bar waits for this answer
            var names: CFArray?
            guard AXUIElementCopyActionNames(element, &names) == .success, let actions = names as? [String] else { return false }
            guard let button else { return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success }
            guard let action = actions.first(where: { AppleBanners.title($0) == button }) else { return false }
            return AXUIElementPerformAction(element, action as CFString) == .success
        }
    }
    private static let program = "com.apple.notificationcenterui",
        kinds: Set = ["AXNotificationCenterBanner", "AXNotificationCenterAlert", "AXNotificationCenterBannerStack", "AXNotificationCenterAlertStack"]
    private var observer: AXObserver?, app: AXUIElement?, launch: AppWatch?, heard: (Banner) -> Void = { _ in }, leave: Set<String> = []
    private var seen: [String] = [], moved: [(AXUIElement, CGPoint)] = [], look: DispatchWorkItem?

    func start(leaving leave: Set<String>, _ heard: @escaping (Banner) -> Void) {
        self.leave = leave
        self.heard = heard
        guard observer == nil, AXIsProcessTrusted() else { return }
        launch = AppWatch(started: { [weak self] in if $0.contains(where: { $0.bundleIdentifier == Self.program }) { self?.attach() } })
        attach()
    }
    func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        app = nil
        launch = nil
        look?.cancel()
        putBack()
    }
    private func attach() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        moved = []
        guard let process = NSRunningApplication.runningApplications(withBundleIdentifier: Self.program).first else { return }
        let app = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        self.app = app
        let call: AXObserverCallback = { _, _, _, me in Unmanaged<AppleBanners>.fromOpaque(me!).takeUnretainedValue().soon() }
        guard AXObserverCreate(process.processIdentifier, call, &observer) == .success, let observer else { return }
        for event in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXUIElementDestroyedNotification, kAXLayoutChangedNotification] {
            AXObserverAddNotification(observer, app, event as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        soon()
    }
    /// A new banner causes many events at once, so they count as one.
    private func soon() {
        guard look == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.look = nil
            self?.read()
        }
        look = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: work)
    }

    private func read() {
        guard let app else { return }
        for window in app.list("AXWindows") {
            let banners = Self.banners(in: window, depth: 0)
            // The same window also holds the Notification Centre the person opens. That one stays where it is.
            if banners.isEmpty, window.position.x < Self.away { continue }
            if banners.isEmpty || Self.isTheCenter(window, depth: 0) {
                bringBack(window)
                continue
            }
            let notes = banners.compactMap(Self.read)
            if notes.contains(where: { leave.contains($0.note.app) }) {
                putBack()
                continue
            }
            hide(window)
            for banner in notes.reversed() {
                let mark = [banner.note.app, banner.note.title, banner.note.body, banner.element.text("AXIdentifier") ?? ""].joined(separator: "\n")
                if !seen.contains(mark) {
                    seen = (seen + [mark]).suffix(40)
                    heard(banner)
                }
            }
        }
    }
    private func hide(_ window: AXUIElement) {
        let place = window.position
        guard place.x < Self.away else { return }
        if !moved.contains(where: { CFEqual($0.0, window) }) { moved.append((window, place)) }
        window.move(to: CGPoint(x: 30_000, y: place.y))
    }
    /// Further right than any screen.
    private static let away: CGFloat = 20_000
    /// Also after a Kalon that ended without tidying up.
    private func bringBack(_ window: AXUIElement) {
        guard window.position.x >= Self.away else { return }
        window.move(to: moved.first { CFEqual($0.0, window) }?.1 ?? CGPoint(x: (NSScreen.screens.first?.frame.maxX ?? 0) - window.size.width, y: window.position.y))
        moved.removeAll { CFEqual($0.0, window) }
    }
    private func putBack() {
        for (window, place) in moved { window.move(to: place) }
        moved = []
    }

    private static func banners(in element: AXUIElement, depth: Int) -> [AXUIElement] {
        if let kind = element.text("AXSubrole"), kinds.contains(kind) { return [element] }
        return depth > 8 ? [] : element.children.flatMap { banners(in: $0, depth: depth + 1) }
    }
    private static func isTheCenter(_ element: AXUIElement, depth: Int) -> Bool {
        if let name = element.text("AXIdentifier"), marksTheCenter(name) { return true }
        return depth <= 6 && element.children.contains { isTheCenter($0, depth: depth + 1) }
    }
    /// Only the opened Notification Centre has widgets, or at least the button to add them. Two banners at once also stand in a list,
    /// and a banner's window has an empty place for widgets, so neither of those says anything.
    static func marksTheCenter(_ name: String) -> Bool { name.hasPrefix("widget") && name != "widgets-overlay-view" }
    private static func read(_ element: AXUIElement) -> Banner? {
        var parts: [String: String] = [:]
        var loose: [String] = []
        func gather(_ element: AXUIElement, _ depth: Int) {
            for child in element.children {
                if child.text("AXRole") == "AXStaticText", let words = child.text("AXValue"), !words.isEmpty {
                    if let name = child.text("AXIdentifier"), ["title", "subtitle", "body", "date"].contains(name) {
                        parts[name] = words
                    } else {
                        loose.append(words)
                    }
                }
                if depth < 5 { gather(child, depth + 1) }
            }
        }
        gather(element, 0)
        // "Messages, Ada, Are you there?": the app's name comes first.
        let spoken = element.text("AXDescription") ?? ""
        let title = parts["title"] ?? loose.first ?? ""
        let body = [parts["subtitle"], parts["body"] ?? (parts["title"] == nil ? loose.dropFirst().joined(separator: "\n") : nil)].compactMap { $0 }.filter {
            !$0.isEmpty
        }.joined(separator: "\n")
        guard !title.isEmpty || !body.isEmpty else { return nil }
        let app = appName(spoken, before: title)
        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        let buttons = ((names as? [String]) ?? []).compactMap(Self.title).filter { !["Close", "Clear All", "Show Details", "Options"].contains($0) }
        return Banner(note: Note(app: app, path: find(app), title: title, body: body, buttons: Array(buttons.prefix(3))), element: element)
    }
    static func appName(_ spoken: String, before title: String) -> String {
        if !title.isEmpty, let at = spoken.range(of: ", " + title), at.lowerBound > spoken.startIndex { return String(spoken[..<at.lowerBound]) }
        return spoken.components(separatedBy: ", ").first ?? ""
    }
    /// macOS writes its own actions as "AXPress", and an app's as "Name:Reply\nTarget:0x0\nSelector:(null)".
    static func title(_ action: String) -> String? { action.hasPrefix("Name:") ? action.dropFirst(5).split(separator: "\n").first.map(String.init) : nil }
    private static func find(_ name: String) -> String? {
        NSWorkspace.shared.runningApplications.first { $0.localizedName == name }?.bundleURL?.path
            ?? [
                "/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", NSHomeDirectory() + "/Applications",
                "/System/Library/CoreServices",
            ].map { "\($0)/\(name).app" }.first(where: FileManager.default.fileExists)
    }
}
