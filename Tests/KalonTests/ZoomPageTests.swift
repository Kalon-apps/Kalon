import AppKit
import SwiftUI
import Testing

@testable import Kalon

@MainActor @Suite struct ThePageOfZoom {
    @Test func itSaysHowInOneSentenceForEachKey() {
        #expect(ZoomPage.howTo(["ctrl+cmd+=", "ctrl+cmd+-", "", "f5"])
            == "Press Ctrl + Cmd + = to make the screen larger around the pointer, and again for the next step. Ctrl + Cmd + - goes back one step.")
        #expect(ZoomPage.howTo(["", "ctrl+cmd+-", "", ""]).hasPrefix("Choose a shortcut"))
    }
    @Test func theyHaveAPageThatIsFound() {
        let model = SettingsModel(file: Home("").file)
        model.open("zoom")
        #expect(model.page == "zoom" && Actions.isNamed("settings.zoom"))
        for word in ["zoom", "magnify", "magnifier"] { #expect(model.find(word).jumps.contains { $0.open == "zoom" }, "\(word)") }
        for word in ["zoom steps", "zoom shortcut", "sharp pixels"] { #expect(model.find(word).found.first?.open == "zoom", "\(word)") }
        let shown = model.groups(SettingsList.of("zoom"), .zoom).flatMap(\.first).map(\.key)
        #expect(shown == ["steps", "animation", "follow", "pixels", "zoom_in", "zoom_out", "reset", "toggle"])
    }
    @Test func aStepOfTheirsIsWrittenToTheFile() {
        let home = Home("")
        let model = SettingsModel(file: home.file)
        model.set(.zoom, "steps", [2.0, 4.0] as [Any])
        model.set(.zoom, "zoom_in", "")
        #expect(model.problem == nil && ZoomSettings(model.config).steps == [2, 4] && Zoom.shortcuts(model.config)[0].keys.isEmpty)
    }
}

/// `KALON_PICTURES=FOLDER` saves the page Zoom of the settings app. No window is shown.
@MainActor @Suite(.serialized) struct ZoomPagePicture {
    @Test func thePage() throws {
        guard let out = ProcessInfo.processInfo.environment["KALON_PICTURES"] else { return }
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        Rehearsal.unseen = true
        let home = Home("[theme]\nmode = \"dark\"\n"), model = SettingsModel(file: home.file)
        Skin.use(model.config)
        model.open("zoom")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 800), styleMask: .borderless, backing: .buffered, defer: false)
        Rehearsal.hide(window)
        window.contentView = NSHostingView(rootView: SettingsWindow(m: model))
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        let view = try #require(window.contentView), picture = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        try picture.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out).appendingPathComponent("zoom.png"))
    }
}
