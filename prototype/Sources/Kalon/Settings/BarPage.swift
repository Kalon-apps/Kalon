import SwiftUI

struct BarPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        // With one bar there is nothing to pick. With several, the row of bars comes first, because all below is about the picked one.
        if m.hasSeveralBars {
            Arrangement(m: m)
            SavedBarsCard(m: m)
        } else {
            SavedBarsCard(m: m)
            VStack(alignment: .leading, spacing: 10) {
                EdgeCard(m: m)
                Button {
                    withAnimation(.snappy) { m.addBar() }
                } label: {
                    HStack(spacing: 7) {
                        Symbol(name: "plus", size: 10)
                        Text("Add a bar").font(.system(size: 12))
                    }.padding(.horizontal, 6).frame(height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(ink("on_surface_variant")).help("One more bar, at another edge")
            }
            Arrangement(m: m)
        }
        if m.hasSeveralBars {
            Text("How it behaves is about \(m.wordsForBar), the rest about all bars.").font(.system(size: 12)).foregroundStyle(ink("on_surface_variant")).padding(
                .leading, 4)
        }
        SettingGroups(m: m, groups: m.behaviour, opens: 0)
    }
}
/// Where the picked bar is.
private struct EdgeCard: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        Card(title: "Screen edge") {
            HStack(spacing: 14) {
                ForEach(BarPlaces.edges, id: \.self) { p in
                    let on = m.shown.str("bar", "position") == p
                    Button {
                        m.set(m.bar, "position", p)
                    } label: {
                        VStack(spacing: 7) {
                            EdgePicture(edge: p, on: on)
                            Text(p.capitalized).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }.contentShape(Rectangle())
                    }.buttonStyle(Pressed())
                }
            }.padding(16)
            if m.hasSeveralBars, let screens = SettingsList.of("bars").first(where: { $0.key == "screens" }) {
                Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14)
                SettingRow(m: m, s: screens, t: m.bar)
            }
        }
    }
}
/// What is in the bar and what is not. Things are moved between the two, and within, by hand.
private struct Arrangement: View {
    @ObservedObject var m: SettingsModel
    @StateObject private var carry = Carry()
    /// Where the thing in the hand would land. nil is where it came from.
    @State private var place: SettingsModel.Place?
    @State private var all: [String] = []

    var body: some View {
        let now = m.lanes()
        let lanes = carry.item.flatMap { item in place.flatMap { SettingsModel.arranged(now, item, to: $0) } } ?? now
        let shown = Set(lanes.values.joined().flatMap(\.widgets))
        // What is on its way to another bar is not left over here.
        let leaving = goal == nil ? [] : Set(now.values.joined().flatMap(\.widgets))
        let rest = (carry.item == nil ? m.addable : all).filter { !shown.contains($0) && !leaving.contains($0) }
        let upright = ["left", "right"].contains(m.shown.str("bar", "position"))
        CarryArea(carry: carry) {
            // A widget lies on its group, so it comes first.
            (shown.map { "w:" + $0 } + rest.map { "w:" + $0 }) + lanes.values.joined().compactMap { $0.group.map { "g:" + $0 } }
        } over: { item, spot in
            if all.isEmpty { all = m.addable }
            var new = SettingsModel.place(of: item, at: spot, in: lanes, carry.frames)
            if new == .bar(m.picked) { new = nil }  // it is in this one, so it stays where it was
            if new != place { withAnimation(.snappy(duration: Motion.still ? 0 : 0.22)) { place = new } }
        } drop: {
            all = []
            guard let item = carry.item, let place else { return nil }
            m.move(item, to: place)
            return goal.map { "bar:" + $0 }
        } held: { item in
            let name = String(item.dropFirst(2))
            if item.hasPrefix("w:") {
                Chip(m: m, w: name, inBar: false, wide: true, bare: true)
            } else {
                GroupBox(m: m, name: name, widgets: lanes.values.joined().first { $0.group == name }?.widgets ?? [], carry: nil)
            }
        } content: {
            VStack(alignment: .leading, spacing: 20) {
                if m.hasSeveralBars {
                    BarRow(m: m, carry: carry, goal: goal)
                    EdgeCard(m: m)
                }
                Card(title: "In " + m.wordsForBar) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(SettingsModel.sides, id: \.self) { side in
                            Lane(
                                m: m, carry: carry, side: side,
                                title: upright ? ["left": "Top", "center": "Middle", "right": "Bottom"][side]! : side.capitalized,
                                entries: lanes[side]!)
                        }
                    }.padding(14).contentShape(Rectangle()).stands("lanes", in: carry)
                    Text(m.hasSeveralBars ? "Drag to move, also onto another bar above. Right-click for more." : "Drag to move. Right-click for more.").font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).padding(
                        [.horizontal, .bottom], 16)
                }
                Card(title: "Not in " + m.wordsForBar) {
                    Flow(spacing: 8) {
                        ForEach(rest, id: \.self) { w in Chip(m: m, w: w, inBar: false).slot("w:" + w, in: carry, radius: 8) }
                        new
                        if rest.isEmpty { Text("Everything is in \(m.wordsForBar).").foregroundStyle(ink("on_surface_variant")) }
                    }.padding(14).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading).contentShape(Rectangle()).stands("out", in: carry)
                }
            }
        }
        .onChange(of: carry.item) { if carry.item == nil { place = nil } }
    }
    /// The bar that what is in the hand would go into.
    private var goal: String? { if case .bar(let name)? = place { name } else { nil } }
    private var new: some View {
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
    }
}
private struct Lane: View {
    @ObservedObject var m: SettingsModel
    @ObservedObject var carry: Carry
    let side: String, title: String, entries: [SettingsModel.Entry]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink("on_surface_variant"))
            ForEach(entries) { entry in
                if let group = entry.group {
                    GroupBox(m: m, name: group, widgets: entry.widgets, carry: carry).slot("g:" + group, in: carry, radius: 10)
                } else if let widget = entry.widgets.first {
                    Chip(m: m, w: widget, inBar: true, wide: true).slot("w:" + widget, in: carry, radius: 8)
                }
            }
            if entries.isEmpty {
                Text("Drop here").font(.system(size: 12)).foregroundStyle(ink("on_surface/0.35")).frame(maxWidth: .infinity, minHeight: 40).overlay(
                    RoundedRectangle(cornerRadius: 8).strokeBorder(ink("on_surface/0.2"), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            }
            Spacer(minLength: 0)
        }.padding(10).frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading).overlay(
            RoundedRectangle(cornerRadius: 10).strokeBorder(ink("on_surface/0.1"))
        ).stands("lane:" + side, in: carry)
    }
}
private struct GroupBox: View {
    @ObservedObject var m: SettingsModel
    let name: String, widgets: [String]
    /// nil for the picture of it in the hand.
    let carry: Carry?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Symbol(name: "rectangle.3.group", size: 10)
                Text(SettingRow.spoken(name)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer()
            }.foregroundStyle(ink("on_surface_variant")).contentShape(Rectangle()).onTapGesture { m.open("group." + name) }
            ForEach(widgets, id: \.self) { w in
                let chip = Chip(m: m, w: w, inBar: true, wide: true)
                if let carry { chip.slot("w:" + w, in: carry, radius: 8) } else { chip }
            }
            if widgets.isEmpty {
                Text("Drop widgets here").font(.system(size: 11)).foregroundStyle(ink("on_surface/0.4")).frame(maxWidth: .infinity, minHeight: 26)
            }
        }.padding(8).background(ink(carry == nil ? "surface_container_high" : "on_surface/0.05"), in: RoundedRectangle(cornerRadius: 10)).contextMenu {
            Button("Change its look…") { m.open("group." + name) }
            Button("Split up") { withAnimation(.snappy) { m.ungroup(name) } }
            Divider()
            ForEach(SettingsModel.sides, id: \.self) { side in
                Button("Move to \(side)") { withAnimation(.snappy) { m.move("g:" + name, to: .end(side)) } }
            }
            ToOtherBars(m: m, item: "g:" + name)
        }
    }
}
/// The way to another bar without dragging.
private struct ToOtherBars: View {
    let m: SettingsModel, item: String
    var body: some View {
        ForEach(m.config.names.filter { $0 != m.picked }, id: \.self) { name in
            Button("Move to the \(Bars.fullTitle(name).lowercased())") { withAnimation(.snappy) { m.move(item, to: .bar(name)) } }
        }
    }
}
struct Chip: View {
    @ObservedObject var m: SettingsModel
    let w: String, inBar: Bool
    var wide = false
    /// Without its button, for the one in the hand.
    var bare = false
    @State private var over = false
    var body: some View {
        let a = SettingsModel.about(w, m.config)
        HStack(spacing: 8) {
            Symbol(name: a.icon, size: 12).frame(width: 18)
            Text(a.name).lineLimit(1).minimumScaleFactor(0.8).help(a.name)
            if wide { Spacer(minLength: 0) }
            if bare {
                EmptyView()
            } else if inBar {
                Button {
                    withAnimation(.snappy) { m.move("w:" + w, to: .out) }
                } label: {
                    Symbol(name: "xmark", size: 9).frame(width: 16, height: 16).contentShape(Rectangle())
                }.buttonStyle(.plain).opacity(over ? 0.7 : 0).help("Take out of \(m.wordsForBar)")
            } else {
                Button {
                    withAnimation(.snappy) { m.move("w:" + w, to: .end("right")) }
                } label: {
                    Symbol(name: "plus", size: 10).frame(width: 16, height: 16).contentShape(Rectangle())
                }.buttonStyle(.plain).help(m.alsoIn(w).map { "It is in \($0). This puts it in \(m.wordsForBar) too." } ?? "Add to \(m.wordsForBar)")
            }
        }.padding(.horizontal, 10).frame(height: 32).background(ink("surface"), in: RoundedRectangle(cornerRadius: 8)).overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(ink(over ? "primary" : "outline_variant"))
        )
        .contentShape(Rectangle()).onHover { over = $0 }.onTapGesture { m.open("widget." + w) }
        .contextMenu {
            Button("Options…") { m.open("widget." + w) }
            if inBar, m.shown.groupOf[w] == nil { Button("Put in a new group") { withAnimation(.snappy) { m.group(w) } } }
            Divider()
            ForEach(SettingsModel.sides, id: \.self) { s in Button("Move to \(s)") { withAnimation(.snappy) { m.move("w:" + w, to: .end(s)) } } }
            ToOtherBars(m: m, item: "w:" + w)
            if inBar { Button("Take out of \(m.wordsForBar)") { withAnimation(.snappy) { m.move("w:" + w, to: .out) } } }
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
