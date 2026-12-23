import AppKit
import ApplicationServices

/// Voice Isolation, Wide Spectrum and the camera effects of each app that uses the microphone or camera.
///
/// Apple gives other apps no way to set them. Its own panel lists them, though, and that panel can be read and pressed.
final class VoiceModes: ObservableObject {
    static let shared = VoiceModes()
    struct Choice: Identifiable {
        let name: String, on: Bool
        var id: String { name }
    }
    struct Section: Identifiable {
        let title: String, choices: [Choice]
        var id: String { title }
    }
    struct App: Identifiable {
        let name: String, sections: [Section]
        var id: String { name }
    }

    @Published private(set) var apps: [App] = []
    @Published private(set) var busy = false
    private var seen = ""

    /// Reads once for each set of apps, so Apple's panel shows for a moment only when something is new.
    func refresh() {
        let now = PrivacySource.shared
        let users = (now.listening + (now.camera ? ["camera"] : [])).joined(separator: "\n")
        if users.isEmpty {
            apps = []
            seen = ""
            return
        }
        if users != seen {
            seen = users
            visit(nil)
        }
    }
    func choose(app: String, section: String, choice: String) { visit((app, section, choice)) }

    private typealias Pick = (app: String, section: String, choice: String)
    private func visit(_ pick: Pick?) {
        guard !busy, !Rehearsal.quiet, AXIsProcessTrusted() else {
            seen = ""  // another time, then
            return
        }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = ApplePanel()?.visit(pick) ?? []
            DispatchQueue.main.async {
                self.busy = false
                self.apps = found
            }
        }
    }

    /// Apple's "Audio and Video" menu bar panel, opened, read, pressed and closed again. It waits a lot, so never on the main queue.
    private struct ApplePanel {
        private let root: AXUIElement, item: AXUIElement

        init?() {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else { return nil }
            root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            guard let found = root.child("AXExtrasMenuBar")?.children.first(where: { $0.text("AXIdentifier") == "com.apple.menuextra.audiovideo" }) else {
                return nil
            }
            item = found
        }
        func visit(_ pick: Pick?) -> [App] {
            press(item)
            defer { if !parts.isEmpty { press(item) } }
            guard let first = wait(for: { shownApp != nil }) ? shownApp : nil else { return [] }
            let others = parts.filter { $0.text("AXRole") == "AXButton" && $0.text("AXIdentifier") != "app-name" }.compactMap { $0.text("AXDescription") }
                .filter { !$0.isEmpty && $0 != first }
            return ([first] + others).compactMap { app in
                guard show(app) else { return nil }
                unfoldAll()
                if let pick, pick.app == app,
                    let box = sections.first(where: { $0.title == pick.section })?.boxes.first(where: { $0.text("AXDescription") == pick.choice })
                {
                    press(box)
                    usleep(200_000)
                    _ = wait { shownApp == app }
                }
                return App(
                    name: app,
                    sections: sections.map { section in
                        Section(
                            title: section.title, choices: section.boxes.map { Choice(name: $0.text("AXDescription") ?? "", on: $0.number("AXValue") == 1) })
                    })
            }
        }

        private var parts: [AXUIElement] { root.list("AXWindows").flatMap(\.children).flatMap(\.children) }
        private var shownApp: String? { parts.first { $0.text("AXIdentifier") == "app-name" }?.text("AXDescription").flatMap { $0.isEmpty ? nil : $0 } }
        /// A heading, and the choices below it.
        private var sections: [(title: String, boxes: [AXUIElement])] {
            var found: [(title: String, boxes: [AXUIElement])] = []
            for part in parts {
                switch part.text("AXRole") {
                case "AXStaticText": found.append((part.text("AXValue") ?? "", []))
                case "AXCheckBox":
                    if found.isEmpty { found.append(("", [])) }
                    found[found.count - 1].boxes.append(part)
                default: break
                }
            }
            return found.filter { !$0.boxes.isEmpty }
        }
        private func show(_ app: String) -> Bool {
            if shownApp == app { return true }
            guard let tab = parts.first(where: { $0.text("AXRole") == "AXButton" && $0.text("AXDescription") == app }) else { return false }
            press(tab)
            return wait { shownApp == app }
        }
        private func unfoldAll() {
            for part in parts where part.text("AXRole") == "AXDisclosureTriangle" && part.number("AXValue") == 0 {
                press(part)
                usleep(150_000)
            }
        }
        private func press(_ element: AXUIElement) { AXUIElementPerformAction(element, kAXPressAction as CFString) }
        private func wait(for ready: () -> Bool) -> Bool {
            for _ in 0..<40 {
                if ready() { return true }
                usleep(20_000)
            }
            return ready()
        }
    }
}
