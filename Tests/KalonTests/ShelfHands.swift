import AppKit
import SwiftUI
import Testing

@testable import Kalon

/// A drag that is not there: what a view hears from macOS, with a pasteboard of its own.
final class MadeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    var draggingLocation: NSPoint
    weak var window: NSWindow?
    init(_ board: NSPasteboard, at spot: NSPoint = .zero, in window: NSWindow? = nil) {
        (draggingPasteboard, draggingLocation, self.window) = (board, spot, window)
    }
    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .link, .generic] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to _: NSPoint) {}
    func enumerateDraggingItems(
        options _: NSDraggingItemEnumerationOptions, for _: NSView?, classes _: [AnyClass], searchOptions _: [NSPasteboard.ReadingOptionKey: Any],
        using _: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
    /// SwiftUI asks for these, which macOS keeps to itself.
    private var last: UInt = 0
    @objc(_lastDragDestinationOperation) func lastOperation() -> UInt { last }
    @objc(_setLastDragDestinationOperation:) func setLastOperation(_ operation: UInt) { last = operation }
}

/// The shelf's panel in a window nobody sees.
@MainActor struct ShownShelf {
    let view: NSHostingView<AnyView>, window: NSWindow
    /// `dressed` as the panel program shows it, for pictures.
    init(_ config: Config, dressed: Bool = false) {
        Rehearsal.unseen = true
        Skin.use(config)
        let request = PanelRequest(kind: "shelf", anchor: .zero, bar: .zero, edge: "top")
        let bare = AnyView(ShelfPanel.view(request))
        view = NSHostingView(
            rootView: dressed
                ? AnyView(
                    bare.font(face(13)).foregroundStyle(ink("on_surface")).padding(config.num("panel", "padding"))
                        .background(ink("surface")).environment(\.colorScheme, Skin.theme.dark ? .dark : .light))
                : bare)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        Rehearsal.hide(window)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        window.orderFrontRegardless()
    }
    func found<T: NSView>(_: T.Type) -> [T] {
        func all(_ view: NSView) -> [T] { ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap(all) }
        return all(view)
    }
    /// SwiftUI puts a view of its own over the panel to hear drags, a moment after the panel is there.
    var ear: NSView? { found(NSView.self).first { !$0.registeredDraggedTypes.isEmpty && !($0 is DragArea.Area) } }
    func close() { window.close() }
}

extension UsingTheHomeFolder.FilesAtTheNotch {
    private func two() -> [String] {
        home.write("2", to: "two")
        return [home.file.path, home.folder.appendingPathComponent("two").path]
    }
    /// Begins the drag the way a hand would, without the drag of macOS itself.
    private func lift(_ area: DragArea.Area) {
        func mouse(_ kind: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(
                with: kind, location: NSPoint(x: x, y: 10), modifierFlags: [], timestamp: 0, windowNumber: area.window?.windowNumber ?? 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        area.mouseDown(with: mouse(.leftMouseDown, 10))
        area.mouseDragged(with: mouse(.leftMouseDragged, 40))
    }
    /// What the panel answers when that is let go on it: what the drag then says it has done.
    private func letGo(on shelf: ShownShelf, _ paths: [String], own: Bool) -> NSDragOperation {
        let carried = board {
            $0.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
            if own { $0.pasteboardItems?.first?.setString("", forType: HeldFiles.own) }
        }
        let size = shelf.view.bounds.size
        let drag = MadeDrag(carried, at: NSPoint(x: size.width / 2, y: size.height / 2), in: shelf.window)
        guard let ear = shelf.ear else { return [] }
        let entered = ear.draggingEntered(drag)
        let operation = ear.draggingUpdated(drag)
        guard operation != [], ear.prepareForDragOperation(drag), ear.performDragOperation(drag) else { return [] }
        return operation
    }

    @Test func whatIsLetGoOnTheShelfAgainStays() async throws {
        let notes = Notebook(), before = (Skin.config, Bridges.current, DragArea.begin)
        defer {
            done()
            (Bridges.current, DragArea.begin) = (before.1, before.2)
            if let config = before.0 { Skin.use(config) }
        }
        Bridges.current = notes
        DragArea.begin = { _, _, _ in }
        let paths = two()
        held.load(paths)
        let shelf = ShownShelf(try home.config("[shelf]\nkeep = false\n"))
        defer { shelf.close() }
        #expect(await wait(3) { shelf.ear != nil })
        // A file from elsewhere is taken, so the panel does hear what is let go on it.
        #expect(letGo(on: shelf, [home.file.path], own: false) != [])
        #expect(await wait(3) { !notes.said.isEmpty })
        notes.said = []
        // One file, and all of them with "Drag all".
        for carried in [[paths[0]], paths] {
            let area = try #require(shelf.found(DragArea.Area.self).first { $0.look.paths() == carried })
            lift(area)
            let operation = letGo(on: shelf, carried, own: true)
            area.ended(operation)
            try await Task.sleep(for: .milliseconds(200))
            #expect(notes.said.isEmpty, "\(carried.count) let go on the shelf")
            // Let go in another app, it is taken off as before.
            lift(area)
            area.ended(.copy)
            #expect(notes.said == ["held remove(\(carried))"])
            notes.said = []
        }
    }
}
