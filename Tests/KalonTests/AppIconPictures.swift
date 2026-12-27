import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// `KALON_ICON_PICTURES=FOLDER` saves a bar with made-up icons in each choice of colours, light and dark, and its settings. No window is shown.
@MainActor @Suite(.serialized) struct AppIconPictures {
    private func save(_ view: NSView, _ name: String, on ground: NSColor, scale: Int = 1) throws {
        guard let out = ProcessInfo.processInfo.environment["KALON_ICON_PICTURES"].map(URL.init(fileURLWithPath:)) else { return }
        view.layoutSubtreeIfNeeded()
        let map = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * scale, pixelsHigh: Int(view.bounds.height) * scale, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        map.size = view.bounds.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
        ground.setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: map)
        try map.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    @Test func theBarAndTheSettings() throws {
        guard ProcessInfo.processInfo.environment["KALON_ICON_PICTURES"] != nil else { return }
        #expect(Project.ready)
        Rehearsal.unseen = true
        let (before, folder, source) = (Skin.config, MenuBarArt.folder, MenuBarIconsSource.shared)
        MenuBarArt.folder = FileManager.default.temporaryDirectory.appendingPathComponent("kalon-icons-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: MenuBarArt.folder)
            MenuBarArt.folder = folder
            source.take([])
            if let before { Skin.use(before) }
        }
        let drawn = [
            ("Chat with a status", Drawn.available, 11), ("Calls", Drawn.busy, 12), ("Notes", Drawn.plane, 13), ("Violet", Drawn.violet, 14),
            ("Messenger", Drawn.plane, 15), ("Mail", Drawn.plane, 16),
        ]
        let icons = drawn.map { MadeUp.icon($0.0, pid: pid_t($0.2), middle: CGFloat($0.2)) }
        for (icon, one) in zip(icons, drawn) { #expect(MenuBarArt.keep(one.1, for: icon)) }
        source.apps.allowed = { true }
        source.tell([15: .number(23), 16: .dot, 14: .number(140)])
        for mode in ["dark", "light"] {
            for colors in ["one color", "status", "macOS"] {
                for fresh in [true, false] where fresh || colors != "one color" {
                    let config = Config(
                        user: try Toml.parse("[theme]\nmode = \"\(mode)\"\n[widget.tray]\nicon_colors = \"\(colors)\""), dir: URL(fileURLWithPath: "/nowhere"))
                    let theme = Theme(config: config, dark: mode == "dark")
                    source.take(icons.map { icon in
                        var icon = icon
                        icon.started = fresh ? nil : .distantFuture  // a picture from before the app started
                        return icon
                    })
                    let widget = MenuBarIconsWidget(
                        Style(name: "tray", look: Look(config: config, theme: theme, vertical: false, thickness: 32)), MenuBarIconsKind.self)
                    widget.refresh()
                    widget.frame = NSRect(x: 0, y: 0, width: widget.length + 10, height: 32)
                    try save(
                        widget, "bar-\(mode)-\(colors.replacingOccurrences(of: " ", with: "-"))\(fresh ? "" : "-but-the-status-is-too-old")",
                        on: try #require(theme.roles["surface"]), scale: 4)
                }
            }
            let home = Home("[theme]\nmode = \"\(mode)\"\n[bar]\nright = [\"tray\"]\n")
            let model = SettingsModel(file: home.file)
            Skin.use(model.config)
            let groups = model.groups(model.ownSettings("tray"), .widget("tray"))
            let view = NSHostingView(
                rootView: VStack(alignment: .leading) { SettingGroups(m: model, groups: groups, title: "Options") }.padding(16).frame(width: 640)
                    .font(face(13)).foregroundStyle(ink("on_surface")))
            view.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            try save(view, "settings-of-app-icons-\(mode)", on: try #require(Theme(config: model.config, dark: mode == "dark").roles["surface"]), scale: 2)
        }
    }
}
