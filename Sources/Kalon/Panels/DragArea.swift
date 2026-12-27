import SwiftUI

/// Laid over something, it lets files be dragged out of a panel. It draws nothing, and until something is dragged it only hears clicks.
/// SwiftUI has a drag of its own, but that says neither what may become of the files nor whether they arrived.
struct DragArea: NSViewRepresentable {
    /// Asked when a drag begins. None: nothing is dragged.
    let paths: () -> [String]
    /// For one picture, or the picture of one film: what is seen under the pointer. Without it that is the icon of each file.
    var picture: (() -> NSImage?)?
    var allowed: NSDragOperation = .copy
    /// The clicks go to this view, so whatever is below hears of them from here: held down or not, and how many clicks it was.
    var held: (Bool) -> Void = { _ in }
    var clicked: (Int) -> Void = { _ in }
    var ended: (NSDragOperation) -> Void = { _ in }

    func makeNSView(context _: Context) -> Area { Area(self) }
    func updateNSView(_ area: Area, context _: Context) { area.look = self }

    /// Tests look at what would be dragged, because a drag that has begun follows the real pointer.
    static var begin: (Area, [NSDraggingItem], NSEvent) -> Void = { $0.beginDraggingSession(with: $1, event: $2, source: $0) }
    /// Where the drag came from that is under way. A panel may change or go meanwhile, and this has to hear how it ends.
    private(set) static var busy: Area? { didSet { if (busy == nil) != (oldValue == nil) { changed(busy != nil) } } }
    /// Hears that a drag begins or ends.
    static var changed: (Bool) -> Void = { _ in }
    /// Done once, when the drag that is under way has ended.
    static var then: (() -> Void)?

    final class Area: NSView, NSDraggingSource {
        var look: DragArea
        private var from: NSPoint?
        init(_ look: DragArea) {
            self.look = look
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            from = event.locationInWindow
            look.held(true)
        }
        override func mouseUp(with event: NSEvent) {
            guard from != nil else { return }
            letGo()
            if bounds.contains(convert(event.locationInWindow, from: nil)) { look.clicked(event.clickCount) }
        }
        private func letGo() {
            from = nil
            look.held(false)
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start = from, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
            letGo()
            let paths = look.paths()
            guard !paths.isEmpty else { return }
            let image = look.picture?()
            let items = paths.enumerated().map { index, path in item(path, index, image, convert(start, from: nil)) }
            DragArea.busy = self
            DragArea.begin(self, items, event)
        }
        private func item(_ path: String, _ index: Int, _ image: NSImage?, _ spot: NSPoint) -> NSDraggingItem {
            let entry = NSPasteboardItem()
            entry.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
            entry.setString("", forType: HeldFiles.own)
            if look.picture != nil, path.hasSuffix(".png") { entry.setDataProvider(Dots(path), forTypes: [.png]) }
            let item = NSDraggingItem(pasteboardWriter: entry)
            if let image {
                // Small enough to see where it goes, and held where it was taken.
                let share = min(1, 160 / max(image.size.width, image.size.height, 1))
                let size = NSSize(width: image.size.width * share, height: image.size.height * share)
                let corner = NSPoint(x: spot.x - size.width * spot.x / max(bounds.width, 1), y: spot.y - size.height * spot.y / max(bounds.height, 1))
                item.setDraggingFrame(NSRect(origin: corner, size: size), contents: image)
            } else {
                let shift = CGFloat(min(index, 4)) * 4
                item.setDraggingFrame(
                    NSRect(x: bounds.midX - 28 + shift, y: bounds.midY - 28 + shift, width: 56, height: 56), contents: NSWorkspace.shared.icon(forFile: path))
            }
            return item
        }
        func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation { look.allowed }
        func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation: NSDragOperation) { ended(operation) }
        func ended(_ operation: NSDragOperation) {
            let next = DragArea.then
            (DragArea.busy, DragArea.then) = (nil, nil)
            look.ended(operation)
            next?()
        }
    }

    /// The picture itself, for programs that take no files. It is read when one of them asks for it, and only then.
    private final class Dots: NSObject, NSPasteboardItemDataProvider {
        private let path: String
        init(_ path: String) { self.path = path }
        func pasteboard(_: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            if let data = FileManager.default.contents(atPath: path) { item.setData(data, forType: type) }
        }
    }
}
