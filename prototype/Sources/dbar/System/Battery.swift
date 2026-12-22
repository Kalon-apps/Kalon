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
    override func stop() { if let loop { CFRunLoopRemoveSource(CFRunLoopGetMain(), loop, .commonModes) }; loop = nil }

    private func read() {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue(), list = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        let new = list.lazy.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? Table }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }.map { fact in
                let charging = fact[kIOPSIsChargingKey] as? Bool ?? false
                let minutes = fact[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
                return Battery(percent: fact[kIOPSCurrentCapacityKey] as? Int ?? 0, charging: charging,
                               plugged: fact[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, minutes: minutes > 0 ? minutes : nil)
            }
        guard new != battery else { return }
        battery = new; changed()
    }
}
