import SwiftUI

/// What came in, by app.
struct NotificationsPage: View {
    @ObservedObject var source = NoteSource.shared
    @State private var open: Set<String> = []
    @State private var high = CGFloat(80)
    private func act(_ act: NoteAct, _ id: String? = nil) { Bridges.current.note(act, id) }
    var body: some View {
        PanelCard {
            SwitchRow(
                icon: source.quiet ? "bell.slash.fill" : "bell.fill", title: "Do not disturb", detail: "New ones wait here instead of popping up",
                on: source.quiet
            ) { act(.quiet(!source.quiet)) }
        }
        if source.notes.isEmpty {
            PanelCard { Text("Nothing new.").foregroundStyle(ink("on_surface_variant")).frame(maxWidth: .infinity).padding(.vertical, 26) }
        } else {
            HStack {
                Caption(source.notes.count == 1 ? "1 notification" : "\(source.notes.count) notifications")
                Spacer()
                Button("Clear all") { act(.clear) }.buttonStyle(.plain).font(face(11, .medium)).foregroundStyle(ink("primary"))
            }
            ScrollView {
                VStack(spacing: 8) { ForEach(bundles, id: \.0) { bundle($0, $1) } }.onGeometryChange(for: CGFloat.self, of: \.size.height) { high = $0 }
            }.scrollIndicators(.never).frame(height: min(440, high))
        }
        Color.clear.frame(height: 0).onAppear { act(.seen) }
    }
    /// One entry for each app, the app with the newest first.
    private var bundles: [(String, [Note])] {
        source.notes.reduce(into: []) { all, note in
            if let index = all.firstIndex(where: { $0.0 == note.app }) { all[index].1.append(note) } else { all.append((note.app, [note])) }
        }
    }
    private func bundle(_ app: String, _ notes: [Note]) -> some View {
        VStack(spacing: 6) {
            ForEach(open.contains(app) ? notes : Array(notes.prefix(1))) { note in
                PanelCard { NoteRow(note: note, lines: 2) { act($0, note.id) } }.contextMenu { Button("Remove") { act(.remove, note.id) } }
            }
            if notes.count > 1 {
                Button {
                    withAnimation(.snappy) { if open.contains(app) { open.remove(app) } else { open.insert(app) } }
                } label: {
                    Text(open.contains(app) ? "Show less" : "\(notes.count - 1) more from \(app)").font(face(11, .medium)).foregroundStyle(ink("primary"))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
