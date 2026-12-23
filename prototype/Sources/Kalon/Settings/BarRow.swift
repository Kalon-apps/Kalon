import SwiftUI

/// All bars at a glance. A click picks the one that is changed below, and something dragged onto a picture goes into that bar.
struct BarRow: View {
    @ObservedObject var m: SettingsModel
    /// Where widgets are dragged on this page, and the bar the one in the hand would go into.
    var carry: Carry?
    var goal: String?
    @State private var naming: String?
    @State private var deleting: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your bars").font(.system(size: 12, weight: .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4)
            Flow(spacing: 14) {
                ForEach(m.config.bars, id: \.name) { bar in
                    let tile = tile(bar)
                    if let carry { tile.stands("bar:" + bar.name, in: carry) } else { tile }
                }
                new
            }
        }
        .confirmationDialog(
            deleting.map { "Delete “\(Bars.title($0))”?" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { name in
            Button("Delete", role: .destructive) { withAnimation(.snappy) { m.deleteBar(name) } }
            Button("Cancel", role: .cancel) {}
        } message: { name in
            let count = m.config.bar(name)?.widgets.count ?? 0
            Text("It has \(count == 1 ? "one widget" : "\(count) widgets"). What you set for \(count == 1 ? "it" : "them") stays, and Undo brings the bar back.")
        }
    }

    private func tile(_ bar: Config) -> some View {
        let name = bar.name
        let on = m.picked == name
        let isThere = bar.flag("bar", "enabled")
        return VStack(spacing: 6) {
            Button {
                m.picked = name
            } label: {
                EdgePicture(edge: bar.str("bar", "position"), on: on, faint: !isThere, others: others(than: bar)).overlay(
                    RoundedRectangle(cornerRadius: 6).fill(ink(goal == name && !on ? "primary/0.25" : "none"))
                ).contentShape(Rectangle())
            }.buttonStyle(Pressed()).accessibilityLabel(Bars.fullTitle(name)).accessibilityValue(isThere ? "" : "Off").accessibilityAddTraits(on ? .isSelected : [])
            if naming == name {
                NameField(start: Bars.title(name)) { new in
                    naming = nil
                    if let new { m.renameBar(name, new) }
                }.frame(width: EdgePicture.size.width)
            } else {
                HStack(spacing: 3) {
                    Text(Bars.title(name)).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
                    if !isThere { Text("off").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")) }
                    if on { more(bar) }
                }.frame(width: EdgePicture.size.width, height: 22)
            }
        }.contextMenu { orders(bar) }
    }
    /// What can be done with a bar, also for those who never try a right click.
    private func more(_ bar: Config) -> some View {
        Menu {
            orders(bar)
        } label: {
            Symbol(name: "ellipsis", size: 11).frame(width: 20, height: 20).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).foregroundStyle(ink("on_surface_variant")).help("Rename, copy, switch off or delete")
            .accessibilityLabel("More for \(Bars.fullTitle(bar.name))")
    }
    @ViewBuilder private func orders(_ bar: Config) -> some View {
        let name = bar.name
        let isThere = bar.flag("bar", "enabled")
        if !bar.isMain { Button("Rename…") { naming = name } }
        Button("Duplicate") { withAnimation(.snappy) { m.duplicateBar(name) } }
        Button(isThere ? "Switch off" : "Switch on") { m.switchBar(name, on: !isThere) }
        if !bar.isMain {
            Divider()
            Button(bar.widgets.isEmpty ? "Delete" : "Delete…") { if bar.widgets.isEmpty { withAnimation(.snappy) { m.deleteBar(name) } } else { deleting = name } }
        }
    }
    private func others(than bar: Config) -> [String] {
        m.config.bars.filter { $0.name != bar.name && $0.flag("bar", "enabled") }.map { $0.str("bar", "position") }
    }
    private var new: some View {
        VStack(spacing: 6) {
            Button {
                withAnimation(.snappy) { m.addBar() }
            } label: {
                Symbol(name: "plus", size: 14).foregroundStyle(ink("on_surface_variant")).frame(width: EdgePicture.size.width, height: EdgePicture.size.height)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ink("on_surface/0.3"), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                    .contentShape(Rectangle())
            }.buttonStyle(Pressed()).accessibilityLabel("Add a bar")
            Text("Add a bar").font(.system(size: 12)).frame(height: 22)
        }
    }
}

/// A small screen with a bar at one edge, and fainter ones where others are.
struct EdgePicture: View {
    static let size = CGSize(width: 92, height: 58)
    let edge: String, on: Bool
    var faint = false, others: [String] = []
    var body: some View {
        RoundedRectangle(cornerRadius: 6).fill(ink("on_surface/0.06")).frame(width: Self.size.width, height: Self.size.height)
            .overlay { ForEach(Array(Set(others).subtracting([edge])).sorted(), id: \.self) { strip($0, "on_surface/0.13") } }
            .overlay { strip(edge, on ? "primary" : "on_surface/0.35").opacity(faint ? 0.4 : 1) }
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
    }
    /// Those at the sides begin where the ones at the top and the bottom end, as on the screen.
    private func strip(_ edge: String, _ color: String) -> some View {
        let upright = ["left", "right"].contains(edge)
        let all = others + [self.edge]
        return RoundedRectangle(cornerRadius: 2).fill(ink(color)).frame(width: upright ? 7 : nil, height: upright ? nil : 7).padding(3).padding(
            .top, upright && all.contains("top") ? 9 : 0
        ).padding(.bottom, upright && all.contains("bottom") ? 9 : 0).frame(
            maxWidth: .infinity, maxHeight: .infinity, alignment: ["bottom": .bottom, "left": .leading, "right": .trailing][edge] ?? .top)
    }
}
