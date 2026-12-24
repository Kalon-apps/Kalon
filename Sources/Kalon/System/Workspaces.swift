import CoreGraphics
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

/// The workspaces of the window manager when there is one Kalon knows, otherwise the Spaces of macOS.
final class WorkspaceSource: Source {
    static let shared = WorkspaceSource()
    @Published private(set) var list: [Workspace] = []
    /// The displays that one window of Galene covers entirely right now, in the workspace in front there.
    private(set) var covered: Set<CGDirectDisplayID> = []
    private lazy var keeper: WorkspaceKeeper = WindowManager.inUse()?.command.map(ManagedWorkspaces.init) ?? Spaces()
    /// Only Galene can cover a display inside a workspace, and only while it runs. macOS keeps the bar out of its own full screen by itself.
    var tellsWhatIsCovered: Bool { (keeper as? ManagedWorkspaces)?.isGalene == true && WindowManager.running.contains(where: WindowManager.isGalene) }

    override func start() {
        (keeper as? ManagedWorkspaces)?.covers = { [weak self] in self?.cover($0) }
        keeper.start { [weak self] new in
            guard let self, new != list else { return }
            list = new
            changed()
        }
    }
    override func stop() {
        keeper.stop()
        cover([])
    }
    /// Galene has just started, so there is somebody to listen to again without waiting for the next try.
    func listenAgain() {
        guard running else { return }
        stop()
        start()
    }
    func cover(_ displays: Set<CGDirectDisplayID>) {
        guard displays != covered else { return }
        covered = displays
        changed()
    }
    static func go(_ place: WorkspacePlace) { shared.keeper.go(place) }
}

/// Galene and OmniWM speak the same language, and report every change by themselves.
final class ManagedWorkspaces: WorkspaceKeeper {
    private let tool: String
    private var stream: LineProcess?, list: [Workspace] = [], apps: AppWatch?
    var covers: (Set<CGDirectDisplayID>) -> Void = { _ in }
    init(tool: String) { self.tool = tool }
    var isGalene: Bool { tool.hasSuffix("/galenectl") }

    func start(_ heard: @escaping ([Workspace]) -> Void) {
        let channels = "workspace-bar,layout-changed,windows-changed"
        stream = LineProcess(.init(program: tool, arguments: ["subscribe", channels, "--reconnect", "--format", "ndjson"], environment: SpareMemory.environment)) { [weak self] in
            guard let self else { return }
            if let displays = Self.covered($0) { covers(displays) }
            guard let new = Self.read($0, after: list) else { return }
            list = new
            heard(new)
        }
        // A window manager that is gone says nothing any more, and the bar must not stay away because of it.
        stream?.finished = { [weak self] in self?.covers([]) }
        apps = AppWatch(ended: { [weak self] in if $0.contains(where: WindowManager.isOne) { self?.covers([]) } })
        stream?.start()
    }
    func stop() {
        apps = nil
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

    /// The displays that a window covers, when the message says so. An older version does not know the word, and then it is none.
    static func covered(_ line: Data) -> Set<CGDirectDisplayID>? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? Table, json.get(["result", "kind"]) as? String == "windows",
            let windows = json.get(["result", "payload", "windows"]) as? [Table]
        else { return nil }
        let places = windows.filter { $0["coversDisplay"] as? Bool == true }.compactMap { $0.get(["display", "id"]) as? String }
        return Set(places.compactMap { $0.split(separator: ":").last.flatMap { CGDirectDisplayID($0) } })
    }

    /// What is known after one more message. The one made for bars leaves out apps the person does not want in such a list,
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
