import AppKit

/// Brightness of the built-in screen (unofficial system call; there is no official one).
final class BrightnessSource: Source {
    static let shared = BrightnessSource()
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private var running = false
    private static func call<T>(_ n: String, _: T.Type) -> T? { dlsym(library, n).map { unsafeBitCast($0, to: T.self) } }
    private var display: CGDirectDisplayID { NSScreen.screens.compactMap { $0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID() }
    typealias Callback = @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void
    func start() {
        guard !running else { return }; running = true
        let heard: Callback = { _, _, _, _, _ in DispatchQueue.main.async { BrightnessSource.shared.read() } }
        _ = Self.call("DisplayServicesRegisterForBrightnessChangeNotifications", (@convention(c) (UInt32, UInt32, Callback) -> Int32).self)?(display, display, heard)
        read()
    }
    func stop() {
        guard running else { return }; running = false
        _ = Self.call("DisplayServicesUnregisterForBrightnessChangeNotifications", (@convention(c) (UInt32, UInt32) -> Int32).self)?(display, display)
    }
    private func read() {
        var v = Float(0)
        guard Self.call("DisplayServicesGetBrightness", (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)?(display, &v) == 0, v != Store.shared.brightness else { return }
        Store.shared.brightness = v; Store.shared.changed(.brightness)
    }
    func set(_ v: Float) {
        _ = Self.call("DisplayServicesSetBrightness", (@convention(c) (UInt32, Float) -> Int32).self)?(display, max(0.02, min(1, v))); read()
    }
}
