import AppKit
import CoreLocation
import CoreWLAN

/// Wi-Fi.
final class WifiSource: NSObject, Source, CWEventDelegate, CLLocationManagerDelegate {
    static let shared = WifiSource()
    private let client = CWWiFiClient.shared(), location = CLLocationManager()
    var canSeeName: Bool { [.authorizedAlways, .authorized].contains(location.authorizationStatus) }
    func start() {
        client.delegate = self; location.delegate = self
        for e: CWEventType in [.powerDidChange, .ssidDidChange, .linkDidChange, .linkQualityDidChange] { try? client.startMonitoringEvent(with: e) }
        read()
    }
    func stop() { try? client.stopMonitoringAllEvents() }
    func read() {
        guard let i = client.interface() else { return }
        let on = i.powerOn(), rate = on ? i.transmitRate() : 0
        Store.shared.wifi = Wifi(on: on, connected: rate > 0, name: i.ssid(), rssi: i.rssiValue(), rate: rate)
        Store.shared.changed(.wifi)
    }
    func askForName() {
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!) }
    }
    func toggle() { if let i = client.interface() { try? i.setPower(!i.powerOn()) } }
    private func later() { DispatchQueue.main.async { self.read() } }
    func powerStateDidChangeForWiFiInterface(withName: String) { later() }
    func ssidDidChangeForWiFiInterface(withName: String) { later() }
    func linkDidChangeForWiFiInterface(withName: String) { later() }
    func linkQualityDidChangeForWiFiInterface(withName: String, rssi: Int, transmitRate: Double) { later() }
    func locationManagerDidChangeAuthorization(_: CLLocationManager) { later() }
}
