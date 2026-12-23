import SwiftUI

/// The quiet line at the bottom: which picture it is and what the keys do, or why a picture could not be used.
struct PickerLine: View {
    @ObservedObject var model: PickerModel
    /// Whether it says what the keys do.
    var hints = true

    var body: some View {
        HStack(spacing: 16) {
            if let problem = model.problem {
                Text(problem).font(face(12, .medium)).foregroundStyle(ink("error"))
            } else {
                name
                switch model.mode {
                case _ where !hints: EmptyView()
                case .preview:
                    hint(["click"], "use it")
                    hint(["← →"], "others")
                    hint(["right click", "space"], "back")
                default:
                    hint(["click"], "use it")
                    hint(["right click", "space"], "look at it first")
                    hint(["S"], "favourite")
                    hint(["tab"], "another layout")
                    hint([","], "settings")
                    hint(["esc"], "close")
                }
            }
        }.font(face(11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(height: 32)
            .background(ink("surface/0.92"), in: Capsule()).overlay(Capsule().strokeBorder(ink("outline_variant"), lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The last picture is the desktop as it will be, and nothing else.
            .opacity(model.mode == .taking || model.mode == .gone ? 0 : 1).animation(Animation(.fade), value: model.mode)
    }
    private var name: some View {
        let choice = model.choice
        return HStack(spacing: 6) {
            if choice.isStarred { Symbol(name: "star.fill", size: 10).foregroundStyle(ink("primary")).accessibilityLabel("Favourite") }
            Text(choice.chosen.map(Self.title) ?? "").font(face(12, .semibold)).foregroundStyle(ink("on_surface"))
            Text(choice.isNow ? "on your desktop" : "\(choice.index + 1) of \(choice.pictures.count)").monospacedDigit()
        }
    }
    /// "a_close_up_of_leaves.jpg" is "a close up of leaves".
    static func title(_ picture: URL) -> String {
        let name = picture.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
        return name.count > 34 ? name.prefix(20) + "…" + name.suffix(12) : name
    }
    /// One or two keys, and what they do.
    private func hint(_ keys: [String], _ words: String) -> some View {
        HStack(spacing: 5) {
            ForEach(keys, id: \.self) {
                Text($0).font(face(11, .medium)).foregroundStyle(ink("on_surface")).padding(.horizontal, 6).frame(height: 18)
                    .background(ink("on_surface/0.1"), in: RoundedRectangle(cornerRadius: 5))
            }
            Text(words)
        }
    }
}
