import Foundation

struct Workspace: Equatable { var number: Int, name: String, focused: Bool, windows: Int }

/// The window manager's workspaces, as OmniWM reports them.
final class WorkspaceSource: Source {
    static let shared = WorkspaceSource()
    static let tool = "/opt/homebrew/bin/omniwmctl"
    @Published private(set) var list: [Workspace] = []

    private lazy var stream = LineProcess(.init(program: Self.tool, arguments: ["subscribe", "workspace-bar", "--reconnect", "--format", "ndjson"])) {
        [weak self] in self?.read($0)
    }

    override func start() { stream.start() }
    override func stop() { stream.stop() }

    static func go(_ place: String...) { run(tool, ["command", "switch-workspace"] + place) }

    private func read(_ line: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? Table,
            let monitors = json.get(["result", "payload", "monitors"]) as? [Table]
        else { return }
        let new = monitors.flatMap { $0["workspaces"] as? [Table] ?? [] }.map {
            Workspace(
                number: $0["number"] as? Int ?? 0, name: $0["displayName"] as? String ?? "?",
                focused: $0["isFocused"] as? Bool ?? false, windows: ($0["windows"] as? [Any])?.count ?? 0)
        }.sorted { $0.number < $1.number }
        guard new != list else { return }
        list = new
        changed()
    }
}
