import Foundation
import IOBluetooth

/// Bluetooth.
final class BluetoothSource: NSObject, Source {
    static let shared = BluetoothSource()
    private var token: IOBluetoothUserNotification?, watched: [String: IOBluetoothUserNotification] = [:]
    func start() {
        guard token == nil else { return }
        token = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        for n in [NSNotification.Name.IOBluetoothHostControllerPoweredOn, .IOBluetoothHostControllerPoweredOff] {
            NotificationCenter.default.addObserver(self, selector: #selector(power), name: n, object: nil)
        }
        read()
    }
    func stop() {
        token?.unregister(); token = nil; watched.values.forEach { $0.unregister() }; watched = [:]
        NotificationCenter.default.removeObserver(self)
    }
    @objc private func power() { read() }
    @objc private func connected(_: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let id = device.addressString, watched[id] == nil {
            watched[id] = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        }
        read()
    }
    @objc private func disconnected(_ n: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        n.unregister(); if let id = device.addressString { watched[id] = nil }; read()
    }
    func read() {
        let s = Store.shared
        s.btOn = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        s.btDevices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).map { d in
            var level: Int?
            for key in ["batteryPercentSingle", "batteryPercentCombined", "batteryPercentLeft"] where d.responds(to: Selector(key)) {
                if let v = d.value(forKey: key) as? Int, v > 0 { level = v; break }
            }
            return BTDevice(id: d.addressString ?? UUID().uuidString, name: d.name ?? "Unknown", connected: d.isConnected(), battery: level)
        }.sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
        s.changed(.bluetooth)
    }
    func toggle() {
        typealias F = @convention(c) (Int32) -> Void
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOBluetoothPreferenceSetControllerPowerState") else { return }
        unsafeBitCast(p, to: F.self)(Store.shared.btOn ? 0 : 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.read() }
    }
    func toggle(device id: String) {
        DispatchQueue.global().async {
            guard let d = IOBluetoothDevice(addressString: id) else { return }
            _ = d.isConnected() ? d.closeConnection() : d.openConnection()
            DispatchQueue.main.async { self.read() }
        }
    }
}
