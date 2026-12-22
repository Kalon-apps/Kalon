import Foundation
import IOKit.ps

struct Battery: Equatable {
    var percent = 0, charging = false, plugged = false
    /// Until full while charging, until empty otherwise. nil while macOS is still working it out.
    var minutes: Int?
}

/// The battery. nil on a Mac without one.
final class BatterySource: Source {
    static let shared = BatterySource()
    @Published private(set) var battery: Battery?
    private var loop: CFRunLoopSource?

    override func start() {
        loop = IOPSNotificationCreateRunLoopSource({ _ in BatterySource.shared.read() }, nil)?.takeRetainedValue()
        if let loop { CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes) }
        read()
    }
    override func stop() {
        if let loop { CFRunLoopRemoveSource(CFRunLoopGetMain(), loop, .commonModes) }
        loop = nil
    }

    static var present: Bool { health != nil }
    /// How much of its first capacity is left, and how often it was filled.
    static let health: (percent: Int, cycles: Int)? = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func number(_ name: String) -> Int? { IORegistryEntryCreateCFProperty(service, name as CFString, nil, 0)?.takeRetainedValue() as? Int }
        guard let cycles = number("CycleCount"), let design = number("DesignCapacity"), design > 0,
            let full = number("NominalChargeCapacity") ?? number("AppleRawMaxCapacity")
        else { return nil }
        return (min(100, full * 100 / design), cycles)
    }()

    private func read() {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        let new = list.lazy.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? Table }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }.map { fact in
                let charging = fact[kIOPSIsChargingKey] as? Bool ?? false
                let minutes = fact[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
                return Battery(
                    percent: fact[kIOPSCurrentCapacityKey] as? Int ?? 0, charging: charging,
                    plugged: fact[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, minutes: minutes > 0 ? minutes : nil)
            }
        guard new != battery else { return }
        battery = new
        changed()
    }
}
