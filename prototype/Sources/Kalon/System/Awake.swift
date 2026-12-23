import Combine
import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac and its screen from falling asleep. The bar holds the request, because macOS drops it when its program ends.
final class AwakeSource: Source {
    static let shared = AwakeSource()
    @Published private(set) var on = false
    private static let name = "Kalon keeps this Mac awake"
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
        let now = Self.holds(Self.name)
        if now != on {
            on = now
            changed()
        }
    }
    fileprivate static func holds(_ name: String) -> Bool {
        var all: Unmanaged<CFDictionary>?
        IOPMCopyAssertionsByProcess(&all)
        let lists = (all?.takeRetainedValue() as? [NSNumber: [Table]] ?? [:]).values
        return lists.joined().contains { $0[kIOPMAssertionNameKey] as? String == name }
    }
    func soon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.read() } }
}

/// Keeps the Mac running while its lid is closed. macOS has a switch for this that any program may use, but it forgets it on some
/// occasions and never by itself when a program ends. So the bar sets it again when needed, and always takes it back.
final class LidSource: Source {
    static let shared = LidSource()
    /// Closed in a bag, a Mac should not run until it is empty.
    static let reserve = 15
    @Published private(set) var on = false
    private static let name = "Kalon keeps this Mac running with its lid closed", left = "lid left open"
    private var held = IOPMAssertionID(0), port: IONotificationPortRef?, listener = io_object_t(0), link: AnyCancellable?

    static func mayStay(_ battery: Battery?) -> Bool { battery.map { $0.plugged || $0.percent > reserve } ?? true }

    override func start() { read() }
    func read() {
        let now = held != 0 || AwakeSource.holds(Self.name)
        if now != on {
            on = now
            changed()
        }
    }
    func soon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.read() } }

    // MARK: only in the bar
    /// After a crash the switch would still be on, with nobody to turn it off.
    static func tidy() {
        guard UserDefaults.standard.bool(forKey: left) else { return }
        flip(false)
        UserDefaults.standard.removeObject(forKey: left)
    }
    func toggle() { held == 0 ? hold() : release() }
    private func hold() {
        BatterySource.shared.turn(on: true)
        guard Self.mayStay(BatterySource.shared.battery) else { return }
        IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), Self.name as CFString, &held)
        UserDefaults.standard.set(true, forKey: Self.left)
        Self.flip(true)
        link = BatterySource.shared.$battery.receive(on: DispatchQueue.main).sink { [weak self] in Self.mayStay($0) ? Self.flip(true) : self?.release() }
        listen()
        read()
    }
    func release() {
        guard held != 0 else { return }
        IOPMAssertionRelease(held)
        held = 0
        link = nil
        if listener != 0 { IOObjectRelease(listener) }
        listener = 0
        if let port { IONotificationPortDestroy(port) }
        port = nil
        Self.flip(false)
        UserDefaults.standard.removeObject(forKey: Self.left)
        read()
    }
    /// macOS says when the lid moves.
    private func listen() {
        guard let new = IONotificationPortCreate(kIOMainPortDefault) else { return }
        port = new
        IONotificationPortSetDispatchQueue(new, .main)
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        IOServiceAddInterestNotification(
            new, root, kIOGeneralInterest, { _, _, message, _ in if message == LidSource.moved, LidSource.shared.held != 0 { LidSource.flip(true) } }, nil,
            &listener)
        IOObjectRelease(root)
    }
    private static let moved: UInt32 = 0xE003_4100  // kIOPMMessageClamshellStateChange
    private static func flip(_ stay: Bool) {
        let connection = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard connection != 0 else { return }
        var value: UInt64 = stay ? 1 : 0
        IOConnectCallScalarMethod(connection, UInt32(kPMSetClamshellSleepState), &value, 1, nil, nil)
        IOServiceClose(connection)
    }
}
