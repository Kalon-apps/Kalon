import SwiftUI

/// The bars kept under a name: a click switches to one.
struct SavedBarsCard: View {
    @ObservedObject var m: SettingsModel
    /// The bar being named: a saved one, or "" for the one in use.
    @State private var naming: String?
    var body: some View {
        let bars = m.bars
        let names = bars.names
        let current = bars.current
        let changed = bars.changed
        Card(title: "Saved bars") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 14) {
                ForEach(names, id: \.self) { one in tile(one, on: one == current, changed: changed) }
                new
            }.padding(14)
            Text(
                names.isEmpty
                    ? "Save the bar you have now, change it as you like, save that one too, and switch between them here or in the bar’s own menu."
                    : "Each keeps its place, look and widgets. Colours and the rest of your settings stay the same. Right-click for more."
            ).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true).padding(
                [.horizontal, .bottom], 16)
        }
    }

    private func tile(_ name: String, on: Bool, changed: Bool) -> some View {
        VStack(spacing: 7) {
            Button {
                m.bars { try $0.use(name) }
            } label: {
                BarPicture(config: picture(name)).overlay(
                    RoundedRectangle(cornerRadius: 9).strokeBorder(ink(on ? "primary" : "outline_variant"), lineWidth: on ? 2 : 1)
                ).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
            if naming == name {
                NameField(start: name) { new in
                    naming = nil
                    if let new, new != name { m.bars { try $0.rename(name, new) } }
                }
            } else {
                Text(name).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1).frame(height: 22)
            }
            if on, changed { Button("Save the changes") { m.bars { try $0.save(name) } }.controlSize(.small) }
        }.contextMenu {
            Button("Use this bar") { m.bars { try $0.use(name) } }
            Button("Save the bar in use over it") { m.bars { try $0.save(name) } }
            Button("Rename…") { naming = name }
            Divider()
            Button("Move to the Trash") { m.bars { try $0.remove(name) } }
        }
    }
    private var new: some View {
        VStack(spacing: 7) {
            Button {
                naming = ""
            } label: {
                Symbol(name: "plus", size: 16).foregroundStyle(ink("on_surface_variant")).frame(maxWidth: .infinity).frame(height: 74).overlay(
                    RoundedRectangle(cornerRadius: 9).strokeBorder(ink("on_surface/0.3"), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Save this bar")
            if naming == "" {
                NameField(start: "") { name in
                    naming = nil
                    if let name { m.bars { try $0.save(name) } }
                }
            } else {
                Text(m.hasSeveralBars ? "Save these bars" : "Save this bar").font(.system(size: 12)).frame(height: 22)
            }
        }
    }
    private func picture(_ name: String) -> Config {
        let text = try? String(contentsOf: m.dir.appendingPathComponent("bars/\(name).toml"), encoding: .utf8)
        return text.flatMap { try? Toml($0) }.map { Config(user: $0, dir: m.dir) } ?? Config(user: [:], dir: m.dir)
    }
}

/// Return takes the name, Escape or a click elsewhere leaves it.
struct NameField: View {
    let start: String, done: (String?) -> Void
    @State private var text = ""
    @FocusState private var on: Bool
    var body: some View {
        TextField("Name", text: $text).textFieldStyle(.plain).focused($on).font(.system(size: 12)).padding(.horizontal, 8).frame(height: 22)
            .background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 6))
            .onAppear {
                text = start
                on = true
            }
            .onSubmit {
                let name = text.trimmingCharacters(in: .whitespaces)
                done(name.isEmpty ? nil : name)
            }
            .onExitCommand { done(nil) }
            .onChange(of: on) { _, now in if !now { done(nil) } }
    }
}

/// A small screen with this bar on it: its edge, colours, and a mark for each widget.
private struct BarPicture: View {
    let config: Config
    var body: some View {
        BarStrips(config: config).frame(height: 74).background(
            LinearGradient(colors: [ink("primary/0.35"), ink("tertiary/0.22")], startPoint: .topLeading, endPoint: .bottomTrailing)
        ).clipShape(RoundedRectangle(cornerRadius: 9))
    }
}
/// The bars at their edges, for a picture of a screen.
struct BarStrips: View {
    let config: Config
    var body: some View {
        // As on the screen: top and bottom take the whole width, the first at an edge is the outer one.
        VStack(spacing: 0) {
            at("top")
            HStack(spacing: 0) {
                at("left")
                Spacer(minLength: 0)
                at("right", outerLast: true)
            }.frame(maxHeight: .infinity)
            at("bottom", outerLast: true)
        }
    }
    private func at(_ edge: String, outerLast: Bool = false) -> some View {
        let bars = config.barsOn.filter { $0.str("bar", "position") == edge }
        return ForEach(outerLast ? bars.reversed() : bars, id: \.name) { BarStrip(config: $0) }
    }
}
/// One bar in such a picture.
private struct BarStrip: View {
    let config: Config
    var body: some View {
        let upright = ["left", "right"].contains(config.str("bar", "position"))
        let thick = max(9, config.num("bar", "thickness") * 0.36)
        let shape = RoundedRectangle(cornerRadius: config.num("bar", "radius") * 0.4)
        let strip = upright ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        strip {
            marks("left")
            Spacer(minLength: 2)
            marks("center")
            Spacer(minLength: 2)
            marks("right")
        }.padding(upright ? .vertical : .horizontal, 6).frame(width: upright ? thick : nil, height: upright ? nil : thick)
            .background(ink(config.str("bar", "background")).opacity(config.num("bar", "background_opacity")), in: shape)
            .overlay(shape.strokeBorder(ink(config.str("bar", "border"))))
            .padding(upright ? .horizontal : .vertical, config.num("bar", "margin") * 0.5)
            .padding(upright ? .vertical : .horizontal, config.num("bar", "margin_ends") * 0.4)
    }
    private func marks(_ side: String) -> some View {
        let widgets = config.groups(side).flatMap(\.widgets)
        return ForEach(Array(widgets.prefix(7).enumerated()), id: \.offset) { _, name in
            RoundedRectangle(cornerRadius: 1.5).fill(ink(name == "workspaces" ? "primary" : "on_surface/0.55")).frame(width: 5, height: 5)
        }
    }
}
