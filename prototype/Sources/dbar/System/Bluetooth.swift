import Foundation
import IOBluetooth

struct BluetoothDevice: Identifiable, Equatable { let id: String, name: String, connected: Bool, battery: Int? }

final class BluetoothSource: Source {
    static let shared = BluetoothSource()
    @Published private(set) var on = false
    /// Paired devices, connected ones first.
    @Published private(set) var devices: [BluetoothDevice] = []
    /// Being connected or let go right now. Headphones take a few seconds.
    @Published private(set) var busy: Set<String> = []
    /// The one that did not answer.
    @Published private(set) var silent: String?
    private lazy var ear = Ear { [weak self] in self?.read() }

    override func start() {
        ear.start()
        read()
    }
    override func stop() { ear.stop() }

    func toggle() {
        typealias Switch = @convention(c) (Int32) -> Void
        guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOBluetoothPreferenceSetControllerPowerState") else { return }
        unsafeBitCast(found, to: Switch.self)(on ? 0 : 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.read() }  // the radio takes a moment and does not report back
    }
    func toggle(device id: String) {
        guard busy.insert(id).inserted else { return }
        silent = nil
        DispatchQueue.global().async {
            let result = IOBluetoothDevice(addressString: id).map { $0.isConnected() ? $0.closeConnection() : $0.openConnection() }
            DispatchQueue.main.async {
                self.busy.remove(id)
                if result != kIOReturnSuccess { self.silent = id }
                self.read()
            }
        }
    }

    private func read() {
        let nowOn = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        let known = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        ear.follow(known)
        let paired = known.map { device in
            BluetoothDevice(
                id: device.addressString ?? device.name ?? "", name: device.name ?? "Unknown", connected: device.isConnected(), battery: Self.charge(device))
        }.sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
        guard (nowOn, paired) != (on, devices) else { return }
        (on, devices) = (nowOn, paired)
        changed()
    }
    /// Headphones report one level for both ears, or one for each.
    private static func charge(_ device: IOBluetoothDevice) -> Int? {
        ["batteryPercentSingle", "batteryPercentCombined", "batteryPercentLeft"].lazy
            .filter { device.responds(to: Selector($0)) }.compactMap { device.value(forKey: $0) as? Int }.first { $0 > 0 }
    }

    private final class Ear: NSObject {
        private let heard: () -> Void
        /// Also of what was connected before.
        func follow(_ devices: [IOBluetoothDevice]) {
            for device in devices where device.isConnected() {
                if let id = device.addressString, departures[id] == nil {
                    departures[id] = device.register(forDisconnectNotification: self, selector: #selector(left(_:device:)))
                }
            }
        }
        private var arrivals: IOBluetoothUserNotification?, departures: [String: IOBluetoothUserNotification] = [:]
        init(_ heard: @escaping () -> Void) { self.heard = heard }
        func start() {
            arrivals = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(arrived(_:device:)))
            for name in [NSNotification.Name.IOBluetoothHostControllerPoweredOn, .IOBluetoothHostControllerPoweredOff] {
                NotificationCenter.default.addObserver(self, selector: #selector(power), name: name, object: nil)
            }
        }
        func stop() {
            arrivals?.unregister()
            arrivals = nil
            departures.values.forEach { $0.unregister() }
            departures = [:]
            NotificationCenter.default.removeObserver(self)
        }
        @objc private func power() { heard() }
        @objc private func arrived(_: IOBluetoothUserNotification, device: IOBluetoothDevice) {
            follow([device])
            heard()
        }
        @objc private func left(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
            note.unregister()
            if let id = device.addressString { departures[id] = nil }
            heard()
        }
    }
}
