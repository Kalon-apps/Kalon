import QuickLookThumbnailing
import SwiftUI

/// The files that wait at the notch. Drag one out, or all of them at once.
enum ShelfPanel: PanelKind {
    static let name = "shelf", width: CGFloat? = nil
    static func view(_: PanelRequest) -> some View { Files() }

    private struct Files: View {
        @ObservedObject var held = HeldFiles.shared
        @State private var over = false
        var body: some View {
            let columns = max(3, min(5, held.paths.count))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(held.paths.isEmpty ? "Nothing waits here" : held.paths.count == 1 ? "1 file" : "\(held.paths.count) files").fontWeight(.semibold)
                    Spacer()
                    if held.paths.count > 1 {
                        DragArea(paths: held.paths) {
                            Text("Drag all").font(face(11, .medium)).padding(.horizontal, 10).frame(height: 24).background(
                                ink("on_surface/0.09"), in: Capsule())
                        }
                    }
                    if !held.paths.isEmpty { IconButton("trash", "Empty the shelf. The files stay where they are", size: 12) { Bridges.current.held(.clear) } }
                }.frame(minWidth: 280)
                if held.paths.isEmpty {
                    Text("Drag a file to the notch and let go.").foregroundStyle(ink("on_surface_variant")).frame(width: 280, height: 70)
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(88), spacing: 8), count: columns), spacing: 8) {
                            ForEach(held.paths, id: \.self) { Tile(path: $0) }
                        }
                    }
                    .scrollIndicators(.never).frame(
                        width: CGFloat(columns) * 96 - 8, height: min(330, CGFloat((held.paths.count + columns - 1) / columns) * 104 - 8))
                }
            }
            .overlay { if over { RoundedRectangle(cornerRadius: 10).strokeBorder(ink("primary"), style: .init(lineWidth: 2, dash: [5])) } }
            .dropDestination(for: URL.self) { urls, _ in
                Bridges.current.held(.add(urls.filter(\.isFileURL).map(\.path)))
                return true
            } isTargeted: {
                over = $0
            }
        }
    }
    private struct Tile: View {
        let path: String
        @State private var picture: NSImage?
        @State private var over = false
        var body: some View {
            let url = URL(fileURLWithPath: path)
            DragArea(paths: [path]) {
                VStack(spacing: 5) {
                    Image(nsImage: picture ?? NSWorkspace.shared.icon(forFile: path)).resizable().aspectRatio(contentMode: .fit).frame(width: 60, height: 60)
                    Text(url.lastPathComponent).font(face(11)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 80)
                }.frame(width: 88, height: 96).background(ink(over ? "on_surface/0.1" : "on_surface/0.04"), in: RoundedRectangle(cornerRadius: 10))
            }
            .overlay(alignment: .topTrailing) {
                if over { IconButton("xmark", "Take it off the shelf", size: 8) { Bridges.current.held(.remove([path])) }.scaleEffect(0.7) }
            }
            .onHover { over = $0 }.help(path).accessibilityLabel(url.lastPathComponent)
            .contextMenu {
                Button("Open") { NSWorkspace.shared.open(url) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Take it off the shelf") { Bridges.current.held(.remove([path])) }
            }
            .task {
                picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(
                    for: .init(fileAt: url, size: CGSize(width: 60, height: 60), scale: 2, representationTypes: .thumbnail)
                ).nsImage
            }
        }
    }

    /// SwiftUI does not tell whether a drag arrived, and that decides if the file leaves the shelf.
    private struct DragArea<Content: View>: NSViewRepresentable {
        let paths: [String]
        @ViewBuilder let content: Content
        func makeNSView(context: Context) -> Area { Area(AnyView(content)) }
        func updateNSView(_ area: Area, context: Context) {
            area.host.rootView = AnyView(content)
            area.paths = paths
            area.invalidateIntrinsicContentSize()
        }
        func sizeThatFits(_: ProposedViewSize, nsView: Area, context _: Context) -> CGSize? { nsView.host.fittingSize }
    }
    private final class Area: NSView, NSDraggingSource {
        let host: NSHostingView<AnyView>
        var paths: [String] = []
        private var from: NSPoint?
        init(_ content: AnyView) {
            host = NSHostingView(rootView: content)
            super.init(frame: .zero)
            host.autoresizingMask = [.width, .height]
            addSubview(host)
        }
        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
        override func mouseDown(with event: NSEvent) {
            from = event.locationInWindow
            if event.clickCount == 2, paths.count == 1 { NSWorkspace.shared.open(URL(fileURLWithPath: paths[0])) }
        }
        override func mouseUp(with _: NSEvent) { from = nil }
        override func mouseDragged(with event: NSEvent) {
            guard let start = from, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
            from = nil
            let items = paths.enumerated().map { index, path in
                let entry = NSPasteboardItem()
                entry.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
                entry.setString("", forType: HeldFiles.own)
                let item = NSDraggingItem(pasteboardWriter: entry)
                let shift = CGFloat(min(index, 4)) * 4
                item.setDraggingFrame(
                    NSRect(x: bounds.midX - 28 + shift, y: bounds.midY - 28 + shift, width: 56, height: 56), contents: NSWorkspace.shared.icon(forFile: path))
                return item
            }
            beginDraggingSession(with: items, event: event, source: self)
        }
        func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation { [.copy, .move, .link, .generic] }
        func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation: NSDragOperation) {
            if operation != [], !Skin.config.flag("shelf", "keep") { Bridges.current.held(.remove(paths)) }
        }
    }
}
