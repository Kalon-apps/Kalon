import AppKit
import ApplicationServices

/// One icon another app put in the macOS menu bar.
struct MenuBarIcon: Identifiable {
    let id: String, name: String, bundle: String, pid: pid_t, index: Int, element: AXUIElement
    var picture: NSImage?
}

/// The menu bar icons of all running apps, read again when an app starts or quits.
final class MenuBarIconsSource: Source {
    static let shared = MenuBarIconsSource()
    @Published private(set) var icons: [MenuBarIcon] = []
    private var watch: WorkspaceWatch?, copied: [String: NSImage] = [:]
    private let queue = DispatchQueue(label: "menu bar icons", qos: .utility)

    /// Reading other apps' menu bar items needs the Accessibility permission.
    var allowed: Bool { AXIsProcessTrusted() }
    func ask() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    override func start() {
        watch = WorkspaceWatch(NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification) { [weak self] _ in
            self?.read()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.read() }         // many apps add their icon late
        }
        read()
    }
    override func stop() { watch = nil; icons = [] }

    private func read() {
        guard running else { return }
        guard allowed else { changed(); return }
        let own = Set(["com.apple.controlcenter", Bundle.main.bundleIdentifier ?? ""])
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map { !own.contains($0) } ?? false }
        queue.async { [weak self] in
            let found = apps.flatMap(Self.icons(of:)).sorted { $0.x < $1.x }.map(\.icon)
            let missing = MenuBarArt.missing(found, among: apps)
            DispatchQueue.main.async {
                self?.show(found)
                if !missing.isEmpty { MenuBarArt.draw(missing) { self?.show(found) } }
            }
        }
    }
    private func show(_ found: [MenuBarIcon]) {
        guard running else { return }
        icons = found.map { icon in var icon = icon; icon.picture = MenuBarArt.saved(icon.bundle) ?? copied[icon.id]; return icon }
        changed()
    }
    private static func icons(of app: NSRunningApplication) -> [(x: CGFloat, icon: MenuBarIcon)] {
        let element = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(element, 0.25)
        guard let bundle = app.bundleIdentifier, let bar = element.child("AXExtrasMenuBar") else { return [] }
        return bar.children.enumerated().map { index, item in
            var icon = MenuBarIcon(id: "\(bundle)#\(index)", name: app.localizedName ?? "", bundle: bundle, pid: app.processIdentifier, index: index, element: item)
            if let title = item.text("AXTitle"), !title.isEmpty { icon.picture = NSImage(systemSymbolName: title, accessibilityDescription: nil) }     // the icon is a system symbol
            return (item.middle, icon)
        }
    }

    /// Some apps carry no picture dbar can read. Copies theirs from the macOS menu bar while it is on screen and holding still.
    func copyFromScreen() {
        let without = icons.filter { $0.picture == nil }
        guard !without.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        queue.async { [weak self] in
            let first = MenuBarArt.windows(); guard !first.isEmpty else { return }
            Thread.sleep(forTimeInterval: 0.25); guard MenuBarArt.windows() == first else { return }
            var got: [String: NSImage] = [:]
            for icon in without {
                let x = icon.element.middle
                if let window = first.first(where: { abs($0.value.midX - x) < 3 }) { got[icon.id] = MenuBarArt.copy(window.key, width: window.value.width) }
            }
            DispatchQueue.main.async { if let self, !got.isEmpty { self.copied.merge(got) { $1 }; self.show(self.icons) } }
        }
    }
}
