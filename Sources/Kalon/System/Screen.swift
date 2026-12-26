import AppKit

extension NSScreen {
    /// What macOS and Galene call this display.
    var number: CGDirectDisplayID? { deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }
}

/// Dark mode, Night Shift and True Tone.
final class ScreenSource: Source {
    static let shared = ScreenSource()
    @Published private(set) var dark = false
    /// nil when this Mac cannot do it.
    @Published private(set) var warm: Bool?
    @Published private(set) var warmth: Float = 0.5
    @Published private(set) var trueTone: Bool?
    private var theme: NSObjectProtocol?
    /// Turns macOS.
    var setDark: (Bool) -> Void = { ScreenSource.turn?($0) }

    override func start() {
        theme = DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) {
            [weak self] _ in self?.read()
        }
        NightShift.listen { [weak self] in self?.read() }
        read()
    }
    override func stop() {
        if let theme { DistributedNotificationCenter.default().removeObserver(theme) }
        theme = nil
        NightShift.listen(nil)
    }

    /// macOS and Kalon together, also where Kalon has a side of its own.
    func toggleDark() {
        let new = !(Self.getDark?() ?? false)
        Bridges.current.change(.mode(new ? "dark" : "light"))
        setDark(new)
        soon()
    }
    func toggleWarm() {
        NightShift.set(on: !(NightShift.state?.on ?? false))
        soon()
    }
    func set(warmth: Float) {
        NightShift.set(warmth: warmth)
        read()
    }
    /// Asking for a warmth by name means wanting to see it, so this turns Night Shift on as well.
    func warm(_ warmth: Float) {
        guard let warm else { return }
        set(warmth: warmth)
        if !warm { toggleWarm() }
    }
    func toggleTrueTone() {
        if let now = TrueTone.on {
            TrueTone.set(!now)
            soon()
        }
    }

    private func read() {
        let new = (Self.getDark?() ?? false, NightShift.state?.on, NightShift.state?.warmth ?? 0.5, TrueTone.on)
        guard new != (dark, warm, warmth, trueTone) else { return }
        (dark, warm, warmth, trueTone) = new
        changed()
    }
    private func soon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.read() } }

    private static let windows = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let getDark = PrivateCall.function(windows, "SLSGetAppearanceThemeLegacy", as: (@convention(c) () -> Bool).self)
    private static let turn = PrivateCall.function(windows, "SLSSetAppearanceThemeLegacy", as: (@convention(c) (Bool) -> Void).self)
}

private let coreBrightness = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"

/// Apple's blue light filter.
private enum NightShift {
    /// Laid out the way CoreBrightness fills it.
    private struct Status {
        var active = false, enabled = false, sunSchedulePermitted = false, mode: Int32 = 0, from: (Int32, Int32) = (0, 0), to: (Int32, Int32) = (0, 0),
            disableFlags: UInt64 = 0, available = false
        var spare: (UInt64, UInt64) = (0, 0)
    }
    private static let client = PrivateCall.object(coreBrightness, "CBBlueLightClient")

    static var state: (on: Bool, warmth: Float)? {
        guard let client, let read = client.method("getBlueLightStatus:", as: (@convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool).self)
        else { return nil }
        var status = Status()
        guard read(client, NSSelectorFromString("getBlueLightStatus:"), &status) else { return nil }
        var strength: Float = 0.5
        _ = client.method("getStrength:", as: (@convention(c) (NSObject, Selector, UnsafeMutablePointer<Float>) -> Bool).self)?(
            client, NSSelectorFromString("getStrength:"), &strength)
        return (status.enabled, strength)
    }
    static func set(on: Bool) {
        if let client {
            _ = client.method("setEnabled:", as: (@convention(c) (NSObject, Selector, Bool) -> Bool).self)?(client, NSSelectorFromString("setEnabled:"), on)
        }
    }
    static func set(warmth: Float) {
        if let client {
            _ = client.method("setStrength:commit:", as: (@convention(c) (NSObject, Selector, Float, Bool) -> Bool).self)?(
                client, NSSelectorFromString("setStrength:commit:"), warmth, true)
        }
    }
    static func listen(_ heard: (() -> Void)?) {
        typealias Block = @convention(block) () -> Void
        guard let client, let listen = client.method("setStatusNotificationBlock:", as: (@convention(c) (NSObject, Selector, Block?) -> Void).self) else {
            return
        }
        let selector = NSSelectorFromString("setStatusNotificationBlock:")
        guard let heard else {
            listen(client, selector, nil)
            return
        }
        let block: Block = { DispatchQueue.main.async { heard() } }
        listen(client, selector, block)
    }
}

/// Apple's matching of the screen's white to the light in the room.
private enum TrueTone {
    private static let client = PrivateCall.object(coreBrightness, "CBTrueToneClient")
    private static func ask(_ name: String) -> Bool? {
        client.flatMap { client in client.method(name, as: (@convention(c) (NSObject, Selector) -> Bool).self)?(client, NSSelectorFromString(name)) }
    }
    static var on: Bool? { ask("supported") == true && ask("available") == true ? ask("enabled") : nil }
    static func set(_ on: Bool) {
        if let client {
            _ = client.method("setEnabled:", as: (@convention(c) (NSObject, Selector, Bool) -> Bool).self)?(client, NSSelectorFromString("setEnabled:"), on)
        }
    }
}
