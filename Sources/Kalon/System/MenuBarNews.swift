import AppKit

/// Hears when an icon in the menu bar of macOS comes, goes or changes its width.
///
/// Neither the app nor its icon's window tells anyone, least of all while the menu bar hides. But the icons take up another width then, and the
/// window server tells that to every program at once, hidden menu bar or not. It does not say whose icon it was, so the bar compares which icons
/// there are with those it knew. Nothing is asked before something was heard.
final class MenuBarNews {
    enum News {
        /// An icon nobody knew. Any app may have added it.
        case new
        /// One went or changed its width, so it is about an app that has an icon.
        case other
    }
    /// The icons there are, by the number of their window, with the names macOS gives them.
    private let icons: () -> [UInt32: String]
    private let heard: (News) -> Void
    private let queue: DispatchQueue
    private var known: [UInt32: String] = [:]  // only touched on the queue
    private var waiting = false
    /// Several icons often come together, so the bar waits a moment before it looks. One that shows the speed of the network changes every second,
    /// which is why the bar may look at once only a few times. Each ten seconds it may once more.
    static let patience = 12
    private var left = Double(MenuBarNews.patience), before = Date()
    private let pause: Double, refill: Double

    init(on queue: DispatchQueue, icons: @escaping () -> [UInt32: String], pause: Double = 0.3, refill: Double = 10, heard: @escaping (News) -> Void) {
        (self.queue, self.icons, self.pause, self.refill, self.heard) = (queue, icons, pause, refill, heard)
        Self.listener = self
        _ = Self.register?(Self.hear, Self.width, nil)
        queue.async { [weak self] in self?.known = icons() }
    }
    deinit { stop() }
    func stop() {
        guard Self.listener === self else { return }
        Self.listener = nil
        _ = Self.remove?(Self.hear, Self.width, nil)
    }
    /// Somebody looks, so everything counts again.
    func patient() { left = Double(Self.patience) }

    func hear() {
        guard !waiting else { return }
        left = min(Double(Self.patience), left + Date().timeIntervalSince(before) / refill)
        let wait = left >= 1 ? pause : (1 - left) * refill
        (waiting, before, left) = (true, Date(), left - 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.look() }
    }
    private func look() {
        waiting = false
        queue.async { [weak self, icons] in
            guard let self else { return }
            let now = icons(), old = known
            known = now
            let came = now.filter { old[$0.key] == nil }, went = old.filter { now[$0.key] == nil }
            let others = (Array(came.values) + Array(went.values)).filter { !Self.isApples($0) }
            // What macOS itself puts there comes and goes too, such as the sign of a recording.
            if others.isEmpty, !came.isEmpty || !went.isEmpty { return }
            let news: News = came.values.contains { !Self.isApples($0) } ? .new : .other
            DispatchQueue.main.async { self.heard(news) }
        }
    }
    /// The names Control Center gives its own, of which some come and go all day, such as the one while a microphone is used. "Timer" is left out,
    /// for an app may call its icon that. Without the Screen Recording permission there are no names, and then all count.
    static func isApples(_ name: String) -> Bool { apples.contains(name) || name.hasPrefix("BentoBox-") }
    private static let apples: Set = [
        "AccessibilityShortcuts", "AirDrop", "AudioVideoModule", "Battery", "Bluetooth", "Clock", "Display", "FaceTime", "FocusModes", "Hearing",
        "KeyboardBrightness", "MusicRecognition", "NowPlaying", "Recording", "ScreenMirroring", "Sound", "StageManager", "UserSwitcher", "WiFi",
    ]

    // MARK: the window server
    /// "The icons of the menu bar have this width now."
    private static let width: UInt32 = 1322
    private typealias Hear = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
    private typealias Register = @convention(c) (Hear, UInt32, UnsafeMutableRawPointer?) -> Int32
    private static weak var listener: MenuBarNews?
    static var isListening: Bool { listener != nil }
    private static let register = PrivateCall.function(AppleMenuBar.library, "SLSRegisterNotifyProc", as: Register.self)
    private static let remove = PrivateCall.function(AppleMenuBar.library, "SLSRemoveNotifyProc", as: Register.self)
    private static let hear: Hear = { _, _, _, _ in listener?.hear() }
    /// The windows of all icons, also while the menu bar hides. While one goes, the window server shows a picture of it for a moment, which does not count.
    static func windows() -> [UInt32: String] {
        (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [Table] ?? []).reduce(into: [:]) {
            guard $1[kCGWindowLayer as String] as? Int == 25, $1[kCGWindowOwnerName as String] as? String != "Window Server",
                let number = $1[kCGWindowNumber as String] as? UInt32
            else { return }
            $0[number] = $1[kCGWindowName as String] as? String ?? ""
        }
    }
}
