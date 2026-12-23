import Foundation

struct Workspace: Equatable { var number: Int, name: String, focused: Bool, windows: Int }

/// Whoever keeps the workspaces on this Mac.
protocol WorkspaceKeeper: AnyObject {
    func start(_ heard: @escaping ([Workspace]) -> Void)
    func stop()
    func go(_ place: WorkspacePlace)
}
enum WorkspacePlace: Equatable {
    case number(Int)
    case next, previous, back
}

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
    private var stream: LineProcess?, list: [Workspace] = []
    init(tool: String) { self.tool = tool }

    func start(_ heard: @escaping ([Workspace]) -> Void) {
        let channels = "workspace-bar,layout-changed,windows-changed"
        stream = LineProcess(.init(program: tool, arguments: ["subscribe", channels, "--reconnect", "--format", "ndjson"])) { [weak self] in
            guard let self, let new = Self.read($0, after: list) else { return }
            list = new
            heard(new)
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

    /// What is known after one more message. The one made for bars leaves out apps the person does not want in OmniWM's own bar,
    /// so it only says which workspace is in front, and the other two say how many windows there are.
    static func read(_ line: Data, after old: [Workspace] = []) -> [Workspace]? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? Table, let result = json["result"] as? Table,
            let facts = result["payload"] as? Table
        else { return nil }
        func all(_ places: [Table], windows: (Table, Int) -> Int) -> [Workspace] {
            places.map {
                let number = $0["number"] as? Int ?? 0
                // In the list with "isVisible", "isFocused" is only true while one of its own windows has the keyboard.
                let inFront = $0["isVisible"] as? Bool ?? $0["isFocused"] as? Bool ?? false
                return Workspace(number: number, name: $0["displayName"] as? String ?? "?", focused: inFront, windows: windows($0, number))
            }.sorted { $0.number < $1.number }
        }
        switch result["kind"] as? String {
        case "workspace-bar":
            guard let monitors = facts["monitors"] as? [Table] else { return nil }
            return all(monitors.flatMap { $0["workspaces"] as? [Table] ?? [] }) { place, number in
                old.first { $0.number == number }?.windows ?? (place["windows"] as? [Any])?.count ?? 0
            }
        case "workspaces":
            guard let places = facts["workspaces"] as? [Table] else { return nil }
            return all(places) { place, _ in ["tiled", "floating"].reduce(0) { $0 + (place.get(["counts", $1]) as? Int ?? 0) } }
        case "windows":
            guard let windows = facts["windows"] as? [Table], !old.isEmpty else { return nil }
            let homes = windows.filter { $0["isScratchpad"] as? Bool != true }.compactMap { $0.get(["workspace", "number"]) as? Int }
            return old.map { place in
                var place = place
                place.windows = homes.filter { $0 == place.number }.count
                return place
            }
        default: return nil
        }
    }
}
