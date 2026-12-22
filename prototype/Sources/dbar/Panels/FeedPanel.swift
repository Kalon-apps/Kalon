import SwiftUI

/// The rows a script or an extension asked for.
final class FeedModel: ObservableObject {
    static let shared = FeedModel()
    @Published private(set) var rows: [Table] = []
    func load(_ data: Data) { rows = Array((try? JSONSerialization.jsonObject(with: data) as? [Table] ?? [])?.prefix(60) ?? []) }
}

enum FeedPanel: PanelKind {
    static let name = "script"
    static func view(_ request: PanelRequest) -> some View { Details(widget: request.widget, origin: request.trusted ? .person : .stranger) }

    struct Details: View {
        let widget: String, origin: Actions.Origin
        @ObservedObject var model = FeedModel.shared
        var body: some View {
            VStack(alignment: .leading, spacing: 8) { ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in line(row) } }
        }
        @ViewBuilder private func line(_ row: Table) -> some View {
            let text = row["text"] as? String ?? "", given = row["value"] as? Double ?? 0, value = given.isFinite ? min(1, max(0, given)) : 0, action = row["action"] as? String ?? ""
            switch row["type"] as? String {
            case "button": LinkRow(text) { Actions.perform(action, by: origin, widget: widget) }
            case "progress": Heading(text, "\(Int(value * 100))%"); Slide(value: value) { _ in }.allowsHitTesting(false)
            case "slider":
                Heading(text, "")
                Slide(value: value, live: false) { Actions.perform(action.replacingOccurrences(of: "{value}", with: String(format: "%.2f", $0)), by: origin, widget: widget, value: $0) }
            case "note": Text(text).font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            default:
                HStack(spacing: 9) {
                    if let icon = row["icon"] as? String { Symbol(name: icon, size: 13).frame(width: 20) }
                    Text(text); Spacer(); Text(row["detail"] as? String ?? "").foregroundStyle(ink("on_surface_variant")).monospacedDigit()
                }
            }
        }
    }
}
