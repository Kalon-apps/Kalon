import SwiftUI

/// The settings app: a normal window that edits the same file you can edit by hand.
final class SettingsApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let m: SettingsModel
    var window: NSWindow!
    static var shared: SettingsApp!
    init(_ m: SettingsModel) { self.m = m }

    static func main(_ file: URL, page: String) -> Never {
        let m = SettingsModel(file: file)
        shared = SettingsApp(m)
        shared.go(page)
        let app = NSApplication.shared
        app.setActivationPolicy(CommandLine.arguments.contains("--snapshot") ? .prohibited : .regular)
        app.delegate = shared
        app.run()
        exit(0)
    }
    /// "look", "widget.weather", ...
    func go(_ page: String) {
        if page != "open", !page.isEmpty { m.open(page) }
    }
    func applicationDidFinishLaunching(_: Notification) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Kalon Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 700, height: 480)
        window.isReleasedWhenClosed = false
        window.contentView = EagerHost(rootView: SettingsWindow(m: m))
        window.delegate = self
        if !CommandLine.arguments.contains("--snapshot") {
            window.center()
            if !Rehearsal.quiet { window.setFrameAutosaveName("kalon.settings") }
        }
        menus()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), args.count > i + 3, let w = Double(args[i + 2]), let h = Double(args[i + 3]) {
            snapshot(args[i + 1], NSSize(width: w, height: h))
            return
        }
        if let i = args.firstIndex(of: "--scroll"), args.count > i + 2, let w = Double(args[i + 1]), let h = Double(args[i + 2]) {
            ScrollCheck.run(window, NSSize(width: w, height: h)) { [m] in m.objectWillChange.send() }
            return
        }
        if let i = args.firstIndex(of: "--glide"), args.count > i + 2, let w = Double(args[i + 1]), let h = Double(args[i + 2]) {
            GlideCheck.run(window, NSSize(width: w, height: h))
            return
        }
        if let i = args.firstIndex(of: "--drag"), args.count > i + 4, let w = Double(args[i + 2]), let h = Double(args[i + 3]) {
            DragCheck.run(window, args[i + 1], NSSize(width: w, height: h), args[i + 4])
            return
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        DistributedNotificationCenter.default().addObserver(forName: .init("kalon.page"), object: nil, queue: .main) { [weak self] n in
            self?.go(n.object as? String ?? "")
            self?.window.makeKeyAndOrderFront(nil)
        }
    }
    /// Draws the page to a picture without opening a window. For checking the design: --snapshot FILE WIDTH HEIGHT
    private func snapshot(_ file: String, _ size: NSSize) {
        window.setContentSize(size)
        if let i = CommandLine.arguments.firstIndex(of: "--find") { m.query = CommandLine.arguments[i + 1] }
        // --open "widget/clock/Text,widget/clock/Text/more" shows groups as if they had been clicked.
        if let i = CommandLine.arguments.firstIndex(of: "--open") {
            for id in CommandLine.arguments[i + 1].split(separator: ",") { m.folds[String(id)] = true }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--offer") {
            m.offered = (try? AppFormat.read(URL(fileURLWithPath: CommandLine.arguments[i + 1]))) ?? []
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [window] in
            let v = window!.contentView!
            v.layoutSubtreeIfNeeded()
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
            exit(0)
        }
    }
    /// The launcher's list of settings follows the widgets in the bar.
    func applicationWillTerminate(_: Notification) { if LauncherCommands.connected(m.store) { m.launcherCommands(true) } }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
    /// While you type it takes back your typing, and otherwise your last change.
    @objc private func undo() {
        if let text = window.firstResponder as? NSTextView, let typed = text.undoManager, typed.canUndo { typed.undo() } else { m.undo() }
    }
    @objc private func turn(_ item: NSMenuItem) {
        m.query = ""
        if let page = Page.all.first(where: { $0.name == item.title }) { m.open(page.id) }
    }
    @objc private func about() { m.open("about") }
    private func menus() {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector?, String, AnyObject?)]) {
            let i = NSMenuItem()
            let s = NSMenu(title: title)
            for x in items {
                let e = NSMenuItem(title: x.0, action: x.1, keyEquivalent: x.2)
                e.target = x.3
                s.addItem(e)
            }
            i.submenu = s
            bar.addItem(i)
        }
        add(
            "Kalon Settings",
            [
                ("About Kalon", #selector(about), "", self), ("Close", #selector(NSWindow.performClose(_:)), "w", nil),
                ("Quit", #selector(NSApplication.terminate(_:)), "q", nil),
            ])
        add(
            "Edit",
            [
                ("Undo", #selector(undo), "z", self), ("Search settings", #selector(SettingsModel.startSearch), "f", m),
                ("Cut", #selector(NSText.cut(_:)), "x", nil), ("Copy", #selector(NSText.copy(_:)), "c", nil), ("Paste", #selector(NSText.paste(_:)), "v", nil),
                ("Select All", #selector(NSText.selectAll(_:)), "a", nil),
            ])
        add("Go", Page.all.enumerated().map { ($1.name, #selector(turn), $0 < 9 ? "\($0 + 1)" : "", self) })
        NSApp.mainMenu = bar
    }
}

/// A click that comes from another app counts at once. Normally macOS uses it up for bringing the window to the front.
final class EagerHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
    /// What scrolls refuses such a click, and cannot be told otherwise. So this view takes it in its place.
    override func hitTest(_ point: NSPoint) -> NSView? { taker(at: point, of: NSApp.currentEvent) }
    func taker(at point: NSPoint, of event: NSEvent?) -> NSView? {
        let found = super.hitTest(point)
        guard let event, event.type == .leftMouseDown, window?.isKeyWindow == false else { return found }
        return found?.acceptsFirstMouse(for: event) == false ? self : found
    }
}
