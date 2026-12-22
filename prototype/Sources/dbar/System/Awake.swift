import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac and its screen from falling asleep. The bar holds the request, because macOS drops it when its program ends.
final class AwakeSource: Source {
    static let shared = AwakeSource()
    @Published private(set) var on = false
    private static let name = "dbar keeps this Mac awake"
    private static var held = IOPMAssertionID(0)

    override func start() { read() }
    /// Only in the bar.
    static func toggle() {
        if held != 0 {
            IOPMAssertionRelease(held)
            held = 0
        } else {
            IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &held)
        }
        shared.on = held != 0
        shared.changed()
    }
    /// From any program: asks macOS whether the bar holds it.
    func read() {
        var all: Unmanaged<CFDictionary>?
        IOPMCopyAssertionsByProcess(&all)
        let lists = (all?.takeRetainedValue() as? [NSNumber: [Table]] ?? [:]).values
        let now = lists.joined().contains { $0[kIOPMAssertionNameKey] as? String == Self.name }
        if now != on {
            on = now
            changed()
        }
    }
    func soon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.read() } }
}
