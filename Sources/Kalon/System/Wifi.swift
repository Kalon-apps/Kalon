import AppKit
import CoreLocation
import CoreWLAN

struct Wifi: Equatable { var on = false, connected = false, name: String?, signal = 0, speed = 0.0 }

struct WifiNetwork: Identifiable, Equatable {
    let name: String, signal: Int, locked: Bool, known: Bool
    var id: String { name }

    /// The best eight of all that was heard: known ones first, then by strength.
    static func list(_ heard: [WifiSender], known: Set<String>) -> [WifiNetwork] {
        let best = heard.reduce(into: [String: WifiSender]()) { all, sender in
            if let name = sender.name, !name.isEmpty, sender.signal > all[name]?.signal ?? -200 { all[name] = sender }
        }
        let all = best.map { WifiNetwork(name: $0, signal: $1.signal, locked: $1.locked, known: known.contains($0)) }
        return Array(all.sorted { ($0.known ? 0 : 1, -$0.signal) < ($1.known ? 0 : 1, -$1.signal) }.prefix(8))
    }
}

/// One sender the radio heard. Several may belong to the same network, and macOS may keep the name to itself.
struct WifiSender { let name: String?, signal: Int, locked: Bool }

/// The Wi-Fi radio of this Mac. Tests have a made-up one.
struct WifiRadio {
    private static var device: CWInterface? { CWWiFiClient.shared().interface() }
    /// Tells this one about every change, or nobody.
    var tell: (CWEventDelegate?) -> Void = { ear in
        let client = CWWiFiClient.shared()
        client.delegate = ear
        guard ear != nil else {
            try? client.stopMonitoringAllEvents()
            return
        }
        for event: CWEventType in [.powerDidChange, .ssidDidChange, .linkDidChange, .linkQualityDidChange] { try? client.startMonitoringEvent(with: event) }
    }
    var now: () -> Wifi? = {
        guard let device else { return nil }
        let on = device.powerOn()
        let speed = on ? device.transmitRate() : 0
        return Wifi(on: on, connected: speed > 0, name: device.ssid(), signal: device.rssiValue(), speed: speed)
    }
    /// The names of the networks this Mac has joined before.
    var known: () -> Set<String> = { Set(device?.configuration()?.networkProfiles.compactMap { ($0 as? CWNetworkProfile)?.ssid } ?? []) }
    /// What macOS still knows from its last search. It answers at once, also during a search.
    var remembered: () -> [WifiSender] = { device?.cachedScanResults()?.map(WifiSender.init) ?? [] }
    /// Takes a few seconds, because the radio listens on each channel in turn. `nil` when it fails.
    var search: () -> [WifiSender]? = { try? device?.scanForNetworks(withName: nil).map(WifiSender.init) }
}
extension WifiSender {
    init(_ heard: CWNetwork) { self.init(name: heard.ssid, signal: heard.rssiValue, locked: !heard.supportsSecurity(.none)) }
}

final class WifiSource: Source {
    static let shared = WifiSource()
    @Published private(set) var wifi = Wifi()
    /// The best networks within reach. Empty until `look` is called, and while macOS keeps their names to itself.
    @Published private(set) var around: [WifiNetwork] = []
    @Published private(set) var looking = false
    /// What went wrong while joining.
    @Published private(set) var trouble: String?
    private lazy var ear = Ear { [weak self] in self?.read() }
    private let client = CWWiFiClient.shared()
    var radio = WifiRadio()

    /// The first question takes a while, whichever it is.
    static func wake() { _ = CWWiFiClient.shared().interface()?.powerOn() }

    override func start() {
        radio.tell(ear)
        read()
    }
    override func stop() {
        radio.tell(nil)
        around = []
    }

    func toggle() { if let wifi = client.interface() { try? wifi.setPower(!wifi.powerOn()) } }
    /// Shows what macOS still knows from its last search, and searches again behind it.
    func look() {
        guard wifi.on else { return }
        if around.isEmpty {
            ask {
                $0.remembered()
            } then: {
                // The search may have been faster.
                if self.around.isEmpty { self.show($0) }
            }
        }
        guard !looking else { return }
        looking = true
        ask {
            $0.search()
        } then: {
            self.show($0)
            self.looking = false
        }
    }
    private func ask(_ question: @escaping (WifiRadio) -> [WifiSender]?, then: @escaping ([WifiNetwork]?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [radio] in
            let list = question(radio).map { WifiNetwork.list($0, known: radio.known()) }
            DispatchQueue.main.async { then(list) }
        }
    }
    /// Those already shown keep their order, so that a little more or less signal moves nothing under the pointer.
    /// A search that failed changes nothing.
    private func show(_ list: [WifiNetwork]?) {
        guard running, let list else { return }
        let stay = around.compactMap { old in list.first { $0.id == old.id } }
        var next = stay.makeIterator()
        let new = list.map { one in stay.contains { $0.id == one.id } ? next.next()! : one }
        if new != around { around = new }
    }
    /// Without a password, macOS uses the one it remembers.
    func join(_ name: String, password: String?) {
        guard let radio = client.interface(), let device = radio.interfaceName else { return }
        trouble = nil
        looking = true
        DispatchQueue.global().async {
            var problem: String?
            if let password {
                do {
                    guard let network = try radio.scanForNetworks(withName: name).first else { throw CocoaError(.fileNoSuchFile) }
                    try radio.associate(to: network, password: password.isEmpty ? nil : password)
                } catch { problem = "Could not join \(name)." + (password.isEmpty ? "" : " Is the password right?") }
            } else {
                let join = Process()
                let said = Pipe()
                join.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
                join.arguments = ["-setairportnetwork", device, name]
                join.standardOutput = said
                if (try? join.run()) != nil, !said.fileHandleForReading.readDataToEndOfFile().isEmpty { problem = "Could not join \(name)." }  // it only speaks when it fails
            }
            DispatchQueue.main.async {
                self.looking = false
                self.trouble = problem
                self.read()
            }
        }
    }
    /// macOS reveals the network's name only to apps that may know where you are.
    func askForName() { ear.ask() }
    var mayKnowNames: Bool { ear.allowed }

    private func read() {
        guard let new = radio.now() else { return }
        guard new != wifi else { return }
        wifi = new
        changed()
    }

    /// Receives what macOS says about Wi-Fi, on whichever thread it chooses.
    private final class Ear: NSObject, CWEventDelegate, CLLocationManagerDelegate {
        private let heard: () -> Void, location = CLLocationManager()
        init(_ heard: @escaping () -> Void) {
            self.heard = heard
            super.init()
            location.delegate = self
        }
        private func pass() { DispatchQueue.main.async(execute: heard) }
        var allowed: Bool { location.authorizationStatus == .authorizedAlways }
        func ask() {
            if location.authorizationStatus == .notDetermined {
                location.requestWhenInUseAuthorization()
            } else {
                SystemSettings.open("com.apple.preference.security?Privacy_LocationServices")
            }
        }
        func powerStateDidChangeForWiFiInterface(withName: String) { pass() }
        func ssidDidChangeForWiFiInterface(withName: String) { pass() }
        func linkDidChangeForWiFiInterface(withName: String) { pass() }
        func linkQualityDidChangeForWiFiInterface(withName: String, rssi: Int, transmitRate: Double) { pass() }
        func locationManagerDidChangeAuthorization(_: CLLocationManager) { pass() }
    }
}

enum SystemSettings {
    static func open(_ page: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(page)")!) }
}
