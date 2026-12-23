import AppKit
import CoreLocation
import CoreWLAN

struct Wifi: Equatable { var on = false, connected = false, name: String?, signal = 0, speed = 0.0 }

struct WifiNetwork: Identifiable, Equatable {
    let name: String, signal: Int, locked: Bool, known: Bool
    var id: String { name }
}

final class WifiSource: Source {
    static let shared = WifiSource()
    @Published private(set) var wifi = Wifi()
    /// Networks within reach, strongest first. Empty until `look` is called, and while macOS keeps their names to itself.
    @Published private(set) var around: [WifiNetwork] = []
    @Published private(set) var looking = false
    /// What went wrong while joining.
    @Published private(set) var trouble: String?
    private lazy var ear = Ear { [weak self] in self?.read() }
    private let client = CWWiFiClient.shared()

    /// The first question takes a while, whichever it is.
    static func wake() { _ = CWWiFiClient.shared().interface()?.powerOn() }

    override func start() {
        client.delegate = ear
        for event: CWEventType in [.powerDidChange, .ssidDidChange, .linkDidChange, .linkQualityDidChange] { try? client.startMonitoringEvent(with: event) }
        read()
    }
    override func stop() {
        try? client.stopMonitoringAllEvents()
        client.delegate = nil
    }

    func toggle() { if let wifi = client.interface() { try? wifi.setPower(!wifi.powerOn()) } }
    /// Takes a few seconds, because the radio listens on each channel in turn.
    func look() {
        guard !looking, wifi.on, let radio = client.interface() else { return }
        looking = true
        DispatchQueue.global().async {
            let found = (try? radio.scanForNetworks(withName: nil)) ?? []
            let known = Set(radio.configuration()?.networkProfiles.compactMap { ($0 as? CWNetworkProfile)?.ssid } ?? [])
            let best = found.reduce(into: [String: CWNetwork]()) { all, network in
                if let name = network.ssid, !name.isEmpty, network.rssiValue > all[name]?.rssiValue ?? -200 { all[name] = network }
            }
            let list = best.values.map {
                WifiNetwork(name: $0.ssid ?? "", signal: $0.rssiValue, locked: !$0.supportsSecurity(.none), known: known.contains($0.ssid ?? ""))
            }.sorted { ($0.known ? 0 : 1, -$0.signal) < ($1.known ? 0 : 1, -$1.signal) }
            DispatchQueue.main.async {
                self.around = list
                self.looking = false
            }
        }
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
        guard let now = client.interface() else { return }
        let on = now.powerOn()
        let speed = on ? now.transmitRate() : 0
        let new = Wifi(on: on, connected: speed > 0, name: now.ssid(), signal: now.rssiValue(), speed: speed)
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
