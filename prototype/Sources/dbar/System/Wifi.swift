import AppKit
import CoreLocation
import CoreWLAN

struct Wifi: Equatable { var on = false, connected = false, name: String?, signal = 0, speed = 0.0 }

final class WifiSource: Source {
    static let shared = WifiSource()
    @Published private(set) var wifi = Wifi()
    private lazy var ear = Ear { [weak self] in self?.read() }
    private let client = CWWiFiClient.shared()

    override func start() {
        client.delegate = ear
        for event: CWEventType in [.powerDidChange, .ssidDidChange, .linkDidChange, .linkQualityDidChange] { try? client.startMonitoringEvent(with: event) }
        read()
    }
    override func stop() { try? client.stopMonitoringAllEvents(); client.delegate = nil }

    func toggle() { if let wifi = client.interface() { try? wifi.setPower(!wifi.powerOn()) } }
    /// macOS reveals the network's name only to apps that may know where you are.
    func askForName() { ear.ask() }

    private func read() {
        guard let now = client.interface() else { return }
        let on = now.powerOn(), speed = on ? now.transmitRate() : 0
        let new = Wifi(on: on, connected: speed > 0, name: now.ssid(), signal: now.rssiValue(), speed: speed)
        guard new != wifi else { return }
        wifi = new; changed()
    }

    /// Receives what macOS says about Wi-Fi, on whichever thread it chooses.
    private final class Ear: NSObject, CWEventDelegate, CLLocationManagerDelegate {
        private let heard: () -> Void, location = CLLocationManager()
        init(_ heard: @escaping () -> Void) { self.heard = heard; super.init(); location.delegate = self }
        private func pass() { DispatchQueue.main.async(execute: heard) }
        func ask() {
            if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
            else { SystemSettings.open("com.apple.preference.security?Privacy_LocationServices") }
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
