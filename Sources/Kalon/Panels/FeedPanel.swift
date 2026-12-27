import SwiftUI

/// The rows a script or an extension asked for.
final class FeedModel: ObservableObject {
    static let shared = FeedModel()
    @Published private(set) var rows: [Table] = []
    /// Whose rows these are, which decides what their buttons may do.
    private(set) var origin = Actions.Origin.stranger
    /// The last screenshot and the last film, "shot" and "film", when its extension may record. The bar says where they are, never a row.
    private(set) var files: [String: String] = [:]
    func load(_ data: Data, trusted: Bool, files: [String: String] = [:]) {
        origin = trusted ? .person : .stranger
        self.files = files
        rows = Array((try? JSONSerialization.jsonObject(with: data) as? [Table] ?? [])?.prefix(60) ?? [])
    }
}

enum FeedPanel: PanelKind {
    static let name = "script", width: CGFloat? = 300
    static func view(_ request: PanelRequest) -> some View { Details(widget: request.widget) }

    /// Each row by what it does, not by where it stands: a field keeps what is being typed when rows arrive above it.
    static func named(_ rows: [Table]) -> [(name: String, row: Table)] {
        var times: [String: Int] = [:]
        return rows.map { row in
            let name = "\(row["type"] as? String ?? "") \(row["action"] as? String ?? "")"
            times[name, default: 0] += 1
            return ("\(name) \(times[name]!)", row)
        }
    }

    /// Only from the extension's own folder.
    static func picture(_ name: String, of widget: String, in folder: URL) -> NSImage? {
        guard name.hasSuffix(".svg") || name.hasSuffix(".png"), let name = Shelf.safe(name), let widget = Shelf.safe(widget) else { return nil }
        let own = folder.appendingPathComponent("extensions/\(widget)").real
        let file = own.appendingPathComponent(name).real
        return file.path.hasPrefix(own.path + "/") ? NSImage(contentsOf: file) : nil
    }

    /// The type of a "text" row: size = "big" for what is read first, "small" for the details.
    static func font(_ size: String?) -> Font { size == "big" ? face(20) : face(size == "small" ? 11 : 13) }

    /// A strong line with an icon begins a new part.
    static func begins(_ row: Table) -> Bool { row["strong"] as? Bool == true && row["icon"] != nil }

    struct Details: View {
        let widget: String
        @ObservedObject var model = FeedModel.shared
        private var origin: Actions.Origin { model.origin }
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(FeedPanel.named(model.rows), id: \.name) {
                    line($0.row).padding(.top, FeedPanel.begins($0.row) && $0.name != FeedPanel.named(model.rows).first?.name ? 8 : 0)
                }
            }.scrollsWhenTall()
        }
        @ViewBuilder private func line(_ row: Table) -> some View {
            let text = row["text"] as? String ?? ""
            let given = row["value"] as? Double ?? 0
            let value = given.isFinite ? min(1, max(0, given)) : 0
            let action = row["action"] as? String ?? ""
            let centered = row["align"] as? String == "center"
            switch row["type"] as? String {
            case "button": LinkRow(text) { Actions.perform(action, by: origin, widget: widget) }
            case "progress":
                let detail = row["detail"] as? String ?? "\(Int(value * 100))%"
                if !text.isEmpty || !detail.isEmpty { Heading(text, detail, strong: row["detail"] == nil) }
                Slide(value: value, color: row["color"] as? String ?? "primary") { _ in }.allowsHitTesting(false)
            case "slider":
                Heading(text, "")
                Slide(value: value, live: false) {
                    Actions.perform(
                        action.replacingOccurrences(of: "{value}", with: String(format: "%.2f", $0)), by: origin, widget: widget, value: .number($0))
                }
            case "input": Input(hint: text) { Actions.perform(action, by: origin, widget: widget, value: .text($0)) }
            case "buttons": Buttons(items: row["items"] as? [Table] ?? [], small: row["small"] as? Bool == true) { Actions.perform($0, by: origin, widget: widget) }
            case "check": Check(text: text, on: given != 0) { Actions.perform(action, by: origin, widget: widget) }
            case "switch":
                HStack(spacing: 9) {
                    if let icon = row["icon"] as? String { Picture(name: icon, widget: widget).frame(width: 20) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(text)
                        if let note = row["note"] as? String { Text(note).font(face(11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    Text(row["detail"] as? String ?? "").foregroundStyle(ink("on_surface_variant"))
                    Switch(on: given != 0, label: text) {
                        Actions.perform(action, by: origin, widget: widget, value: (row["choice"] as? String).map { .text($0) })
                    }
                }
            case "choice" where !FeedChoice.items(row).isEmpty:
                HStack(spacing: 9) {
                    if !text.isEmpty {
                        if let icon = row["icon"] as? String { Picture(name: icon, widget: widget).frame(width: 20) }
                        Text(text).lineLimit(1)
                        Spacer(minLength: 6)
                    }
                    FeedChoice(text: text, items: FeedChoice.items(row), value: row["value"] as? String ?? "", other: FeedChoice.other(row)) {
                        Actions.perform(action, by: origin, widget: widget, value: .text($0))
                    }
                }
            case "picture":
                if let file = FeedPicture.File(row["name"] as? String ?? "", of: widget) {
                    FeedPicture(
                        file: file, text: text, press: action.isEmpty ? nil : { Actions.perform(action, by: origin, widget: widget) },
                        real: FeedPicture.real(row["drag"] as? String, file, model.files))
                }
            case "note":
                Text(text).font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(centered ? .center : .leading).frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            case "text" where centered:
                Text(text).font(FeedPanel.font(row["size"] as? String)).monospacedDigit()
                    .fontWeight(row["strong"] as? Bool == true ? .semibold : .regular).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
            default:
                HStack(spacing: 9) {
                    if let icon = row["icon"] as? String { Picture(name: icon, widget: widget).frame(width: 20) }
                    Text(text).fontWeight(row["strong"] as? Bool == true ? .semibold : .regular).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text(row["detail"] as? String ?? "").foregroundStyle(ink("on_surface_variant")).monospacedDigit()
                }.font(FeedPanel.font(row["size"] as? String))
            }
        }
    }
    /// One of Apple's symbols, or a picture the extension brought along, such as "logo.svg", in the colour of the text.
    struct Picture: View {
        let name: String, widget: String
        var size: CGFloat = 13
        var body: some View {
            if let own = FeedPanel.picture(name, of: widget, in: Skin.config.dir) {
                Image(nsImage: own).renderingMode(.template).resizable().scaledToFit().frame(width: size + 3, height: size + 3)
            } else {
                Symbol(name: name, size: size)
            }
        }
    }
    /// Several side by side: an icon over its name, or small ones with the name only as a hint.
    private struct Buttons: View {
        let items: [Table], small: Bool, press: (String) -> Void
        var body: some View {
            HStack(spacing: small ? 6 : 8) {
                ForEach(Array(items.prefix(5).enumerated()), id: \.offset) { _, item in
                    let text = item["text"] as? String ?? "", color = item["color"] as? String
                    Button {
                        press(item["action"] as? String ?? "")
                    } label: {
                        VStack(spacing: 6) {
                            Symbol(name: item["icon"] as? String ?? "circle", size: small ? 13 : 19)
                            if !small { Text(text).font(face(11, .medium)).lineLimit(1) }
                        }.frame(maxWidth: .infinity).frame(height: small ? 30 : 60)
                            .foregroundStyle(ink(color == nil ? "on_surface" : "surface"))
                            .background(ink(color ?? "on_surface/0.08"), in: RoundedRectangle(cornerRadius: small ? 8 : 12)).contentShape(Rectangle())
                    }.buttonStyle(Pressed()).help(text).accessibilityLabel(text)
                }
            }
        }
    }
    /// Sends what was typed when return is pressed.
    private struct Input: View {
        let hint: String, send: (String) -> Void
        @State private var text = ""
        var body: some View {
            TextField(hint, text: $text).textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 30).background(
                ink("on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8)
            )
            .onSubmit {
                let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !typed.isEmpty {
                    send(String(typed.prefix(2000)))
                    text = ""
                }
            }
        }
    }
    private struct Check: View {
        let text: String, on: Bool, press: () -> Void
        var body: some View {
            Button(action: press) {
                HStack(alignment: .top, spacing: 9) {
                    Symbol(name: on ? "checkmark.circle.fill" : "circle", size: 14).foregroundStyle(ink(on ? "primary" : "on_surface_variant")).frame(
                        width: 20, height: 17)
                    Text(text).strikethrough(on).foregroundStyle(ink(on ? "on_surface_variant" : "on_surface")).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
