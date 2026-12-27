import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// `KALON_PICTURES=FOLDER` saves the button, the panel in every state and the settings of Screen Capture there, light and dark.
/// No window is shown, and the screenshots in it are drawn here.
@MainActor @Suite(.serialized) struct RecorderPictures {
    private static let folder = ProcessInfo.processInfo.environment["KALON_PICTURES"].map { URL(fileURLWithPath: $0) }
    private static let microphone = #""microphone":"MacBook Pro Microphone""#
    private static let shot = #""shot":{"file":"Screenshot 2026-12-27 at 18.03.12.png","copied":true,"picture":"last-shot.png"}"#
    private static let film = #""file":"Recording 2026-12-27 at 18.10.40.mov","picture":"last-film.png""#
    private static let denied = #""problem":"Allow Kalon to record the screen in System Settings, Privacy & Security.""#
    /// A name, the tab in front and what the bar says.
    private static let states: [(name: String, tab: String, told: String)] = [
        ("screenshot", "shot", "{\"phase\":\"idle\",\(microphone)}"),
        ("screenshot-last", "shot", "{\"phase\":\"idle\",\"kind\":\"shot\",\(microphone),\(shot)}"),
        ("screenshot-tall", "shot", "{\"phase\":\"idle\",\"kind\":\"shot\",\"shot\":{\"copied\":true,\"picture\":\"tall.png\"}}"),
        ("screenshot-problem", "shot", "{\"phase\":\"idle\",\"kind\":\"shot\",\(denied),\"fix\":\"screen_recording.access\"}"),
        ("screenshot-countdown", "shot", #"{"phase":"starting","kind":"shot","count":5}"#),
        ("record", "film", "{\"phase\":\"idle\",\(microphone)}"),
        ("record-last", "film", "{\"phase\":\"idle\",\"kind\":\"film\",\(microphone),\(film)}"),
        ("recording", "film", #"{"phase":"recording","kind":"film","seconds":65,"what":"screen"}"#),
    ]

    @Test func everyState() throws {
        guard let out = Self.folder else { return }
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        let ext = try #require(Extension(Project.store.appendingPathComponent("extensions/recorder")))
        #expect(Project.ready && !ext.data.path.hasPrefix(HomeFolder.real + "/Library"))  // never the person's own
        try FileManager.default.createDirectory(at: ext.data, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ext.data) }
        for (name, size) in [("last-shot.png", NSSize(width: 560, height: 350)), ("last-film.png", NSSize(width: 560, height: 350)), ("tall.png", NSSize(width: 220, height: 460))] {
            try Self.madeUp(size, evening: name == "last-film.png").write(to: ext.data.appendingPathComponent(name))
        }
        for mode in ["light", "dark"] {
            let home = Home()
            home.write("", to: "extensions/unused")
            try FileManager.default.copyItem(at: ext.dir, to: home.folder.appendingPathComponent("extensions/recorder"))
            home.write("[theme]\nmode = \"\(mode)\"\n[bar]\nright = [\"recorder\"]\n")
            let config = try Config(file: SettingsFile(home.file))
            Skin.use(config)
            let theme = Theme(config: config, dark: mode == "dark")
            let ground = try #require(theme.roles["surface"])
            var all: [(button: NSImage, panel: NSImage)] = []
            for state in Self.states {
                let feed = try ScreenCapture.tab(state.tab, state.told)
                FeedSource.shared.accept(feed, for: "recorder")
                defer { FeedSource.shared.forget("recorder") }
                let button = ContentWidget(Style(name: "recorder", look: Look(config: config, theme: theme, vertical: false, thickness: 32)), ExtensionKind.self)
                button.refresh()
                button.frame = NSRect(x: 0, y: 0, width: max(button.length, 40), height: 32)
                FeedModel.shared.load(try #require(JSON.data(feed.panel)), trusted: false)
                let panel = FeedPanel.Details(widget: "recorder").padding(12).frame(width: 324).font(face(13)).foregroundStyle(ink("on_surface"))
                all.append((Self.picture(button, on: ground), Self.picture(panel, on: ground)))
                try Self.save(all.last!.panel, out, "\(state.name)-\(mode)")
            }
            try Self.save(Self.sheet(all, dark: mode == "dark"), out, "screen-capture-panel-\(mode)")

            let model = SettingsModel(file: home.file)
            func page() -> NSImage {
                Self.picture(
                    VStack(alignment: .leading, spacing: 16) { WidgetPage(m: model, pick: "widget.recorder") }.padding(20).frame(width: 660).font(.system(size: 13))
                        .foregroundStyle(ink("on_surface")), on: ground)
            }
            try Self.save(page(), out, "screen-capture-settings-\(mode)")
            for group in model.groups(model.ownSettings("recorder"), .widget("recorder")) {
                model.fold(group, open: true)
                model.fold(group, more: true)
            }
            try Self.save(page(), out, "screen-capture-settings-open-\(mode)")
        }
    }

    // MARK: drawing
    private static func picture(_ view: some View, on ground: NSColor) -> NSImage {
        let view = NSHostingView(rootView: view)
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        return picture(view as NSView, on: ground)
    }
    private static func picture(_ view: NSView, on ground: NSColor) -> NSImage {
        view.layoutSubtreeIfNeeded()
        return draw(view.bounds.size) { map in
            ground.setFill()
            view.bounds.fill()
            view.cacheDisplay(in: view.bounds, to: map)
        }
    }
    /// With two dots for each point.
    private static func draw(_ size: NSSize, _ draw: (NSBitmapImageRep) -> Void) -> NSImage {
        let map = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        map.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
        draw(map)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(map)
        return image
    }
    private static func save(_ image: NSImage, _ folder: URL, _ name: String) throws {
        let map = try #require(image.representations.first as? NSBitmapImageRep)
        try #require(map.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }
    /// All states beside each other, four in a row, each under its button in the bar.
    private static func sheet(_ all: [(button: NSImage, panel: NSImage)], dark: Bool) -> NSImage {
        let rows = stride(from: 0, to: all.count, by: 4).map { Array(all[$0..<min($0 + 4, all.count)]) }
        let heights = rows.map { ($0.map(\.panel.size.height).max() ?? 0) + 32 + 10 + 28 }
        return draw(NSSize(width: 28 + 4 * 352, height: heights.reduce(28, +))) { map in
            NSColor(white: dark ? 0.32 : 0.78, alpha: 1).setFill()
            NSRect(origin: .zero, size: map.size).fill()
            var top = map.size.height - 28
            for (row, height) in zip(rows, heights) {
                for (place, state) in row.enumerated() {
                    let x = 28 + CGFloat(place) * 352
                    for (image, y) in [(state.button, top - 32), (state.panel, top - 42 - state.panel.size.height)] {
                        let frame = NSRect(origin: NSPoint(x: x, y: y), size: image.size)
                        NSGraphicsContext.saveGraphicsState()
                        NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).addClip()
                        image.draw(in: frame)
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
                top -= height
            }
        }
    }
    /// A screen that never was: hills under a sky, and a window with a few lines.
    private static func madeUp(_ size: NSSize, evening: Bool) throws -> Data {
        let image = draw(NSSize(width: size.width / 2, height: size.height / 2)) { map in
            let (w, h) = (map.size.width, map.size.height)
            let sky: [NSColor] = evening ? [.init(red: 0.98, green: 0.62, blue: 0.4, alpha: 1), .init(red: 0.32, green: 0.24, blue: 0.5, alpha: 1)]
                : [.init(red: 0.78, green: 0.9, blue: 0.96, alpha: 1), .init(red: 0.3, green: 0.55, blue: 0.8, alpha: 1)]
            NSGradient(colors: sky)?.draw(in: NSRect(origin: .zero, size: map.size), angle: 90)
            for (step, green) in [0.5, 0.38, 0.26].enumerated() {
                let hill = NSBezierPath(), base = h * (0.42 - 0.12 * CGFloat(step))
                hill.move(to: .zero)
                for x in stride(from: 0, through: w, by: 2) { hill.line(to: NSPoint(x: x, y: base + sin(x / w * 6 + CGFloat(step) * 2) * h * 0.06)) }
                hill.line(to: NSPoint(x: w, y: 0))
                NSColor(red: evening ? green * 0.8 : 0.15, green: evening ? green * 0.5 : green + 0.1, blue: evening ? green * 0.9 : 0.35, alpha: 1).setFill()
                hill.fill()
            }
            let window = NSRect(x: w * 0.2, y: h * 0.25, width: w * 0.6, height: h * 0.55)
            NSColor(white: 0.98, alpha: 1).setFill()
            NSBezierPath(roundedRect: window, xRadius: 5, yRadius: 5).fill()
            for (place, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: window.minX + 6 + CGFloat(place) * 7, y: window.maxY - 10, width: 4, height: 4)).fill()
            }
            NSColor(white: 0.75, alpha: 1).setFill()
            for (line, share) in [0.7, 0.85, 0.55, 0.8].enumerated() {
                NSRect(x: window.minX + 8, y: window.maxY - 22 - CGFloat(line) * 9, width: (window.width - 16) * share, height: 3).fill()
            }
        }
        return try #require((image.representations.first as? NSBitmapImageRep)?.representation(using: .png, properties: [:]))
    }
}
