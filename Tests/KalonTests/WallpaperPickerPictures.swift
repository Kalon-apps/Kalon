import AppKit
import Metal
import Testing

@testable import Kalon

/// The whole picker in a window nobody sees, with real clicks.
/// `KALON_PICTURES=FOLDER` saves what it looks like there, with the settings in FOLDER/kalon.toml.
@MainActor @Suite(.serialized) struct ThePickerItself {
    private nonisolated static let folder = ProcessInfo.processInfo.environment["KALON_PICTURES"].map { URL(fileURLWithPath: $0) }
    private let home = Home("")
    init() {
        #expect(Project.ready)
        Rehearsal.unseen = true
        Motion.pace = 1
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
    @MainActor private final class Shown {
        let stage: PickerStage, model: PickerModel, window: NSWindow
        var tried: [Data?] = [], used: [String] = [], left = 0
        init(_ config: Config, _ size: CGSize, bar: CGRect, start: String?, theme: Theme? = nil) {
            theme.map(Skin.wear) ?? Skin.use(config)
            let folder = Wallpapers(config).folder(isDark: Skin.theme.dark)
            let choice = WallpaperChoice(
                Wallpapers.pictures(in: folder), favorites: config.favorites("wallpaper"), now: start.map(folder.appendingPathComponent))
            var use: (URL) -> Void = { _ in }
            model = PickerModel(
                choice, look: config.str("picker", "look"), folder: folder, .init(apply: { use($0) }, star: { _ in }, look: { _ in }, settings: {}))
            let room = Standing.free(CGRect(origin: .zero, size: size), notch: 0, [Standing(frame: bar, edge: config.str("bar", "position"))])
            stage = PickerStage(model, config, screen: size, room: room, scale: 2)
            window = NSWindow(
                contentRect: CGRect(x: -9000, y: -9000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.contentView = stage
            window.orderFrontRegardless()
            use = { [weak self] in self?.used.append($0.lastPathComponent) }
            stage.tried = { [weak self] in self?.tried.append($0) }
            stage.left = { [weak self] in self?.left += 1 }
        }
        func mouse(_ kind: NSEvent.EventType, _ spot: CGPoint) {
            let event = NSEvent.mouseEvent(
                with: kind, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)!
            switch kind {
            case .leftMouseDown: stage.mouseDown(with: event)
            case .rightMouseDown: stage.rightMouseDown(with: event)
            default: stage.mouseMoved(with: event)
            }
        }
        /// The middle of a tile, on the screen.
        func spot(_ tile: Int) throws -> CGPoint {
            let field = try #require(stage.field)
            let place = field.look.place(tile, chosen: field.chosen, at: field.at)
            return CGPoint(x: place.middle.x + field.layer.frame.minX, y: place.middle.y + field.layer.frame.minY)
        }
        func close() {
            stage.reader.stop()
            window.contentView = nil
            window.close()
        }
    }
    private func open(_ settings: String = "", size: CGSize = CGSize(width: 1200, height: 800), bar: CGRect = .zero, start: String? = nil) throws -> Shown {
        Shown(try home.config("[theme]\nmode = \"dark\"\n[wallpaper]\nfolder = \"\(home.folder.path)/all\"\n" + settings), size, bar: bar, start: start)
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
        // Drawn like this, layers lie in their order and not by their height as on the screen.
        let tiles = (view as? PickerStage)?.field?.layer
        tiles?.sublayers?.sort { $0.zPosition < $1.zPosition }
        try #require(view.layer).render(in: context)
        return try #require(context.makeImage())
    }
    /// The colour at this spot, counted from below as everything in the picker.
    private func color(_ shown: Shown, _ spot: CGPoint) throws -> NSColor {
        let image = NSBitmapImageRep(cgImage: try picture(shown.stage, scale: 1))
        return try #require(image.colorAt(x: Int(spot.x), y: image.pixelsHigh - 1 - Int(spot.y))?.usingColorSpace(.sRGB))
    }
    private func isBlue(_ color: NSColor) -> Bool { color.blueComponent > 0.8 && color.redComponent < 0.3 }
    private func isRed(_ color: NSColor) -> Bool { color.redComponent > 0.8 && color.blueComponent < 0.4 }
    private func twoPictures() throws {
        try paint(NSColor(srgbRed: 1, green: 0.2, blue: 0.2, alpha: 1), "a.png")
        try paint(NSColor(srgbRed: 0.1, green: 0.2, blue: 1, alpha: 1), "b.png")
    }

    // MARK: looking around
    /// No large picture is read and no colours are worked out for it.
    @Test(arguments: PickerLooks.all.map { $0.name }) func movingOverTilesChangesNothingElse(_ look: String) async throws {
        try twoPictures()
        let shown = try open("[picker]\nlook = \"\(look)\"", start: "a.png")
        defer { shown.close() }
        shown.mouse(.mouseMoved, try shown.spot(1))
        #expect(
            shown.stage.field?.look.middleIsChosen == true ? shown.model.choice.index == 0 && shown.stage.field?.pointed == 1 : shown.model.choice.index == 1)
        for order: PickerOrder in [.first, .last, .move(.left), .move(.right)] { shown.model.obey(order) }
        try? await Task.sleep(for: .milliseconds(400))
        #expect(shown.tried.isEmpty && shown.stage.reader.url == nil && shown.used.isEmpty && shown.left == 0)
        #expect(isBlue(try color(shown, try shown.spot(1))), "its small picture is there, at its full light")
    }
    @Test func onlyTilesNearbyExist() async throws {
        try twoPictures()
        for index in 0..<400 {
            try FileManager.default.copyItem(at: home.folder.appendingPathComponent("all/a.png"), to: home.folder.appendingPathComponent("all/c\(index).png"))
        }
        Motion.pace = 0.1
        let shown = try open()
        defer { shown.close() }
        let count = { shown.stage.field?.layer.sublayers?.count ?? 0 }
        #expect(count() > 10 && count() < 60)
        shown.model.obey(.last)
        #expect(await wait(20) { count() < 60 }, "those that left are gone after the movement")
        #expect(shown.stage.field?.tile(at: CGPoint(x: 600, y: 400)).map { $0 > 300 } == true)
    }
    @Test func aStarShowsAtOnce() throws {
        try twoPictures()
        let shown = try open(start: "a.png")
        defer { shown.close() }
        func all(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(all) }
        let stars = { all(shown.stage.layer!).filter { $0.bounds.size == CGSize(width: 22, height: 22) && $0.contents != nil }.count }
        #expect(stars() == 0)
        shown.model.obey(.star)
        #expect(stars() == 1)
        shown.model.obey(.star)
        #expect(stars() == 0)
    }
    @Test func tabLaysTheSamePicturesOutAnew() async throws {
        try twoPictures()
        let shown = try open(start: "b.png")
        defer { shown.close() }
        for name in ["depth", "slices", "wall"] {
            shown.model.obey(.turn)
            #expect(shown.stage.field.map { type(of: $0.look).name } == name && shown.stage.field?.chosen == 1)
        }
    }
    @Test func aClickBesideTheTilesCloses() throws {
        try twoPictures()
        let shown = try open()
        defer { shown.close() }
        shown.mouse(.rightMouseDown, CGPoint(x: 20, y: 400))
        #expect(shown.left == 0)
        shown.mouse(.leftMouseDown, CGPoint(x: 20, y: 400))
        #expect(shown.left == 1 && shown.used.isEmpty)
    }

    // MARK: the preview
    @Test func aRightClickShowsItOnTheWholeScreenAndTellsItsColours() async throws {
        try twoPictures()
        let shown = try open(start: "a.png")
        defer { shown.close() }
        let before = Skin.theme.roles
        shown.mouse(.rightMouseDown, try shown.spot(1))
        #expect(await wait(20) { shown.tried.count == 1 })
        try? await Task.sleep(for: .milliseconds(400))
        for spot in [CGPoint(x: 5, y: 795), CGPoint(x: 1195, y: 5), CGPoint(x: 600, y: 400)] { #expect(isBlue(try color(shown, spot))) }
        #expect(Skin.theme.roles != before && shown.used.isEmpty)
        shown.model.obey(.move(.left))
        #expect(await wait(20) { shown.tried.count == 2 })
        #expect(shown.tried[0] != shown.tried[1])
        shown.mouse(.rightMouseDown, CGPoint(x: 5, y: 5))
        #expect(shown.tried.count == 3 && shown.tried[2] == nil && Skin.theme.roles == before, "the bar and the picker have their own colours again")
        try? await Task.sleep(for: .milliseconds(400))
        let corner = try color(shown, CGPoint(x: 5, y: 795))
        #expect(!isRed(corner) && shown.left == 0)
    }
    @Test func someoneFlippingThroughHearsOnlyTheLast() async throws {
        try twoPictures()
        try paint(.systemGreen, "c.png")
        let shown = try open(start: "a.png")
        defer { shown.close() }
        for order: PickerOrder in [.look, .move(.right), .move(.right)] { shown.model.obey(order) }
        #expect(await wait(20) { !shown.tried.isEmpty })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(shown.tried.count == 1 && shown.stage.reader.url?.lastPathComponent == "c.png")
    }
    @Test func withAFixedPaletteNothingIsTold() async throws {
        try twoPictures()
        let config = try home.config("[theme]\nsource = \"nord\"\n[wallpaper]\nfolder = \"\(home.folder.path)/all\"")
        let shown = Shown(config, CGSize(width: 1200, height: 800), bar: .zero, start: nil)
        defer { shown.close() }
        shown.model.obey(.look)
        try? await Task.sleep(for: .milliseconds(600))
        shown.model.obey(.back)
        #expect(shown.tried.isEmpty)
    }

    // MARK: taking one
    @Test func oneClickTakesIt() async throws {
        try twoPictures()
        let shown = try open(start: "a.png")
        defer { shown.close() }
        shown.mouse(.leftMouseDown, try shown.spot(1))
        #expect(shown.used.isEmpty && shown.stage.taken == nil, "not before the picture covers everything")
        #expect(await wait(20) { shown.left == 1 })
        #expect(shown.used == ["b.png"] && shown.model.applied && shown.stage.taken != nil)
        #expect(shown.stage.taken?.width == 2400 && shown.stage.taken?.height == 1600, "as sharp as the screen")
        for spot in [CGPoint(x: 5, y: 795), CGPoint(x: 1195, y: 5)] { #expect(isBlue(try color(shown, spot))) }
    }
    @Test func whatIsLookedAtIsTakenWithoutACircle() async throws {
        try twoPictures()
        let shown = try open(start: "a.png")
        defer { shown.close() }
        for order: PickerOrder in [.last, .look] { shown.model.obey(order) }
        #expect(await wait(20) { shown.tried.count == 1 })
        #expect(await wait(20) { shown.stage.taken == nil && shown.stage.reader.url != nil })
        try? await Task.sleep(for: .milliseconds(300))
        shown.mouse(.leftMouseDown, CGPoint(x: 5, y: 5))
        #expect(shown.used == ["b.png"] && shown.left == 1)
    }
    /// With movement turned off it fades in and is taken all the same.
    @Test func withoutMovement() async throws {
        try twoPictures()
        Motion.pace = 0
        defer { Motion.pace = 1 }
        let shown = try open(start: "a.png")
        defer { shown.close() }
        for order: PickerOrder in [.last, .use] { shown.model.obey(order) }
        #expect(await wait(20) { shown.left == 1 })
        #expect(shown.used == ["b.png"] && shown.stage.taken != nil)
    }
    @Test func aFileThatIsNoPicture() async throws {
        try twoPictures()
        try Data("no".utf8).write(to: home.folder.appendingPathComponent("all/c.png"))
        let shown = try open(start: "a.png")
        defer { shown.close() }
        for order: PickerOrder in [.last, .use] {
            shown.model.obey(order)
            #expect(shown.model.mode != .preview)
        }
        #expect(await wait(20) { shown.model.problem == "“c.png” is not a picture." })
        #expect(shown.model.mode == .tiles && shown.left == 0 && shown.used.isEmpty)
        for order: PickerOrder in [.first, .use] { shown.model.obey(order) }
        #expect(await wait(20) { shown.left == 1 })
    }
    @Test func theCircleShowsTheNewOneInsideAndTheTilesOutside() throws {
        let big = BigPicture(CGSize(width: 400, height: 300))
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        view.wantsLayer = true
        view.layer!.addSublayer(big.layer)
        big.show(
            try #require(
                Pictures.draw(CGSize(width: 400, height: 300)) {
                    $0.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
                    $0.fill(CGRect(x: -200, y: -150, width: 200, height: 300))
                    $0.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
                    $0.fill(CGRect(x: 0, y: -150, width: 200, height: 300))
                }), nil)
        big.cut(50, at: CGPoint(x: 200, y: 100), nil)
        let image = NSBitmapImageRep(cgImage: try picture(view, scale: 1))
        func at(_ x: Int, _ y: Int) -> NSColor? { image.colorAt(x: x, y: 299 - y)?.usingColorSpace(.sRGB) }
        #expect(at(160, 100)?.redComponent ?? 0 > 0.9 && at(240, 100)?.blueComponent ?? 0 > 0.9, "the picture itself does not move")
        for (x, y) in [(140, 100), (260, 100), (160, 140), (240, 60), (200, 160)] { #expect(at(x, y)?.alphaComponent == 0, "\(x) \(y)") }
    }

    // MARK: a small one
    private static let small = "[picker]\nwidth = 30\nheight = 40\nrows = 2\ncolumns = 3\n"
    /// Around it nothing at all is drawn, so the desktop stays as it is and takes its own clicks.
    @Test func aroundASmallOneThereIsNothing() async throws {
        try twoPictures()
        let shown = try open(Self.small + "background = \"colour\"")
        defer { shown.close() }
        let card = shown.stage.card.frame
        #expect(card == CGRect(x: 420, y: 240, width: 360, height: 320))
        let image = NSBitmapImageRep(cgImage: try picture(shown.stage, scale: 1))
        func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat { image.colorAt(x: Int(x), y: 799 - Int(y))?.alphaComponent ?? -1 }
        for (x, y) in [(5, 5), (600, 780), (600, card.maxY + 2), (card.minX - 3, 400), (card.minX + 1, card.maxY - 2)] { #expect(alpha(x, y) == 0, "\(x) \(y)") }
        #expect(alpha(card.midX, card.maxY - 8) > 0.9 && alpha(card.minX + 8, card.midY) > 0.9)
    }
    @Test func aClickOutsideClosesItAndOneBesideAPictureDoesNot() throws {
        try twoPictures()
        for (behind, closes) in [("blur", false), ("colour", false), ("nothing", true)] {
            let shown = try open(Self.small + "background = \"\(behind)\"")
            defer { shown.close() }
            let card = shown.stage.card.frame
            shown.mouse(.leftMouseDown, CGPoint(x: card.minX + 4, y: card.midY))
            #expect((shown.left == 1) == closes, "\(behind): without a card to be seen, the desktop begins right beside the pictures")
            guard !closes else { continue }
            shown.mouse(.leftMouseDown, CGPoint(x: card.minX - 40, y: card.midY))
            #expect(shown.left == 1 && shown.used.isEmpty)
        }
    }
    /// The change itself is as large as ever.
    @Test(arguments: PickerLooks.all.map { $0.name }) func whatIsTakenFromASmallOneCoversTheScreen(_ look: String) async throws {
        try twoPictures()
        let shown = try open(Self.small + "look = \"\(look)\"", start: "a.png")
        defer { shown.close() }
        shown.mouse(.leftMouseDown, try shown.spot(1))
        #expect(await wait(20) { shown.left == 1 })
        #expect(shown.used == ["b.png"] && shown.stage.taken?.width == 2400)
        for spot in [CGPoint(x: 5, y: 795), CGPoint(x: 1195, y: 5), CGPoint(x: 600, y: 400)] { #expect(isBlue(try color(shown, spot))) }
    }
    /// A wheel goes on by whole rows, and a finger may stop anywhere: a moment later whole rows are there again.
    @Test func scrollingEndsAtWholeRows() async throws {
        try twoPictures()
        for index in 0..<40 {
            try FileManager.default.copyItem(at: home.folder.appendingPathComponent("all/a.png"), to: home.folder.appendingPathComponent("all/c\(index).png"))
        }
        let shown = try open(Self.small)
        defer { shown.close() }
        let field = try #require(shown.stage.field), row = field.look.notch
        let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
        shown.stage.scrollWheel(with: wheel)
        #expect(field.at > 0 && field.look.rest(field.at) == field.at)
        field.move(to: row * 2.4, chosen: field.chosen, nil)
        field.settle(soon: false)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(field.at == row * 2.4, "the finger is still there")
        field.settle(soon: true)
        #expect(await wait(5) { field.at == field.look.rest(row * 2.4) })
    }
    /// All words stand on the card, and in a very small one there are none.
    @Test func theLineOfWordsIsOnTheCard() throws {
        try twoPictures()
        for (width, height) in [(20, 20), (60, 20), (50, 60), (14, 90)] {
            let shown = try open("[picker]\nwidth = \(width)\nheight = \(height)")
            defer { shown.close() }
            let line = try #require(shown.stage.subviews.first)
            #expect(shown.stage.subviews.count == 1 && shown.stage.card.frame.contains(line.frame), "\(width) \(height)")
            shown.model.obey(.look)
            #expect(shown.stage.subviews.count == 2 && shown.stage.subviews[1].frame.minY < 40, "while one fills the screen they are at the bottom of the screen")
        }
    }
    @Test func anEmptyFolderSaysSoWhole() throws {
        try FileManager.default.createDirectory(at: home.folder.appendingPathComponent("all"), withIntermediateDirectories: true)
        let shown = try open("[picker]\nwidth = 10\nheight = 10")
        defer { shown.close() }
        let box = try #require(shown.stage.subviews.first).frame
        #expect(box.width > 200 && box == shown.stage.card.frame && shown.stage.bounds.contains(box))
        #expect(try color(shown, CGPoint(x: box.minX - 5, y: box.midY)).alphaComponent == 0)
        shown.mouse(.leftMouseDown, CGPoint(x: 5, y: 5))
        #expect(shown.left == 1)
    }
    /// Everything on the card grows around the same point: halfway, each part is where the whole card would be.
    @Test func itGrowsAsOneThing() throws {
        let (outer, inner) = (CALayer(), CALayer())
        outer.frame = CGRect(x: 100, y: 100, width: 200, height: 100)
        inner.anchorPoint = .zero  // as macOS does with the layers of views
        inner.frame = CGRect(x: 120, y: 110, width: 160, height: 20)
        let corners = try [outer, inner].map { layer -> CGPoint in
            layer.swell(from: 0.5, to: 1, .quickPlace, around: CGPoint(x: 200, y: 150))
            let move = try #require(layer.animation(forKey: "swell") as? CABasicAnimation)
            layer.transform = try #require((move.fromValue as? NSValue)?.caTransform3DValue)
            return layer.frame.origin
        }
        #expect(corners == [CGPoint(x: 150, y: 125), CGPoint(x: 160, y: 130)])
    }
    @Test func itsShadowIsAroundItAndNotBehindIt() throws {
        try twoPictures()
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.orderFrontRegardless()
        let shade = PickerShade(CGRect(x: -8800, y: -8800, width: 300, height: 200), radius: 14, below: window)
        #expect(shade.isVisible)
        #expect(window.childWindows == [shade] && shade.ignoresMouseEvents && shade.alphaValue == 0)
        let view = try #require(shade.contentView), host = CALayer()
        shade.contentView = nil
        host.frame = view.bounds
        host.addSublayer(try #require(view.layer))
        let image = try Projector(host, view.bounds.size).picture()
        func alpha(_ x: Int, _ y: Int) -> CGFloat { image.colorAt(x: x, y: image.pixelsHigh - 1 - y)?.alphaComponent ?? -1 }
        #expect(alpha(194, 144) == 0 && alpha(60, 60) == 0 && alpha(194, 38) > 0.05 && alpha(1, 1) < 0.02)
        window.removeChildWindow(shade)
        shade.close()
        window.close()
    }

    // MARK: the bar, and the end
    @Test(arguments: PickerLooks.all.map { $0.name }) func noTileLiesUnderTheBar(_ look: String) async throws {
        try twoPictures()
        for index in 0..<60 {
            try FileManager.default.copyItem(at: home.folder.appendingPathComponent("all/b.png"), to: home.folder.appendingPathComponent("all/c\(index).png"))
        }
        for (edge, bar) in [
            ("top", CGRect(x: 0, y: 760, width: 1200, height: 40)), ("bottom", CGRect(x: 0, y: 0, width: 1200, height: 40)),
            ("left", CGRect(x: 0, y: 0, width: 40, height: 800)), ("right", CGRect(x: 1160, y: 0, width: 40, height: 800)),
        ] {
            let shown = Shown(
                try home.config(
                    "[bar]\nposition = \"\(edge)\"\n[theme]\nmode = \"dark\"\n[picker]\nlook = \"\(look)\"\n[wallpaper]\nfolder = \"\(home.folder.path)/all\""),
                CGSize(width: 1200, height: 800), bar: bar, start: "c30.png")
            defer { shown.close() }
            try? await Task.sleep(for: .milliseconds(250))
            let image = NSBitmapImageRep(cgImage: try picture(shown.stage, scale: 1))
            let empty = Skin.theme.color("surface/\(Backdrop().strength)").usingColorSpace(.sRGB)!
            for part in stride(from: 0.02, to: 1, by: 0.05) {
                let (x, y) = (bar.minX + bar.width * (bar.width > bar.height ? part : 0.9), bar.minY + bar.height * (bar.width > bar.height ? 0.5 : part))
                let seen = try #require(image.colorAt(x: Int(x), y: 799 - Int(y)))
                #expect(abs(seen.blueComponent - empty.blueComponent) < 0.06, "\(edge) \(x) \(y) \(seen)")
            }
        }
    }
    @Test func itIsGoneWhenItCloses() async throws {
        try twoPictures()
        weak var stage: PickerStage?
        weak var model: PickerModel?
        weak var field: TileField?
        weak var picture: IOSurface?
        var shown: Shown? = try open()
        shown?.model.obey(.look)
        #expect(await wait(20) { shown?.tried.isEmpty == false })
        try? await Task.sleep(for: .milliseconds(300))
        autoreleasepool {
            (stage, model, field) = (shown?.stage, shown?.model, shown?.stage.field)
            shown?.model.obey(.use)
            picture = shown?.stage.taken
            #expect(picture != nil)
            shown?.stage.depart {}
            shown?.close()
            shown = nil
        }
        #expect(await wait(20) { stage == nil && model == nil && field == nil })
        #expect(await wait(20) { picture == nil }, "and so is the large picture")
    }

    // MARK: to look at
    /// Shows layers the way macOS does on the screen, but into a picture: with their heights, and in the middle of a movement.
    @MainActor final class Projector {
        private let texture: MTLTexture, renderer: CARenderer, size: CGSize
        init(_ layer: CALayer, _ size: CGSize) throws {
            self.size = size
            let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false)
            form.usage = [.renderTarget, .shaderRead]
            texture = try #require(MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: form))
            renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
            renderer.layer = layer
            renderer.bounds = CGRect(origin: .zero, size: size)
            _ = try picture()
        }
        func picture() throws -> NSBitmapImageRep {
            CATransaction.flush()
            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            let row = texture.width * 4
            var bytes = [UInt8](repeating: 0, count: row * texture.height)
            texture.getBytes(&bytes, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
            // Metal counts from the top.
            let upright = (0..<texture.height).reversed().reduce(into: Data(capacity: bytes.count)) { $0 += bytes[$1 * row..<($1 + 1) * row] }
            let provider = try #require(CGDataProvider(data: upright as CFData))
            let image = try #require(
                CGImage(
                    width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            return NSBitmapImageRep(cgImage: image)
        }
    }
    /// Ten times slower than usual: one move to the right, and then that one is taken. `KALON_LOOK` says in which look.
    @Test(.enabled(if: folder != nil)) func film() async throws {
        let folder = Self.folder!, size = CGSize(width: 1512, height: 982)
        var user = try Toml.parse(String(contentsOf: folder.appendingPathComponent("kalon.toml"), encoding: .utf8))
        let look = ProcessInfo.processInfo.environment["KALON_LOOK"] ?? "honeycomb"
        user = (["theme": ["mode": "dark"], "picker": ["look": look]] as Table).merged(over: user)
        let shown = Shown(Config(user: user, dir: folder), size, bar: CGRect(x: 0, y: 944, width: 1512, height: 38), start: "tangerines.jpg")
        shown.window.contentView = nil
        let host = CALayer()
        host.frame = CGRect(origin: .zero, size: size)
        host.backgroundColor = .black  // or the last picture would shine through the next one
        host.addSublayer(shown.stage.layer!)
        let projector = try Projector(host, size)
        try? await Task.sleep(for: .milliseconds(1200))
        Motion.pace = 10
        defer { Motion.pace = 1 }
        for (order, name) in [(PickerOrder.move(.right), "move"), (.use, "take")] {
            shown.model.obey(order)
            for index in 0..<5 {
                try? await Task.sleep(for: .milliseconds(order == .use ? 1300 : 600))
                let seen = try projector.picture()
                let picture = try #require(seen.representation(using: .png, properties: [:]))
                try picture.write(to: folder.appendingPathComponent("film-\(look)-\(name)-\(index).png"))
            }
        }
        shown.close()
    }
    /// `KALON_SHOW="dark honeycomb top leaves.jpg tiles; …"`. The last word is tiles, preview or circle. Codes of keys to press first may follow, as in `124,125`.
    @Test(.enabled(if: folder != nil)) func save() async throws {
        let folder = Self.folder!
        let screen = try #require(NSScreen.screens.first)
        let text = try String(contentsOf: folder.appendingPathComponent("kalon.toml"), encoding: .utf8)
        WorkspaceSource.shared.turn(on: true)
        _ = await wait(3) { !WorkspaceSource.shared.list.isEmpty }
        WorkspaceSource.shared.turn(on: false)
        for job in (ProcessInfo.processInfo.environment["KALON_SHOW"] ?? "").components(separatedBy: ";") {
            let words = job.split(separator: " ").map(String.init)
            var user = try Toml.parse(text)
            user = (["theme": ["mode": words[0]], "picker": ["look": words[1]], "bar": ["position": words[2]]] as Table).merged(over: user)
            let config = Config(user: user, dir: folder)
            let start = HomeFolder.full(config.str("wallpaper", "folder")).appendingPathComponent(words[3])
            Skin.use(config)
            let own = Theme(config: config, data: ThemeJob.colors(of: start, config), worn: true)
            Skin.wear(own)
            let first = Bar(screen: screen, config: config, theme: own, problem: nil)
            let frame = first.panel.frame
            first.remove()
            let shown = Shown(config, screen.frame.size, bar: frame, start: words[3], theme: own)
            defer { shown.close() }
            if words.count > 5 {
                for key in words[5].split(separator: ",").compactMap({ UInt16($0) }) { PickerOrder(key: key, letter: nil).map(shown.model.obey) }
            }
            if words[4] == "preview" {
                shown.model.obey(.look)
                _ = await wait(20) { !shown.tried.isEmpty }
            }
            try? await Task.sleep(for: .milliseconds(1500))
            if words[4] == "circle" {
                shown.model.obey(.use)
                _ = await wait(20) { shown.left == 1 }
                shown.stage.big.cut(screen.frame.width * 0.3, at: try shown.spot(shown.model.choice.index), nil)
            }
            let whole = try picture(shown.stage)
            let bar = Bar(screen: screen, config: config, theme: Skin.theme, problem: nil)
            defer { bar.remove() }
            bar.layoutSubtreeIfNeeded()
            let above = try #require(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
            bar.cacheDisplay(in: bar.bounds, to: above)
            let desktop = try #require(Pictures.read(start, filling: CGSize(width: 3024, height: 1964)))
            let all = NSImage(size: screen.frame.size, flipped: false) { box in
                let scale = max(box.width / CGFloat(desktop.width), box.height / CGFloat(desktop.height))
                let size = CGSize(width: CGFloat(desktop.width) * scale, height: CGFloat(desktop.height) * scale)
                NSImage(cgImage: desktop, size: size).draw(in: box.centered(size))
                NSImage(cgImage: whole, size: box.size).draw(in: box)
                above.draw(in: frame)
                return true
            }
            let bits = try #require(all.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            let name = [words[1], words[4], words[2], words[0]].joined(separator: "-")
            try #require(bits.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
        }
    }
}
