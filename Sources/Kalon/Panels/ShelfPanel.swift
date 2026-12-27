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
                        Text("Drag all").font(face(11, .medium)).padding(.horizontal, 10).frame(height: 24).background(ink("on_surface/0.09"), in: Capsule())
                            .overlay { off(held.paths) }
                    }
                    if !held.paths.isEmpty { IconButton("trash", "Empty the shelf. The files stay where they are", size: 12) { Bridges.current.held(.clear) } }
                }.frame(minWidth: 280)
                if held.paths.isEmpty {
                    Text("Drag a file to the notch and let go.").foregroundStyle(ink("on_surface_variant")).frame(width: 280, height: 70)
                } else {
                    Scroller {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(88), spacing: 8), count: columns), spacing: 8) {
                            ForEach(held.paths, id: \.self) { Tile(path: $0) }
                        }
                    }
                    .scrollIndicators(.never).frame(
                        width: CGFloat(columns) * 96 - 8, height: min(330, CGFloat((held.paths.count + columns - 1) / columns) * 104 - 8))
                }
            }
            .overlay { if over { RoundedRectangle(cornerRadius: 10).strokeBorder(ink("primary"), style: .init(lineWidth: 2, dash: [5])) } }
            .onDrop(of: [.fileURL], delegate: Keeper(over: $over))
        }
    }
    /// Takes files that are let go on the panel. Those lifted off the shelf itself are there already: they are turned down, so the drag
    /// has not arrived anywhere and they stay.
    private struct Keeper: DropDelegate {
        @Binding var over: Bool
        func validateDrop(info _: DropInfo) -> Bool { DragArea.busy == nil }
        func dropEntered(info _: DropInfo) { over = true }
        func dropExited(info _: DropInfo) { over = false }
        func performDrop(info: DropInfo) -> Bool {
            over = false
            let files = info.itemProviders(for: [.fileURL])
            var paths = [String?](repeating: nil, count: files.count)
            let all = DispatchGroup()
            for (index, file) in files.enumerated() {
                all.enter()
                _ = file.loadObject(ofClass: URL.self) { url, _ in
                    DispatchQueue.main.async {
                        paths[index] = url.flatMap { $0.isFileURL ? $0.path : nil }
                        all.leave()
                    }
                }
            }
            all.notify(queue: .main) { Bridges.current.held(.add(paths.compactMap { $0 })) }
            return !files.isEmpty
        }
    }
    private struct Tile: View {
        let path: String
        @State private var picture: NSImage?
        @State private var over = false
        var body: some View {
            let url = URL(fileURLWithPath: path)
            VStack(spacing: 5) {
                Image(nsImage: picture ?? NSWorkspace.shared.icon(forFile: path)).resizable().aspectRatio(contentMode: .fit).frame(width: 60, height: 60)
                Text(url.lastPathComponent).font(face(11)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 80)
            }.frame(width: 88, height: 96).background(ink(over ? "on_surface/0.1" : "on_surface/0.04"), in: RoundedRectangle(cornerRadius: 10))
            .overlay { off([path]) { if $0 == 2 { NSWorkspace.shared.open(url) } } }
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

    /// Lets these files be dragged off the shelf. What arrived somewhere leaves it.
    private static func off(_ paths: [String], clicked: @escaping (Int) -> Void = { _ in }) -> DragArea {
        DragArea(
            paths: { paths }, allowed: [.copy, .move, .link, .generic], clicked: clicked,
            ended: { if $0 != [], !Skin.config.flag("shelf", "keep") { Bridges.current.held(.remove(paths)) } })
    }
}
