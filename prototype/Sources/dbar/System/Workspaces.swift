import Foundation

struct Workspace: Equatable { var number: Int, name: String, focused: Bool, windows: Int }

/// Whoever keeps the workspaces on this Mac.
protocol WorkspaceKeeper: AnyObject {
    func start(_ heard: @escaping ([Workspace]) -> Void)
    func stop()
    func go(_ place: WorkspacePlace)
}
enum WorkspacePlace: Equatable { case number(Int), next, previous, back }

/// The workspaces of the window manager when there is one dbar knows, otherwise the Spaces of macOS.
final class WorkspaceSource: Source {
    static let shared = WorkspaceSource()
    @Published private(set) var list: [Workspace] = []
    private lazy var keeper: WorkspaceKeeper = OmniWM.tool.map(OmniWM.init) ?? Spaces()

    override func start() {
        keeper.start { [weak self] new in
            guard let self, new != list else { return }
            list = new
            changed()
        }
    }
    override func stop() { keeper.stop() }
    static func go(_ place: WorkspacePlace) { shared.keeper.go(place) }
}

/// OmniWM reports every change by itself.
final class OmniWM: WorkspaceKeeper {
    static var tool: String? { ["/opt/homebrew/bin/omniwmctl", "/usr/local/bin/omniwmctl"].first(where: FileManager.default.isExecutableFile) }
    private let tool: String
    private var stream: LineProcess?
    init(tool: String) { self.tool = tool }

    func start(_ heard: @escaping ([Workspace]) -> Void) {
        stream = LineProcess(.init(program: tool, arguments: ["subscribe", "workspace-bar", "--reconnect", "--format", "ndjson"])) {
            if let list = Self.read($0) { heard(list) }
        }
        stream?.start()
    }
    func stop() {
        stream?.stop()
        stream = nil
    }
    func go(_ place: WorkspacePlace) {
        let words =
            switch place {
            case .number(let number): ["anywhere", "\(number)"]
            case .next: ["next"]
            case .previous: ["prev"]
            case .back: ["back-and-forth"]
            }
        run(tool, ["command", "switch-workspace"] + words)
    }

    static func read(_ line: Data) -> [Workspace]? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? Table,
            let monitors = json.get(["result", "payload", "monitors"]) as? [Table]
        else { return nil }
        return monitors.flatMap { $0["workspaces"] as? [Table] ?? [] }.map {
            Workspace(
                number: $0["number"] as? Int ?? 0, name: $0["displayName"] as? String ?? "?",
                focused: $0["isFocused"] as? Bool ?? false, windows: ($0["windows"] as? [Any])?.count ?? 0)
        }.sorted { $0.number < $1.number }
    }
}
