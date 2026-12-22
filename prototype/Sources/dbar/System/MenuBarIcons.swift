import AppKit
import ApplicationServices

/// One icon another app put in the macOS menu bar.
struct MenuBarIcon: Identifiable {
    let id: String, name: String, bundle: String, pid: pid_t, index: Int, element: AXUIElement
    /// What the app says about it, such as "Connected", or else its name.
    var hint: String
    /// Some apps show words instead of a picture.
    var words: String?
    var picture: NSImage?
}

/// The menu bar icons of all running apps. Nothing is asked regularly: it reads when an app starts or quits, when the
/// pointer comes to the bar, and when macOS shows its own menu bar.
final class MenuBarIconsSource: Source {
    static let shared = MenuBarIconsSource()
    @Published private(set) var icons: [MenuBarIcon] = []
    private var watch: WorkspaceWatch?, drawing: Set<String> = [], last = Date.distantPast
    private let queue = DispatchQueue(label: "menu bar icons", qos: .utility)

    /// Reading other apps' menu bar items needs the Accessibility permission.
    var allowed: Bool { AXIsProcessTrusted() }
    func ask() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    override func start() {
        watch = WorkspaceWatch(NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification) { [weak self] _ in
            self?.read()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.read() }  // many apps add their icon late
        }
        read()
    }
    override func stop() {
        watch = nil
        icons = []
    }
    /// Apps also add, remove and change icons without telling anyone. Someone who looks at the bar should see the truth.
    func look() {
        if Date().timeIntervalSince(last) > 2 { read() }
        copyFromScreen()
    }

    private func read() {
        guard running else { return }
        guard allowed else {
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
    private func show(_ found: [MenuBarIcon]) {
        guard running else { return }
        icons = found.map { icon in
            var icon = icon
            icon.picture = MenuBarArt.picture(of: icon) ?? icon.picture
            return icon
        }
        changed()
    }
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
        return bar.children.enumerated().compactMap { index, item in
            let middle = item.middle
            guard middle > 0 || item.size.width > 0 else { return nil }  // hidden by its app
            let title = item.text("AXTitle") ?? ""
            let said = [item.text("AXHelp"), item.text("AXDescription")].compactMap { $0 }.first { !$0.isEmpty }
            var icon = MenuBarIcon(
                id: "\(bundle)#\(index)", name: name, bundle: bundle, pid: app.processIdentifier, index: index, element: item,
                hint: said.map { $0.contains(name) ? $0 : "\(name): \($0)" } ?? name)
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

    /// While macOS shows its own menu bar, every icon there is the real thing, in the state it has right now. Keeps a copy of each.
    private func copyFromScreen() {
        guard !icons.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        let icons = icons
        queue.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            let first = MenuBarArt.windows()
            guard !first.isEmpty else { return }
            Thread.sleep(forTimeInterval: 0.25)
            guard MenuBarArt.windows() == first else { return }  // still sliding in or out
            let new = icons.filter { icon in
                MenuBarArt.window(of: icon, middle: icon.element.middle, among: first, alone: icons.filter { $0.bundle == icon.bundle }.count == 1).map {
                    MenuBarArt.keep($0, for: icon)
                } ?? false
            }
            if !new.isEmpty { DispatchQueue.main.async { if let self { self.show(self.icons) } } }
        }
    }
}
