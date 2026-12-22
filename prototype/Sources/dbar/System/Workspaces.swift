import Foundation

/// Workspaces (OmniWM).
final class WorkspaceSource: Source {
    static let tool = "/opt/homebrew/bin/omniwmctl"
    private lazy var stream = LineProcess(Self.tool, ["subscribe", "workspace-bar", "--reconnect", "--format", "ndjson"]) { line in
        guard let j = try? JSONSerialization.jsonObject(with: line) as? Table,
              let monitors = j.get(["result", "payload", "monitors"]) as? [Table] else { return }
        let list = monitors.flatMap { $0["workspaces"] as? [Table] ?? [] }.map {
            Workspace(number: $0["number"] as? Int ?? 0, name: $0["displayName"] as? String ?? "?",
                      focused: $0["isFocused"] as? Bool ?? false, windows: ($0["windows"] as? [Any])?.count ?? 0)
        }.sorted { $0.number < $1.number }
        if list != Store.shared.workspaces { Store.shared.workspaces = list; Store.shared.changed(.workspaces) }
    }
    func start() { stream.start() }
    func stop() { stream.stop() }
}
