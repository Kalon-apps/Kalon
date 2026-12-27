import SwiftUI

/// The row "choice": one of a few. Without words at its left it fills the width, as tabs do.
struct FeedChoice: View {
    struct Item { let text: String, icon: String?, choice: String }
    let text: String, items: [Item], value: String
    /// Any other whole number may be typed, within these.
    var other: ClosedRange<Int>? = nil
    let choose: (String) -> Void
    @State private var wrong = false

    /// Those with a name and something to choose, five at most.
    static func items(_ row: Table) -> [Item] {
        (row["items"] as? [Table] ?? []).compactMap { item in
            guard let text = item["text"] as? String, !text.isEmpty, let choice = item["choice"] as? String else { return nil }
            return Item(text: text, icon: item["icon"] as? String, choice: choice)
        }.prefix(5).map { $0 }
    }

    static func other(_ row: Table) -> ClosedRange<Int>? {
        guard let other = row["other"] as? Table, let least = other["min"] as? Double, let most = other["max"] as? Double, least >= 0, most >= least,
            most <= 1_000_000
        else { return nil }
        return Int(least)...Int(most)
    }
    /// What was typed as it is sent on, or nil when it is no whole number within the limits.
    static func number(_ typed: String, _ limits: ClosedRange<Int>) -> String? {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        guard typed.allSatisfy({ "0123456789".contains($0) }), let number = Int(typed), limits.contains(number) else { return nil }
        return String(number)
    }

    private var tabs: Bool { text.isEmpty }
    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Prompt(now: value, action: choose) { now, ask in
                HStack(spacing: 6) {
                    HStack(spacing: 2) { ForEach(Array(items.enumerated()), id: \.offset) { segment($0.element, on: $0.element.choice == now, ask) } }
                        .padding(2).background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8))
                    if let other {
                        Other(label: text, limits: other, now: now, value: items.contains { $0.choice == now } ? "" : now, wrong: $wrong, ask: ask)
                    }
                }
            }.accessibilityElement(children: .contain).accessibilityLabel(text)
            if wrong, let other {
                Text("Type a number from \(other.lowerBound) to \(other.upperBound).").font(face(11)).foregroundStyle(ink("error"))
            }
        }
    }
    /// The field for any other number. It sends on Return, and by itself after a short rest, so that a button pressed next finds it done.
    private struct Other: View {
        /// `now` is what is chosen, `value` the same when none of the items is it.
        let label: String, limits: ClosedRange<Int>, now: String, value: String
        @Binding var wrong: Bool
        let ask: (String) -> Void
        @State private var typed: String
        @State private var sent: String
        init(label: String, limits: ClosedRange<Int>, now: String, value: String, wrong: Binding<Bool>, ask: @escaping (String) -> Void) {
            (self.label, self.limits, self.now, self.value, self.ask) = (label, limits, now, value, ask)
            _wrong = wrong
            _typed = State(initialValue: value)
            _sent = State(initialValue: value)
        }
        var body: some View {
            TextField("", text: $typed, prompt: Text("Other").foregroundColor(ink("on_surface_variant"))).textFieldStyle(.plain)
                .multilineTextAlignment(.center).font(face(12, .medium)).monospacedDigit().foregroundStyle(ink(wrong ? "error" : "on_surface"))
                .frame(width: 50, height: 26).background(ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink(wrong ? "error" : value.isEmpty ? "none" : "primary"), lineWidth: 1.5))
                .accessibilityLabel("\(label), another number")
                .onSubmit { send() }
                .onChange(of: now) { (typed, sent, wrong) = (value, value, false) }
                .task(id: typed) {
                    guard typed != sent else { return }
                    wrong = false
                    guard !typed.isEmpty, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
                    send()
                }
        }
        private func send() {
            guard typed != sent, !typed.isEmpty else { return }
            guard let number = FeedChoice.number(typed, limits) else { return wrong = true }
            sent = typed
            ask(number)
        }
    }
    private func segment(_ item: Item, on: Bool, _ ask: @escaping (String) -> Void) -> some View {
        Button {
            if !on { ask(item.choice) }
        } label: {
            HStack(spacing: 5) {
                if let icon = item.icon { Symbol(name: icon, size: 12) }
                Text(item.text).font(face(12, .medium)).lineLimit(1).monospacedDigit().frame(minWidth: other == nil ? nil : 18)
            }.padding(.horizontal, 10).frame(maxWidth: tabs ? .infinity : nil).frame(height: tabs ? 26 : 22)
                .foregroundStyle(ink(on ? "on_primary" : "on_surface")).background(ink(on ? "primary" : "none"), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(item.text).accessibilityAddTraits(on ? .isSelected : [])
    }
}
