import AppKit
import Testing

@testable import dbar

/// The whole picker in a window nobody sees, with the bar as it would be above it.
/// `DBAR_PICTURES=FOLDER` saves what it looks like there, with the settings in FOLDER/dbar.toml.
@MainActor @Suite(.serialized) struct TheLookOfThePicker {
    private nonisolated static let folder = ProcessInfo.processInfo.environment["DBAR_PICTURES"].map { URL(fileURLWithPath: $0) }
    private let home = Home("")
    init() {
        #expect(Project.ready)
        Rehearsal.unseen = true
    }
    private func paint(_ color: NSColor, _ name: String) throws {
        let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) {
            color.setFill()
            $0.fill()
            return true
        }
        let bits = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let picture = try #require(bits.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: home.folder.appendingPathComponent("all"), withIntermediateDirectories: true)
        try picture.write(to: home.folder.appendingPathComponent("all/" + name))
    }
    private struct Shown { let stage: PickerStage, model: PickerModel, window: NSWindow, previewed: () -> [Data] }
    private func open(_ config: Config, on size: CGSize, bar: CGRect, start: String?) -> Shown {
        Skin.use(config)
        let folder = Wallpapers(config).folder(isDark: Skin.theme.dark)
        let choice = WallpaperChoice(Wallpapers.pictures(in: folder), favorites: config.favorites("wallpaper"), now: start.map(folder.appendingPathComponent))
        let model = PickerModel(choice, folder: folder, apply: { _ in Issue.record("nothing is taken here") }, star: { _ in })
        let room = PickerStage.room(on: CGRect(origin: .zero, size: size), notch: 0, bar: bar, edge: config.str("bar", "position"))
        let stage = PickerStage(model, config, screen: size, room: room, scale: 2)
        var said: [Data] = []
        stage.previewed = { said.append($0) }
        let window = NSWindow(
            contentRect: CGRect(x: -9000, y: -9000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = stage
        window.orderFrontRegardless()
        return Shown(stage: stage, model: model, window: window, previewed: { said })
    }
    private func picture(_ view: NSView, scale: CGFloat = 2) throws -> CGImage {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let size = view.bounds.size
        let context = try #require(
            CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        if view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        try #require(view.layer).render(in: context)
        return try #require(context.makeImage())
    }

    @Test func thePictureFillsTheScreenAndItsColoursAreTold() async throws {
        try paint(.systemRed, "a.png")
        try paint(.systemBlue, "b.png")
        let config = try home.config("[theme]\nmode = \"dark\"\n[wallpaper]\nfolder = \"\(home.folder.path)/all\"")
        let shown = open(config, on: CGSize(width: 1200, height: 800), bar: .zero, start: "a.png")
        defer { shown.window.close() }
        #expect(await wait(20) { shown.previewed().count == 1 })
        shown.model.obey(.step(1))
        #expect(await wait(20) { shown.previewed().count == 2 })
        let blue = Theme(config: config, data: shown.previewed()[1], worn: true)
        try? await Task.sleep(for: .milliseconds(400))
        let image = NSBitmapImageRep(cgImage: try picture(shown.stage, scale: 1))
        let top = try #require(image.colorAt(x: 600, y: 40)?.usingColorSpace(.sRGB))
        #expect(top.blueComponent > 0.8 && top.redComponent < 0.5, "\(top)")
        let (box, surface) = try (#require(image.colorAt(x: 600, y: 770)?.usingColorSpace(.sRGB)), blue.color("surface"))
        #expect(abs(box.blueComponent - surface.blueComponent) < 0.08 && box.blueComponent > box.redComponent, "the controls wear them too: \(box)")
    }
    @Test func withAFixedPaletteNothingIsTold() async throws {
        try paint(.systemRed, "a.png")
        let config = try home.config("[theme]\nsource = \"nord\"\n[wallpaper]\nfolder = \"\(home.folder.path)/all\"")
        let shown = open(config, on: CGSize(width: 1200, height: 800), bar: .zero, start: nil)
        defer { shown.window.close() }
        try? await Task.sleep(for: .milliseconds(500))
        #expect(shown.previewed().isEmpty)
    }
    @Test func itIsGoneWhenItCloses() async throws {
        try paint(.systemRed, "a.png")
        weak var stage: PickerStage?
        weak var model: PickerModel?
        try autoreleasepool {
            let config = try home.config("[wallpaper]\nfolder = \"\(home.folder.path)/all\"")
            let shown = open(config, on: CGSize(width: 1200, height: 800), bar: .zero, start: nil)
            (stage, model) = (shown.stage, shown.model)
            shown.stage.leave {}
            shown.window.contentView = nil
            shown.window.close()
        }
        #expect(await wait(20) { stage == nil && model == nil })
    }

    /// The strip shows a star at once, though the order stays.
    @Test func aStarShowsInTheStrip() async throws {
        try paint(.systemRed, "a.png")
        let config = try home.config("[wallpaper]\nfolder = \"\(home.folder.path)/all\"")
        let shown = open(config, on: CGSize(width: 1200, height: 800), bar: .zero, start: nil)
        defer { shown.window.close() }
        func all(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(all) }
        let places = { all(shown.stage.layer!).filter { $0.bounds.size == CGSize(width: 20, height: 20) } }
        #expect(await wait(20) { places().count == 1 }, "macOS puts the layers of the views together a moment later")
        #expect(places().first?.contents == nil)
        shown.model.obey(.star)
        #expect(places().first?.contents != nil)
        shown.model.obey(.star)
        #expect(places().first?.contents == nil)
    }

    // MARK: to look at
    @Test(.enabled(if: folder != nil)) func save() async throws {
        let folder = Self.folder!
        let text = try String(contentsOf: folder.appendingPathComponent("dbar.toml"), encoding: .utf8)
        let jobs = ProcessInfo.processInfo.environment["DBAR_SHOW"] ?? "dark a_close_up_of_leaves.jpg top"
        for job in jobs.components(separatedBy: ";") {
            let words = job.split(separator: " ").map(String.init)
            var user = try Toml.parse(text)
            user = (["theme": ["mode": words[0]], "bar": ["position": words[2]]] as Table).merged(over: user)
            let config = Config(user: user, dir: folder)
            let screen = try #require(NSScreen.screens.first)
            WorkspaceSource.shared.turn(on: true)
            _ = await wait(3) { !WorkspaceSource.shared.list.isEmpty }
            WorkspaceSource.shared.turn(on: false)
            Skin.use(config)
            let first = Bar(screen: screen, config: config, theme: Skin.theme, problem: nil)
            let frame = first.panel.frame
            first.remove()
            let shown = open(config, on: screen.frame.size, bar: frame, start: words[1])
            defer { shown.window.close() }
            if words.count > 3 { shown.model.obey(.step(Int(words[3]) ?? 0)) }
            _ = await wait(20) { !shown.previewed().isEmpty || !ThemeJob.makesOwn(config) }
            try? await Task.sleep(for: .milliseconds(1200))
            let whole = try picture(shown.stage)
            let bar = Bar(screen: screen, config: config, theme: Skin.theme, problem: nil)
            defer { bar.remove() }
            bar.layoutSubtreeIfNeeded()
            let above = try #require(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
            bar.cacheDisplay(in: bar.bounds, to: above)
            let all = NSImage(size: screen.frame.size, flipped: false) { box in
                NSImage(cgImage: whole, size: box.size).draw(in: box)
                above.draw(in: frame)
                return true
            }
            let bits = try #require(all.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try #require(bits.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(words.joined(separator: "-") + ".png"))
        }
    }
}
