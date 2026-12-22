import Foundation
import IOKit.ps

/// Battery.
final class BatterySource: Source {
    private var source: CFRunLoopSource?
    func start() {
        guard source == nil else { return }
        source = IOPSNotificationCreateRunLoopSource({ _ in BatterySource.read() }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes); Self.read()
    }
    func stop() { if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }; source = nil }
    static func read() {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        guard let ps = list.first, let d = IOPSGetPowerSourceDescription(blob, ps).takeUnretainedValue() as? Table else { return }
        let charging = d[kIOPSIsChargingKey] as? Bool ?? false
        Store.shared.battery = Battery(percent: d[kIOPSCurrentCapacityKey] as? Int ?? 0, charging: charging,
            plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
            minutes: d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1)
        Store.shared.changed(.battery)
    }
}
