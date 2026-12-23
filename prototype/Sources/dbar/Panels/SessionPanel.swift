import SwiftUI

/// The ways to leave the Mac. macOS asks once more before anything that closes your apps.
enum SessionPanel: PanelKind {
    static let name = "session", width: CGFloat? = nil
    private static let ways = [
        ("lock.fill", "Lock", "session.lock"), ("moon.fill", "Sleep", "session.sleep"), ("rectangle.portrait.and.arrow.right", "Log out", "session.logout"),
        ("arrow.clockwise", "Restart", "session.restart"), ("power", "Shut down", "session.shutdown"),
    ]
    static func view(_: PanelRequest) -> some View {
        HStack(spacing: 8) {
            ForEach(ways, id: \.2) { icon, title, action in
                Way(icon: icon, title: title, grave: action == "session.shutdown") {
                    (Bridges.current as? PanelApp)?.close()
                    Actions.perform(action)
                }
            }
        }
    }
    private struct Way: View {
        let icon: String, title: String, grave: Bool, action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                VStack(spacing: 9) {
                    Symbol(name: icon, size: 20).frame(height: 24)
                    Text(title).font(face(12, .medium))
                }.frame(width: 84, height: 78).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .foregroundStyle(ink(over ? "on_primary" : "on_surface")).background(
                    ink(over ? grave ? "error" : "primary" : "on_surface/0.07"), in: RoundedRectangle(cornerRadius: Measure.card)
                ).onHover { over = $0 }
        }
    }
}
