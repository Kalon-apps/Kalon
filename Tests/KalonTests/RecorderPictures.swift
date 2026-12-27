import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// `KALON_PICTURES=FOLDER` saves the button, its menu and its settings there, light and dark. No window is shown.
@MainActor @Suite(.serialized) struct RecorderPictures {
    @Test func theButtonTheMenuAndTheSettings() throws {
        guard let out = ProcessInfo.processInfo.environment["KALON_PICTURES"].map(URL.init(fileURLWithPath:)) else { return }
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        let ext = try #require(Extension(Project.store.appendingPathComponent("extensions/recorder")))
        func save(_ view: NSView, _ name: String, on ground: NSColor) throws {
            view.layoutSubtreeIfNeeded()
            let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            ground.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: map)
            try map.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
        }
        let rows: [(String, String)] = [
            ("rest", #"{"icon":"record.circle","panel":[]}"#),
            ("recording", #"{"icon":"record.circle.fill","color":"error","text":"1:05"}"#),
        ]
        // What the extension itself says.
        func panel(_ told: String) throws -> [[String: Any]] { try #require(try ScreenCapture.shown([("recording", told)]).last).panel }
        let microphone = #""microphone":"MacBook Pro Microphone""#
        let menus = [
            ("rest", try panel("{\"phase\":\"idle\",\(microphone)}")),
            ("done", try panel("{\"phase\":\"idle\",\(microphone),\"file\":\"Recording 2026-12-25 at 02.40.11.mov\"}")),
            ("refused", try panel("{\"phase\":\"idle\",\(microphone),\"problem\":\"Allow Kalon to use the microphone in System Settings.\",\"fix\":\"microphone.access\"}")),
            ("recording", try panel(#"{"phase":"recording","seconds":65,"what":"screen"}"#)),
        ]
        for mode in ["light", "dark"] {
            let home = Home()
            home.write("name = \"x\"\n", to: "unused")
            try FileManager.default.createDirectory(at: home.folder.appendingPathComponent("extensions"), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: ext.dir, to: home.folder.appendingPathComponent("extensions/recorder"))
            home.write("[theme]\nmode = \"\(mode)\"\n[bar]\nright = [\"recorder\"]\n")
            let config = try Config(file: SettingsFile(home.file))
            Skin.use(config)
            let theme = Theme(config: config, dark: mode == "dark")
            let ground = try #require(theme.roles["surface"])
            for (name, feed) in rows {
                FeedSource.shared.accept(Feed(Data(feed.utf8)), for: "recorder")
                let widget = ContentWidget(
                    Style(name: "recorder", look: Look(config: config, theme: theme, vertical: false, thickness: 32)), ExtensionKind.self)
                widget.refresh()
                widget.frame = NSRect(x: 0, y: 0, width: max(widget.length, 40), height: 32)
                try save(widget, "button-\(name)-\(mode)", on: ground)
                FeedSource.shared.forget("recorder")
            }
            for (name, panel) in menus {
                FeedModel.shared.load(try #require(JSON.data(panel)), trusted: false)
                let view = NSHostingView(
                    rootView: FeedPanel.Details(widget: "recorder").padding(12).frame(width: 300).font(face(13)).foregroundStyle(ink("on_surface")))
                view.frame = NSRect(origin: .zero, size: view.fittingSize)
                try save(view, "menu-\(name)-\(mode)", on: ground)
            }
            let model = SettingsModel(file: home.file)
            let here = try #require(Extension.installed("recorder", home.folder))
            let groups = model.groups(here.settings, .widget("recorder"))
            for (name, open) in [("settings", false), ("settings-more", true)] {
                if open { groups.forEach { model.fold($0, more: true) } }
                let view = NSHostingView(
                    rootView: VStack(alignment: .leading) { SettingGroups(m: model, groups: groups, title: "Options") }.padding(16).frame(width: 620)
                        .font(face(13)).foregroundStyle(ink("on_surface")))
                view.frame = NSRect(origin: .zero, size: view.fittingSize)
                try save(view, "\(name)-\(mode)", on: ground)
            }
        }
    }
}
