import SwiftUI

/// The first page while its buttons are being arranged: they are dragged, resized and taken away where they stand, and below are the others.
struct EditButtons: View {
    @ObservedObject var buttons = ControlButtons.shared
    @FocusState private var chosen: String?
    var body: some View {
        HStack {
            Text("Edit Buttons").font(face(17, .bold))
            Spacer()
            Button {
                buttons.editing = false
            } label: {
                Text("Done").fontWeight(.semibold).padding(.horizontal, 14).frame(height: 28).foregroundStyle(ink("on_primary")).background(
                    ink("primary"), in: Capsule()
                ).contentShape(Capsule())
            }.buttonStyle(Pressed())
        }.frame(minHeight: 32)
        if buttons.order.list.isEmpty {
            note("There are no buttons. Add one below.").frame(maxWidth: .infinity, minHeight: 58)
        } else {
            note("Drag to move. Click to change the size.").padding(.bottom, 2)
            Arranging(list: buttons.order.list) { new in
                buttons.change { $0.arrange(new) }
            } held: { name in
                if let item = item(name) { EditTile(item: item, small: buttons.order.isSmall(name), isHeld: true) }
            } content: { shown, carry in
                ButtonGrid(spacing: Measure.gap) {
                    ForEach(shown, id: \.self) { name in
                        if let item = item(name) { tile(item).slot(name, in: carry, radius: Measure.card).buttonWidth(small: buttons.order.isSmall(name)) }
                    }
                }
            }
        }
        if !buttons.others.isEmpty {
            Caption("Add").padding(.top, 4)
            Flow(spacing: 7) { ForEach(buttons.others, id: \.self) { name in if let item = item(name) { chip(item) } } }
        }
    }
    private func item(_ name: String) -> Shortcut? { Shortcut.find(name, in: buttons.folder) }
    private func note(_ words: String) -> some View { Text(words).font(face(11)).foregroundStyle(ink("on_surface_variant")) }
    /// The keys work on the one that is chosen with Tab, an arrow or a click.
    private func keys(_ view: some View, _ name: String, radius: CGFloat) -> some View {
        view.focusable(interactions: .edit).focused($chosen, equals: name).focusEffectDisabled()
            .overlay { if chosen == name { RoundedRectangle(cornerRadius: radius + 3).strokeBorder(ink("primary"), lineWidth: 2).padding(-4).allowsHitTesting(false) } }
            .onKeyPress(phases: [.down, .repeat]) { press in
                guard let next = buttons.press(press.key, press.modifiers, on: name) else { return .ignored }
                chosen = next
                return .handled
            }
    }

    private func tile(_ item: Shortcut) -> some View {
        let small = buttons.order.isSmall(item.id)
        func resize(_ small: Bool) { buttons.change { $0.resize(item.id, small: small) } }
        func move(_ step: Int) { buttons.change { $0.move(item.id, by: step) } }
        func remove() { buttons.change { $0.remove(item.id) } }
        let tile = Live(item.needs) { EditTile(item: item, small: small) }.onTapGesture { resize(!small) }
            .contextMenu {
                Picker("Size", selection: Binding(get: { small }, set: resize)) {
                    Text("Small").tag(true)
                    Text("Medium").tag(false)
                }.pickerStyle(.inline)
                Divider()
                Button("Remove", action: remove)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(item.title).accessibilityValue(small ? "Small" : "Medium").accessibilityAddTraits(.isButton)
            .accessibilityAction { resize(!small) }
            .accessibilityAction(named: "Move Left") { move(-1) }.accessibilityAction(named: "Move Right") { move(1) }
            .accessibilityAction(named: "Remove", remove)
        return keys(tile, item.id, radius: Measure.card).overlay(alignment: .topLeading) {
            Button(action: remove) {
                Symbol(name: "minus", size: 9).fontWeight(.bold).frame(width: 20, height: 20).foregroundStyle(ink("surface")).background(ink("on_surface"), in: Circle())
                    .padding(4).contentShape(Circle())
            }.buttonStyle(Pressed(depth: 0.85)).offset(x: -10, y: -10).help("Remove \(item.title)").accessibilityLabel("Remove \(item.title)")
        }
    }
    private func chip(_ item: Shortcut) -> some View {
        func add() { buttons.change { $0.add(item.id) } }
        let chip = Button(action: add) {
            HStack(spacing: 7) {
                FeedPanel.Picture(name: item.state().icon, widget: item.id, size: 11).frame(width: 16)
                Text(item.title)
                Symbol(name: "plus", size: 9).opacity(0.7)
            }.font(face(12, .medium)).padding(.horizontal, 11).frame(height: 30).background(ink("on_surface/0.07"), in: Capsule()).contentShape(Capsule())
        }.buttonStyle(Pressed()).help("Add \(item.title)").accessibilityLabel("Add \(item.title)")
        return keys(chip, item.id, radius: 15)
    }
}

/// A button as it will look, which does nothing but be moved.
private struct EditTile: View {
    let item: Shortcut, small: Bool
    var isHeld = false
    var body: some View {
        ShortcutTile(item: item, now: item.state(), words: !small)
            .background(ink(isHeld ? "surface_container_high" : "none"), in: RoundedRectangle(cornerRadius: Measure.card))
    }
}
