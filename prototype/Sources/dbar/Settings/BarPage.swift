import SwiftUI

struct BarPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        let l = m.lanes()
        let side = ["left", "right"].contains(m.config.str("bar", "position"))
        SavedBarsCard(m: m)
        Card(title: "Screen edge") {
            HStack(spacing: 14) {
                ForEach(["top", "bottom", "left", "right"], id: \.self) { p in
                    let on = m.config.str("bar", "position") == p
                    Button {
                        m.set(.bar, "position", p)
                    } label: {
                        VStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 6).fill(ink("on_surface/0.06")).frame(width: 92, height: 58)
                                .overlay(alignment: ["top": .top, "bottom": .bottom, "left": .leading, "right": .trailing][p]!) {
                                    RoundedRectangle(cornerRadius: 2).fill(ink(on ? "primary" : "on_surface/0.35")).frame(
                                        width: p == "left" || p == "right" ? 7 : nil, height: p == "left" || p == "right" ? nil : 7
                                    ).padding(3)
                                }
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1))
                            Text(p.capitalized).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(16)
        }
        Card(title: "In the bar") {
            HStack(alignment: .top, spacing: 12) {
                ForEach(SettingsModel.sides, id: \.self) { s in
                    Lane(m: m, side: s, title: side ? ["left": "Top", "center": "Middle", "right": "Bottom"][s]! : s.capitalized, entries: l[s]!)
                }
            }.padding(14)
            Text("Drag to move. Right-click for more.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).padding([.horizontal, .bottom], 16)
        }
        Card(title: "Not in the bar") {
            Drop(m: m, place: .out) {
                Flow(spacing: 8) {
                    ForEach(m.available, id: \.self) { w in Chip(m: m, w: w, inBar: false) }
                    Menu {
                        Button("Another clock") { m.add("clock") }
                        Button("Space") { m.add("spacer") }
                        Button("Text or button") { m.add("text") }
                    } label: {
                        HStack(spacing: 7) {
                            Symbol(name: "plus", size: 10)
                            Text("New")
                        }.padding(.horizontal, 12).frame(height: 32).overlay(
                            RoundedRectangle(cornerRadius: 8).strokeBorder(ink("on_surface/0.3"), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        ).contentShape(Rectangle())
                    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    if m.available.isEmpty { Text("Everything is in the bar.").foregroundStyle(ink("on_surface_variant")) }
                }.padding(14).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            }
        }
        SettingCards(m: m, list: SettingsList.starting, t: .bar, title: "Starting")
    }
}
/// An area that accepts a dragged widget or group.
struct Drop<C: View>: View {
    @ObservedObject var m: SettingsModel
    let place: SettingsModel.Place
    @ViewBuilder let content: C
    @State private var over = false
    var body: some View {
        content.contentShape(Rectangle()).background(ink(over ? "primary/0.12" : "none"), in: RoundedRectangle(cornerRadius: 10))
            .dropDestination(for: String.self) { items, _ in
                if let i = items.first, i.hasPrefix("w:") || i.hasPrefix("g:") {
                    withAnimation(.snappy) { m.move(i, to: place) }
                    return true
                }
                return false
            } isTargeted: {
                over = $0
            }
    }
}
struct Lane: View {
    @ObservedObject var m: SettingsModel
    let side: String, title: String, entries: [SettingsModel.Entry]
    var body: some View {
        Drop(m: m, place: .end(side)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink("on_surface_variant"))
                ForEach(entries) { e in
                    if let g = e.group {
                        box(g, e)
                    } else if let w = e.widgets.first {
                        Drop(m: m, place: .before("w:" + w)) { Chip(m: m, w: w, inBar: true, wide: true) }
                    }
                }
                if entries.isEmpty {
                    Text("Drop here").font(.system(size: 12)).foregroundStyle(ink("on_surface/0.35")).frame(maxWidth: .infinity, minHeight: 40).overlay(
                        RoundedRectangle(cornerRadius: 8).strokeBorder(ink("on_surface/0.2"), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                }
                Spacer(minLength: 0)
            }.padding(10).frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading).overlay(
                RoundedRectangle(cornerRadius: 10).strokeBorder(ink("on_surface/0.1")))
        }
    }
    private func box(_ g: String, _ e: SettingsModel.Entry) -> some View {
        Drop(m: m, place: .inGroup(g)) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Symbol(name: "rectangle.3.group", size: 10)
                    Text(SettingRow.spoken(g)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    Spacer()
                }.foregroundStyle(ink("on_surface_variant")).contentShape(Rectangle())
                    .onTapGesture { m.open("group." + g) }
                ForEach(e.widgets, id: \.self) { w in Drop(m: m, place: .before("w:" + w)) { Chip(m: m, w: w, inBar: true, wide: true) } }
                if e.widgets.isEmpty {
                    Text("Drop widgets here").font(.system(size: 11)).foregroundStyle(ink("on_surface/0.4")).frame(maxWidth: .infinity, minHeight: 26)
                }
            }.padding(8).background(ink("on_surface/0.05"), in: RoundedRectangle(cornerRadius: 10))
        }.draggable("g:" + g).contextMenu {
            Button("Change its look…") { m.open("group." + g) }
            Button("Split up") { m.ungroup(g) }
            moves("g:" + g)
        }
    }
    @ViewBuilder private func moves(_ i: String) -> some View {
        Divider()
        ForEach(SettingsModel.sides, id: \.self) { s in Button("Move to \(s)") { m.move(i, to: .end(s)) } }
    }
}
struct Chip: View {
    @ObservedObject var m: SettingsModel
    let w: String, inBar: Bool
    var wide = false
    @State private var over = false
    var body: some View {
        let a = SettingsModel.about(w, m.config)
        HStack(spacing: 8) {
            Symbol(name: a.icon, size: 12).frame(width: 18)
            Text(a.name).lineLimit(1).minimumScaleFactor(0.8).help(a.name)
            if wide { Spacer(minLength: 0) }
            if inBar {
                Button {
                    withAnimation(.snappy) { m.move("w:" + w, to: .out) }
                } label: {
                    Symbol(name: "xmark", size: 9).frame(width: 16, height: 16).contentShape(Rectangle())
                }.buttonStyle(.plain).opacity(over ? 0.7 : 0).help("Take out of the bar")
            } else {
                Button {
                    withAnimation(.snappy) { m.move("w:" + w, to: .end("right")) }
                } label: {
                    Symbol(name: "plus", size: 10).frame(width: 16, height: 16).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Add to the bar")
            }
        }.padding(.horizontal, 10).frame(height: 32).background(ink("surface"), in: RoundedRectangle(cornerRadius: 8)).overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(ink(over ? "primary" : "outline_variant"))
        )
        .contentShape(Rectangle()).onHover { over = $0 }.onTapGesture { m.open("widget." + w) }.draggable("w:" + w)
        .contextMenu {
            Button("Options…") { m.open("widget." + w) }
            if inBar, m.config.groupOf[w] == nil { Button("Put in a new group") { m.group(w) } }
            Divider()
            ForEach(SettingsModel.sides, id: \.self) { s in Button("Move to \(s)") { m.move("w:" + w, to: .end(s)) } }
            if inBar { Button("Take out of the bar") { m.move("w:" + w, to: .out) } }
            if m.canDelete(w) { Button("Delete") { m.delete(w) } }
        }
    }
}
/// Lays items out in rows, wrapping like text.
struct Flow: SwiftUI.Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal p: ProposedViewSize, subviews v: Subviews, cache: inout ()) -> CGSize { place(v, p.width ?? 600).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews v: Subviews, cache: inout ()) {
        for (i, p) in place(v, b.width).points.enumerated() { v[i].place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
    private func place(_ v: Subviews, _ w: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        var out: [CGPoint] = []
        for s in v {
            let z = s.sizeThatFits(.unspecified)
            if x > 0, x + z.width > w {
                x = 0
                y += row + spacing
                row = 0
            }
            out.append(CGPoint(x: x, y: y))
            x += z.width + spacing
            row = max(row, z.height)
        }
        return (out, CGSize(width: w, height: y + row))
    }
}
