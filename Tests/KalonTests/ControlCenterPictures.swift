import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// `KALON_PICTURES=FOLDER` saves the control center with the buttons of extensions there, light and dark: its first page, their pages, the bar
/// while something is a guest in it, and the switches in Settings. No window is shown, and the screenshots in it are drawn here.
@MainActor @Suite(.serialized) struct ControlCenterPictures {
    private static let folder = ProcessInfo.processInfo.environment["KALON_PICTURES"].map { URL(fileURLWithPath: $0) }
    /// Nothing of this Mac's own: no network, no song, no town.
    private static let settings = """
        [bar]
        left = ["workspaces"]
        center = []
        right = ["volume", "control", "clock"]
        [control]
        cards = ["me", "shortcuts", "levels"]
        shortcuts = ["dark_mode", "awake", "recorder", "timer", "todo", "lock"]
        """

    @Test func everyState() async throws {
        guard let out = Self.folder else { return }
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        let store = Project.store.appendingPathComponent("extensions")
        let recorder = try #require(Extension(store.appendingPathComponent("recorder")))
        #expect(Project.ready && !recorder.data.path.hasPrefix(HomeFolder.real + "/Library"))  // never the person's own
        try FileManager.default.createDirectory(at: recorder.data, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: recorder.data) }
        try RecorderPictures.madeUp(NSSize(width: 560, height: 350), evening: false).write(to: recorder.data.appendingPathComponent("last-shot.png"))
        let shots = #"{"phase":"idle","kind":"shot","shot":{"file":"Screenshot 2026-12-27 at 18.03.12.png","copied":true,"picture":"last-shot.png"}}"#
        let resting = try ScreenCapture.tab("shot", shots)
        let recording = try ScreenCapture.tab("film", #"{"phase":"recording","kind":"film","seconds":65,"what":"screen"}"#)
        let timer = Feed(
            Data(
                #"{"icon":"timer","text":"18:42","color":"primary","active":true,"running":true,"panel":[{"type":"text","text":"Focus","detail":"Round 2 of 4","strong":true},{"type":"text","text":"18:42","size":"big","strong":true,"align":"center"},{"type":"progress","text":"","detail":"","value":0.25},{"type":"buttons","items":[{"text":"Pause","icon":"pause.fill","action":"send.toggle"},{"text":"Skip","icon":"forward.end.fill","action":"send.skip"},{"text":"Stop","icon":"stop.fill","action":"send.stop"}]}]}"#
                    .utf8))

        for mode in ["light", "dark"] {
            let home = Home()
            home.write("", to: "extensions/unused")
            for id in ["recorder", "timer", "todo"] {
                try FileManager.default.copyItem(at: store.appendingPathComponent(id), to: home.folder.appendingPathComponent("extensions/\(id)"))
            }
            let start = "[theme]\nmode = \"\(mode)\"\n"
            func use(_ more: String = "") throws -> Config {
                home.write(start + Self.settings + "\n" + more)
                let config = try Config(file: SettingsFile(home.file))
                #expect(config.problems.isEmpty)
                Skin.use(config)
                return config
            }
            func center(_ page: String, _ name: String) async throws {
                let request = PanelRequest(kind: page, anchor: .zero, bar: .zero, edge: "top")
                let ground = try #require(Theme(config: Skin.config, dark: mode == "dark").roles["surface"])
                let view = ControlPanel.view(request).padding(16).font(face(13)).foregroundStyle(ink("on_surface"))
                try RecorderPictures.save(await Self.settled(view, on: ground, dark: mode == "dark"), out, "control-center-\(name)-\(mode)")
            }
            var config = try use()
            for (id, feed) in [("recorder", resting), ("timer", Feed(icon: "pause.circle")), ("todo", Feed(text: "3", icon: "checklist"))] {
                ControlExtension.load(ExtensionNews(id, feed))
            }
            try await center("control", "buttons")
            try await center("control.extension.recorder", "page")
            ControlExtension.load(ExtensionNews("recorder", recording))
            ControlExtension.load(ExtensionNews("timer", timer))
            try await center("control", "busy")
            config = try use("labels = false\nsidebar = \"none\"\n")
            try await center("control", "icons-only")
            try await center("control.extension.timer", "page-without-column")

            config = try use("small = [\"awake\", \"lock\", \"todo\"]\n")
            for (id, feed) in [("recorder", resting), ("timer", Feed(icon: "pause.circle"))] { ControlExtension.load(ExtensionNews(id, feed)) }
            try await center("control", "two-sizes")
            try await center("control.edit", "edit")
            home.write(start + "[control]\nshortcuts = []\n")
            Skin.use(try Config(file: SettingsFile(home.file)))
            try await center("control.edit", "edit-empty")

            // The bar with a recording and a countdown as guests.
            config = try use().hosting(["recorder", "timer"])
            for (id, feed) in [("recorder", recording), ("timer", timer)] { FeedSource.shared.accept(feed, for: id) }
            defer { for id in ["recorder", "timer"] { FeedSource.shared.forget(id) } }
            Rehearsal.unseen = true
            var none: [Bar] = []
            let bars = Bar.all(config, Theme(config: config, dark: mode == "dark"), problem: nil, on: Array(NSScreen.screens.prefix(1)), after: &none)
            defer { bars.forEach { $0.remove() } }
            if let bar = bars.first {
                bar.widgets.forEach { $0.refresh() }
                bar.needsLayout = true
                try await Task.sleep(for: .milliseconds(400))
                let whole = RecorderPictures.picture(bar as NSView, on: try #require(Theme(config: config, dark: mode == "dark").roles["surface"]))
                let right = RecorderPictures.draw(NSSize(width: 420, height: whole.size.height)) { map in
                    whole.draw(in: NSRect(x: map.size.width - whole.size.width, y: 0, width: whole.size.width, height: whole.size.height))
                }
                try RecorderPictures.save(right, out, "control-center-bar-\(mode)")
            }

            let model = SettingsModel(file: home.folder.real.appendingPathComponent("kalon.toml"))
            let ground = try #require(Theme(config: config, dark: mode == "dark").roles["surface"])
            func page(_ view: some View, _ name: String) async throws {
                let whole = VStack(alignment: .leading, spacing: 16) { view }.padding(20).frame(width: 700).font(.system(size: 13)).foregroundStyle(ink("on_surface"))
                try RecorderPictures.save(await Self.settled(whole, on: ground, dark: mode == "dark"), out, "control-center-\(name)-\(mode)")
            }
            model.addOn = "bar.recorder"
            try await page(ExtensionsPage(m: model), "settings-switches")
            model.addOn = "bar.timer"
            try await page(ExtensionsPage(m: model), "settings-pomodoro")
            model.addOn = nil
            try await page(ExtensionsPage(m: model), "settings-list")
            try await page(ControlCenterPage(m: model), "settings-page")
        }
    }

    /// As it is once everything has come in. The window it needs for that is never in front of anybody.
    static func settled(_ view: some View, on ground: NSColor, dark: Bool) async -> NSImage {
        let view = NSHostingView(rootView: view)
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        window.isReleasedWhenClosed = false
        view.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(600))
        view.setFrameSize(view.fittingSize)
        return RecorderPictures.picture(view as NSView, on: ground)
    }
}
