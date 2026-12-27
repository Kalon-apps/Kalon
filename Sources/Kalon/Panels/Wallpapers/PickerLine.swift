import SwiftUI

/// The quiet line at the bottom: which picture it is and what the keys do, or why a picture could not be used.
struct PickerLine: View {
    @ObservedObject var model: PickerModel
    /// Whether it says what the keys do.
    var hints = true
    /// 0 where a small picker has no room for words. Then only what went wrong is said, over the pictures.
    var height: CGFloat = 32
    /// When it shows. The last picture is the desktop as it will be, and nothing else.
    var modes: [PickerModel.Mode] = [.tiles, .preview]

    var body: some View {
        let keys = hints ? keys : []
        // As much as fits: the last keys go first, then all of them, then which one of how many, and the end of the name.
        ViewThatFits(in: .horizontal) {
            if let problem = model.problem {
                line { Text(problem).font(face(size + 1, .medium)).foregroundStyle(ink("error")).truncationMode(.middle) }
            } else {
                line { name; count; row(keys) }
                line { name; count; row(Array(keys.prefix(3))) }
                line { name; count }
                line { name }
            }
        }.font(face(size)).foregroundStyle(ink("on_surface_variant")).lineLimit(1).frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(modes.contains(model.mode) && (height > 0 || model.problem != nil) ? 1 : 0).animation(Animation(.fade), value: model.mode)
    }
    private var isSmall: Bool { height < 32 }
    private var size: CGFloat { isSmall ? 10 : 11 }
    private func line(@ViewBuilder _ words: () -> some View) -> some View {
        HStack(spacing: 6, content: words).padding(.horizontal, isSmall ? 10 : 16).frame(height: isSmall ? 22 : height)
            .background(ink("surface/0.92"), in: Capsule()).overlay(Capsule().strokeBorder(ink("outline_variant"), lineWidth: 1))
    }
    private var name: some View {
        HStack(spacing: 6) {
            if model.choice.isStarred { Symbol(name: "star.fill", size: size - 1).foregroundStyle(ink("primary")).accessibilityLabel("Favourite") }
            Text(model.choice.chosen.map(Self.title) ?? "").font(face(size + 1, .semibold)).foregroundStyle(ink("on_surface")).truncationMode(.middle)
        }
    }
    private var count: some View {
        let choice = model.choice
        return Text(choice.isNow ? "on your desktop" : "\(choice.index + 1) of \(choice.pictures.count)").monospacedDigit()
    }
    /// "a_close_up_of_leaves.jpg" is "a close up of leaves".
    static func title(_ picture: URL) -> String {
        let name = picture.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
        return name.count > 34 ? name.prefix(20) + "…" + name.suffix(12) : name
    }

    /// One or two keys, and what they do.
    private struct Hint { let keys: [String], words: String }
    private var keys: [Hint] {
        model.mode == .preview
            ? [Hint(keys: ["click"], words: "use it"), Hint(keys: ["← →"], words: "others"), Hint(keys: ["right click", "space"], words: "back")]
            : [
                Hint(keys: ["click"], words: "use it"), Hint(keys: ["right click", "space"], words: "look at it first"), Hint(keys: ["S"], words: "favourite"),
                Hint(keys: ["tab"], words: "another layout"), Hint(keys: [","], words: "settings"), Hint(keys: ["esc"], words: "close"),
            ]
    }
    private func row(_ hints: [Hint]) -> some View {
        ForEach(hints, id: \.words) { hint in
            HStack(spacing: 5) {
                ForEach(hint.keys, id: \.self) {
                    Text($0).font(face(size, .medium)).foregroundStyle(ink("on_surface")).padding(.horizontal, 6).frame(height: 18)
                        .background(ink("on_surface/0.1"), in: RoundedRectangle(cornerRadius: 5))
                }
                Text(hint.words)
            }.padding(.leading, 10)
        }
    }
}
