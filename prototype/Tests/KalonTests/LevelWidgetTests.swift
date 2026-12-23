import AppKit
import Testing

@testable import Kalon

/// Turning the volume or muting it must not push the other widgets aside, not even for a moment.
@MainActor @Suite(.serialized) struct LevelsInTheBar {
    private enum Loudness: WidgetKind {
        static let name = "volume"
        static var level: Float = 0.5, muted = false
        static func content(_ style: Style) -> WidgetContent? { VolumeKind.content(level: level, muted: muted, style) }
    }
    init() { #expect(Project.ready) }
    private func lengths(_ table: Table = [:], vertical: Bool) -> [CGFloat] {
        let config = Config(user: ["widget": ["volume": table]], dir: Project.store)
        let widget = ContentWidget(
            Style(name: "volume", look: Look(config: config, theme: Theme(config: config), vertical: vertical, thickness: 40)), Loudness.self)
        let steps: [(Float, Bool)] = [(0.5, false), (0.56, false), (1, false), (0.05, false), (0, false), (0.5, true), (0.5, false)]
        return steps.map {
            (Loudness.level, Loudness.muted) = $0
            widget.refresh()
            return widget.length
        }
    }

    @Test(arguments: [false, true]) func itAlwaysTakesTheSameRoom(_ vertical: Bool) {
        for table: Table in [[:], ["text": "never"], ["text": "always"], ["text": "changing"]] {
            let all = lengths(table, vertical: vertical)
            #expect(all[0] > 10 && Set(all).count == 1, "\(table): \(all)")
        }
        #expect(lengths(["text": "always"], vertical: vertical)[0] > lengths(vertical: vertical)[0])
    }
    /// The speaker itself stays where it is; only what is beside it changes.
    @Test func theSpeakerDoesNotMove() throws {
        func speaker(_ name: String) throws -> (size: NSSize, rows: [Int]) {
            let image = try #require(Icons.steady(name, among: VolumeKind.icons, size: 28, color: .black))
            let map = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(image.size.width), pixelsHigh: Int(image.size.height), bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            // The back of the speaker is the same in both pictures, paler in the muted one, apart from where the slash begins.
            let rows = (0..<map.pixelsHigh).filter { (map.colorAt(x: 9, y: $0)?.alphaComponent ?? 0) > 0.15 }
            return (image.size, rows)
        }
        let (loud, silent) = (try speaker("speaker.wave.3.fill"), try speaker("speaker.slash.fill"))
        #expect(loud.size == silent.size && loud.rows.count > 5)
        #expect(abs((loud.rows.last ?? 0) - (silent.rows.last ?? 99)) <= 1, "\(loud.rows) \(silent.rows)")
    }
}
