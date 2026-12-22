import Foundation

/// Runs only the sources that something on screen needs.
final class Sources {
    static let shared = Sources()
    private let all: [Topic: Source] = [.workspaces: WorkspaceSource(), .music: MusicSource(), .battery: BatterySource(), .wifi: WifiSource.shared,
        .bluetooth: BluetoothSource.shared, .volume: VolumeSource.shared, .app: AppSource(), .clock: ClockSource(), .brightness: BrightnessSource.shared, .tray: TraySource.shared, .privacy: PrivacySource.shared]
    private var active: Set<Topic> = [], own: [String: (source: Source, recipe: String)] = [:]
    private(set) var wanted: Set<Topic> = []
    private var running: [String: Source] = [:]
    func use(_ topics: Set<Topic>, config: Config, restart: Bool = false) {
        wanted = topics; apply(topics)
        var next: [String: (source: Source, recipe: String)] = [:]
        for n in Set(config.widgets) {
            // Changing how something looks must not restart it: only a different recipe does.
            let type = config.type(n), e = type == "extension" ? Extension.installed(n, config.dir) : nil
            guard type == "script" || e != nil else { continue }
            let recipe = e.map { TomlEdit.literal(ExtensionSource($0, config: config).values) + $0.version + $0.permissions.joined() } ?? ["run", "every", "stream"].map { TomlEdit.literal(config.own(n, $0) ?? "") }.joined()
            if let o = own[n], o.recipe == recipe, !restart { next[n] = o; own[n] = nil; continue }
            next[n] = (e.map { ExtensionSource($0, config: config) } ?? ScriptSource(name: n, config: config), recipe)
        }
        own.values.forEach { $0.source.stop() }
        let fresh = next.filter { running[$0.key] !== $0.value.source }
        own = next; running = next.mapValues(\.source); fresh.values.forEach { $0.source.start() }
    }
    func borrow(_ extra: Set<Topic>) { apply(wanted.union(extra)) }
    func refresh(script: String) { (own[script]?.source as? ScriptSource)?.tick() }
    func send(_ widget: String, _ name: String, _ value: Double?) { (own[widget]?.source as? ExtensionSource)?.send(name, value) }
    private func apply(_ t: Set<Topic>) {
        for x in active.subtracting(t) { all[x]?.stop() }
        for x in t.subtracting(active) { all[x]?.start() }
        active = t
    }
    func stopAll() { apply([]); own.values.forEach { $0.source.stop() }; own = [:]; running = [:] }
}
