import SwiftUI

/// The row "choice": one of a few. Without words at its left it fills the width, as tabs do.
struct FeedChoice: View {
    struct Item { let text: String, icon: String?, choice: String }
    let text: String, items: [Item], value: String, choose: (String) -> Void

    /// Those with a name and something to choose, five at most.
    static func items(_ row: Table) -> [Item] {
        (row["items"] as? [Table] ?? []).compactMap { item in
            guard let text = item["text"] as? String, !text.isEmpty, let choice = item["choice"] as? String else { return nil }
            return Item(text: text, icon: item["icon"] as? String, choice: choice)
        }.prefix(5).map { $0 }
    }

    private var tabs: Bool { text.isEmpty }
    var body: some View {
        Prompt(now: value, action: choose) { now, ask in
            HStack(spacing: 2) { ForEach(Array(items.enumerated()), id: \.offset) { segment($0.element, on: $0.element.choice == now, ask) } }
        }.padding(2).background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8)).accessibilityElement(children: .contain).accessibilityLabel(text)
    }
    private func segment(_ item: Item, on: Bool, _ ask: @escaping (String) -> Void) -> some View {
        Button {
            if !on { ask(item.choice) }
        } label: {
            HStack(spacing: 5) {
                if let icon = item.icon { Symbol(name: icon, size: 12) }
                Text(item.text).font(face(12, .medium)).lineLimit(1)
            }.padding(.horizontal, 10).frame(maxWidth: tabs ? .infinity : nil).frame(height: tabs ? 26 : 22)
                .foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(ink(on ? "primary" : "none"), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(item.text).accessibilityAddTraits(on ? .isSelected : [])
    }
}
