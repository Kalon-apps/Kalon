import AppKit
import CoreImage
import SwiftUI
import Testing

@testable import Kalon

/// Small pickers over a made-up desktop, and their settings, drawn into pictures. No window is shown.
/// `KALON_PICKER_PICTURES=FOLDER` says where to, and `KALON_PICKER_WALLPAPERS=FOLDER` what is in them.
@MainActor @Suite(.serialized) struct PickerSizePictures {
    private nonisolated static let folder = ProcessInfo.processInfo.environment["KALON_PICKER_PICTURES"].map { URL(fileURLWithPath: $0) }
    private let screen = CGSize(width: 1512, height: 982)
    private let home = Home("")

    private func save(_ bits: NSBitmapImageRep, _ name: String) throws {
        try #require(bits.representation(using: .png, properties: [:])).write(to: Self.folder!.appendingPathComponent(name + ".png"))
    }
    /// A wallpaper, a bar and two windows.
    private func desktop(_ wallpaper: CGImage) -> NSImage {
        NSImage(size: screen, flipped: false) { [screen] box in
            let scale = max(box.width / CGFloat(wallpaper.width), box.height / CGFloat(wallpaper.height))
            let size = CGSize(width: CGFloat(wallpaper.width) * scale, height: CGFloat(wallpaper.height) * scale)
            NSImage(cgImage: wallpaper, size: size).draw(in: box.centered(size))
            for (frame, shade) in [(CGRect(x: 60, y: 120, width: 720, height: 700), 0.97), (CGRect(x: 640, y: 60, width: 800, height: 760), 0.13)] {
                NSColor(white: shade, alpha: 1).setFill()
                NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).fill()
                NSColor(white: shade > 0.5 ? 0.2 : 0.75, alpha: 0.7).setFill()
                for line in 0..<Int(frame.height / 26 - 3) where line % 7 != 6 {
                    CGRect(x: frame.minX + 28, y: frame.maxY - 60 - CGFloat(line) * 26, width: (frame.width - 80) * (0.45 + 0.5 * abs(sin(CGFloat(line) * 2.3))), height: 7).fill()
                }
            }
            Skin.theme.color("surface").setFill()
            CGRect(x: 0, y: screen.height - 38, width: screen.width, height: 38).fill()
            return true
        }
    }
    /// As sharp as on the screen of a laptop.
    private func bits(_ image: NSImage) throws -> NSBitmapImageRep {
        let map = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(screen.width) * 2, pixelsHigh: Int(screen.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        map.size = screen
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
        image.draw(in: CGRect(origin: .zero, size: screen))
        NSGraphicsContext.restoreGraphicsState()
        return map
    }

    @Test(.enabled(if: folder != nil)) func smallPickers() async throws {
        let from = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["KALON_PICKER_WALLPAPERS"]))
        let all = home.folder.appendingPathComponent("all")
        try FileManager.default.createDirectory(at: all, withIntermediateDirectories: true)
        let files = Wallpapers.pictures(in: from).filter { $0.lastPathComponent.first?.isNumber == true }
        for round in 0..<3 { for file in files { try FileManager.default.copyItem(at: file, to: all.appendingPathComponent("\(round) " + file.lastPathComponent.dropFirst(3))) } }
        Rehearsal.unseen = true
        for (name, theme, picker) in [
            ("honeycomb-20-by-20-percent-3-rows-of-4", "dark", "width = 20\nheight = 20\nrows = 3\ncolumns = 4"),
            ("honeycomb-40-by-50-percent-5-rows-of-4", "dark", "width = 40\nheight = 50\nrows = 5\ncolumns = 4"),
            ("honeycomb-40-by-50-percent-5-rows-of-4-light", "light", "width = 40\nheight = 50\nrows = 5\ncolumns = 4"),
            ("wall-60-by-30-percent-2-rows-of-6", "dark", "look = \"wall\"\nwidth = 60\nheight = 30\nrows = 2\ncolumns = 6"),
            ("depth-30-by-25-percent", "dark", "look = \"depth\"\nwidth = 30\nheight = 25"),
            ("slices-45-by-30-percent", "light", "look = \"slices\"\nwidth = 45\nheight = 30"),
            ("honeycomb-20-by-20-percent-nothing-else-set", "dark", "width = 20\nheight = 20"),
            ("honeycomb-10-by-10-percent-3-rows-of-4", "dark", "width = 10\nheight = 10\nrows = 3\ncolumns = 4"),
            ("wall-12-by-80-percent-nothing-behind", "dark", "look = \"wall\"\nwidth = 12\nheight = 80\nbackground = \"nothing\""),
            ("honeycomb-whole-screen-5-rows-of-4", "dark", "rows = 5\ncolumns = 4"),
        ] {
            let config = try home.config("[theme]\nmode = \"\(theme)\"\n[wallpaper]\nfolder = \"\(all.path)\"\n[picker]\n" + picker)
            Skin.use(config)
            let choice = WallpaperChoice(Wallpapers.pictures(in: all), favorites: name.hasPrefix("honey") ? ["1 abbey.jpg"] : [], now: all.appendingPathComponent(name.hasPrefix("honey") ? "0 pines.jpg" : "1 lady.jpg"))
            let model = PickerModel(choice, look: config.str("picker", "look"), folder: all, .init(apply: { _ in }, star: { _ in }, look: { _ in }, settings: {}))
            let stage = PickerStage(model, config, screen: screen, room: CGRect(x: 0, y: 0, width: screen.width, height: screen.height - 38), scale: 2)
            // Words need a window. This one is off every screen and lets everything through.
            let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: screen), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.contentView = stage
            stage.layoutSubtreeIfNeeded()
            stage.displayIfNeeded()
            let ground = desktop(try #require(Pictures.read(files[11], filling: CGSize(width: 3024, height: 1964))))
            try? await Task.sleep(for: .milliseconds(900))
            window.contentView = nil
            let host = CALayer()
            host.frame = CGRect(origin: .zero, size: CGSize(width: screen.width * 2, height: screen.height * 2))
            let layer = try #require(stage.layer)
            layer.setAffineTransform(CGAffineTransform(scaleX: 2, y: 2))
            layer.position = .zero
            layer.anchorPoint = .zero
            host.addSublayer(layer)
            let seen = try ThePickerItself.Projector(host, host.bounds.size).picture()
            // The blur is macOS's own on the screen; here a filter stands in for it.
            let plain = try #require(CIImage(bitmapImageRep: try bits(ground)))
            let blurred = plain.clampedToExtent().applyingGaussianBlur(sigma: Double(Backdrop(config).radius) * plain.extent.width / screen.width).cropped(to: plain.extent)
            let card = stage.card.frame, edge = NSBezierPath(roundedRect: card, xRadius: stage.radius, yRadius: stage.radius)
            let result = NSImage(size: screen, flipped: false) { box in
                ground.draw(in: box)
                NSGraphicsContext.saveGraphicsState()
                if stage.casts {
                    let around = NSBezierPath(rect: box)
                    around.append(edge)
                    around.windingRule = .evenOdd
                    around.addClip()
                    let shadow = NSShadow()
                    (shadow.shadowColor, shadow.shadowBlurRadius, shadow.shadowOffset) = (NSColor(white: 0, alpha: 0.28), 32, CGSize(width: 0, height: -5))
                    shadow.set()
                    NSColor.black.setFill()
                    edge.fill()
                }
                NSGraphicsContext.restoreGraphicsState()
                NSGraphicsContext.saveGraphicsState()
                edge.addClip()
                if Backdrop(config).radius > 0 { NSCIImageRep(ciImage: blurred).draw(in: box) }
                NSGraphicsContext.restoreGraphicsState()
                NSImage(cgImage: seen.cgImage!, size: box.size).draw(in: box)
                return true
            }
            try save(try bits(result), name)
            stage.reader.stop()
        }
    }
    @Test(.enabled(if: folder != nil)) func theirSettings() throws {
        for (name, picker) in [
            ("settings-card", "width = 20\nheight = 20\nrows = 3\ncolumns = 4\ntile_size = 50"), ("settings-card-nothing-set", ""),
        ] {
            home.write("[theme]\nmode = \"dark\"\n[picker]\n" + picker)
            Skin.use(try Config(file: SettingsFile(home.file)))
            let model = SettingsModel(file: home.file)
            model.open(PanelRequest.pickerPage)
            let view = NSHostingView(
                rootView: VStack(alignment: .leading, spacing: 14) { ColorsPage(m: model) }.padding(20).frame(width: 680).font(.system(size: 13))
                    .foregroundStyle(ink("on_surface")))
            view.appearance = NSAppearance(named: .darkAqua)
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            view.layoutSubtreeIfNeeded()
            let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            Skin.theme.color("surface").setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: map)
            try save(map, name)
        }
    }
}
