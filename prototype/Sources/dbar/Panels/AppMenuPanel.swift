import SwiftUI

/// Another app's own menu, drawn in the bar's theme.
struct TrayMenu: View {
    let name: String, entries: [MenuEntry]
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) {
            Text(name).font(face(11, .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.horizontal, 10).padding(.bottom, 4)
            Entries(entries: entries)
        } }.scrollIndicators(.never).frame(width: 250).frame(maxHeight: 620).fixedSize(horizontal: false, vertical: true).padding(-6)
    }
    struct Entries: View {
        let entries: [MenuEntry]; @State private var open: [UUID: [MenuEntry]] = [:]
        var shown: [MenuEntry] { entries.enumerated().filter { n, e in !e.separator || (n > 0 && n < entries.count - 1 && !entries[n - 1].separator) }.map(\.element) }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { e in
                    if e.separator { Rectangle().fill(ink("outline_variant")).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 10) }
                    else if e.enabled {
                        Row {
                            if e.hasChildren { if open[e.id] != nil { open[e.id] = nil } else { open[e.id] = AX.menu(e.element) } }
                            else { AppDelegate.shared.panels.close(); AX.press(e.element) }
                        } label: { HStack { Text(e.title).lineLimit(1); Spacer(); if e.checked { Symbol(name: "checkmark", size: 11) }; if e.hasChildren { Symbol(name: open[e.id] == nil ? "chevron.right" : "chevron.down", size: 10) } } }
                        if let sub = open[e.id] { AnyView(Entries(entries: sub)).padding(.leading, 14) }
                    } else { Text(e.title).foregroundStyle(ink("on_surface_variant").opacity(0.8)).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 5) }
                }
            }
        }
    }
}
