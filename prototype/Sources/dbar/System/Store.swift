import AppKit
import CoreAudio

enum Topic: String, CaseIterable { case workspaces, music, battery, wifi, bluetooth, volume, app, clock, script, tray, brightness, privacy }

struct Workspace: Equatable { var number: Int; var name: String; var focused: Bool; var windows: Int }
struct Music { var title = "", artist = "", album = "", bundle = "", playing = false, duration = 0.0, elapsed = 0.0, stamp = Date(), art: NSImage?
    func position(_ now: Date) -> Double { min(duration, elapsed + (playing ? now.timeIntervalSince(stamp) : 0)) }
}
struct Battery { var percent = 0, charging = false, plugged = false, minutes = -1 }
struct Wifi { var on = false, connected = false, name: String?, rssi = 0, rate = 0.0 }
struct BTDevice: Identifiable { var id: String; var name: String; var connected: Bool; var battery: Int? }
struct Privacy: Equatable { var mic: [String] = [], camera = false }
struct Input: Identifiable, Equatable { var id: AudioObjectID; var name: String }
/// The microphone itself: which one, how loud, muted or not.
struct Mic: Equatable { var inputs: [Input] = [], current: AudioObjectID = 0, level: Float?, muted: Bool? }
struct ScriptOutput { var text = "", icon: String?, color: String?, panel: [Table] = [], problem: String? }

/// Everything the bar knows. Sources write here; widgets and panels read.
final class Store: ObservableObject {
    static let shared = Store()
    @Published var workspaces: [Workspace] = []
    @Published var music: Music?
    @Published var battery: Battery?
    @Published var wifi = Wifi()
    @Published var btOn = false
    @Published var btDevices: [BTDevice] = []
    @Published var volume: Float = 0
    @Published var muted = false
    @Published var privacy = Privacy()
    @Published var mic = Mic()
    @Published var brightness: Float = 0
    @Published var app: NSRunningApplication?
    @Published var scripts: [String: ScriptOutput] = [:]
    @Published var tray: [TrayItem] = []
    var listener: (Topic) -> Void = { _ in }
    func changed(_ t: Topic) { listener(t) }
    /// The looks, palettes and extensions that come with dbar live in the settings app.
    static let shelf: URL = {
        let own = Bundle.main.resourceURL!.appendingPathComponent("store")
        return FileManager.default.fileExists(atPath: own.path) ? own : Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("dbar Settings.app/Contents/Resources/store")
    }()
    /// Copies something from the shelf to the settings folder if it is not there yet. false when there is no such thing.
    @discardableResult static func fetch(_ p: String, into dir: URL) -> Bool {
        let to = dir.appendingPathComponent(p), f = FileManager.default; if p.contains("..") { return false }; if f.fileExists(atPath: to.path) { return true }
        try? f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); return (try? f.copyItem(at: shelf.appendingPathComponent(p), to: to)) != nil
    }
}

protocol Source: AnyObject { func start(); func stop() }
