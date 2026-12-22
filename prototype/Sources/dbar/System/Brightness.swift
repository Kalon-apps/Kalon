import AppKit

/// Brightness of the built-in screen. Apple offers no official way, so this uses the system's own private one.
final class BrightnessSource: Source {
    static let shared = BrightnessSource()
    @Published private(set) var level: Float = 0

    private typealias Heard = @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static func call<T>(_ name: String, as _: T.Type) -> T? { library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: T.self) } }
    private static let get = call("DisplayServicesGetBrightness", as: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let put = call("DisplayServicesSetBrightness", as: (@convention(c) (UInt32, Float) -> Int32).self)
    private static let watch = call("DisplayServicesRegisterForBrightnessChangeNotifications", as: (@convention(c) (UInt32, UInt32, Heard) -> Int32).self)
    private static let unwatch = call("DisplayServicesUnregisterForBrightnessChangeNotifications", as: (@convention(c) (UInt32, UInt32) -> Int32).self)

    private var watched: CGDirectDisplayID?, screens: NSObjectProtocol?
    private var screen: CGDirectDisplayID {
        let all = NSScreen.screens.compactMap { $0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }
        return all.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    override func start() {
        let screen = screen
        watched = screen
        // Another screen may be the one from now on, and one that comes back forgets who was listening.
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) {
            [weak self] _ in
            self?.stop()
            self?.start()
        }
        _ = Self.watch?(screen, screen) { _, _, _, _, _ in DispatchQueue.main.async { BrightnessSource.shared.read() } }
        read()
    }
    override func stop() {
        if let screen = watched { _ = Self.unwatch?(screen, screen) }
        watched = nil
        if let old = screens { NotificationCenter.default.removeObserver(old) }
        screens = nil
    }

    /// Never fully dark: a black screen looks like a broken one.
    func set(_ new: Float) {
        _ = Self.put?(screen, max(0.02, min(1, new)))
        read()
    }
    func nudge(_ step: Float) { set(level + step) }

    /// Whether macOS lets this screen be dimmed.
    var works: Bool {
        var now = Float(0)
        return Self.get?(screen, &now) == 0
    }

    private func read() {
        var new = Float(0)
        guard Self.get?(screen, &new) == 0, new != level else { return }
        level = new
        changed()
    }
}
