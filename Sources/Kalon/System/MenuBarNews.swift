import AppKit

/// Hears when a window of the menu bar of macOS comes, goes or changes its width. Each icon there is such a window.
///
/// Apps tell nobody when they add an icon, but the window server tells every program about new and closed windows, all by itself.
/// So nothing has to be asked again and again: an ordinary window is let go after one look at its level.
final class MenuBarNews {
    /// What the window server knows about windows. Tests have made-up ones.
    struct Server {
        var level: (UInt32) -> Int = MenuBarNews.level
        /// macOS names many of these windows after their app. Without the Screen Recording permission it keeps the names to itself.
        var name: (UInt32) -> String = { MenuBarNews.icons([$0])[$0] ?? "" }
        var icons: () -> [UInt32: String] = { MenuBarNews.icons(nil) }
        var follow: ([UInt32]) -> Void = MenuBarNews.follow
    }
    enum Kind: UInt32, CaseIterable { case resized = 807, came = 1325, went = 1326 }
    private let server: Server
    /// With the identifier of the app, or `nil` when macOS does not say whose icon it is.
    private let heard: (Kind, String?) -> Void
    private var icons: [UInt32: String] = [:], fresh: Set<UInt32> = [], times: [UInt32: Int] = [:], collecting: DispatchWorkItem?
    /// An icon that shows the speed of the network changes its width every second. After this many times it has to wait for somebody to look.
    static let patience = 6

    init(_ server: Server = Server(), heard: @escaping (Kind, String?) -> Void) {
        self.server = server
        self.heard = heard
        Self.listener = self
        for kind in Kind.allCases { _ = Self.register?(Self.hear, kind.rawValue, nil) }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let icons = server.icons().filter { !Self.isApples($0.value) }
            DispatchQueue.main.async {
                self?.icons.merge(icons) { new, _ in new }
                self?.follow()
            }
        }
    }
    deinit { stop() }
    func stop() {
        guard Self.listener === self else { return }
        Self.listener = nil
        for kind in Kind.allCases { _ = Self.remove?(Self.hear, kind.rawValue, nil) }
        server.follow([])
    }
    /// Somebody looks, so everything counts again.
    func patient() {
        let tired = times.contains { $0.value >= Self.patience }
        times = [:]
        if tired { follow() }
    }
    private func follow() { server.follow(icons.keys.filter { times[$0, default: 0] < Self.patience }.sorted()) }

    /// The same window is told once for every space, so what comes together is looked at together.
    func hear(_ kind: Kind, _ window: UInt32) {
        switch kind {
        case .came:
            guard icons[window] == nil else { return }
            fresh.insert(window)
            guard collecting == nil else { return }
            let work = DispatchWorkItem { [weak self] in self?.sort() }
            collecting = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
        case .went:
            fresh.remove(window)
            guard let name = icons.removeValue(forKey: window) else { return }
            times[window] = nil
            tell(kind, name)
        case .resized:
            guard let name = icons[window] else { return }
            times[window, default: 0] += 1
            if times[window] == Self.patience { follow() }
            if times[window]! <= Self.patience { tell(kind, name) }
        }
    }
    private func sort() {
        collecting = nil
        let new = fresh.filter { server.level($0) == Self.level }
        fresh = []
        guard !new.isEmpty else { return }
        let names = new.map { ($0, server.name($0)) }.filter { !Self.isApples($0.1) }
        guard !names.isEmpty else { return }
        for (window, name) in names { icons[window] = name }
        follow()
        Set(names.map(\.1)).forEach { tell(.came, $0) }
    }

    private func tell(_ kind: Kind, _ name: String) { heard(kind, name.contains(".") ? name : nil) }
    /// macOS calls its own by plain names such as "Clock", and those it can't name "Item-0".
    static func isApples(_ name: String) -> Bool { !name.isEmpty && !name.contains(".") && !name.hasPrefix("Item-") }

    // MARK: the window server
    static let level = 25
    private typealias Hear = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
    private typealias Register = @convention(c) (Hear, UInt32, UnsafeMutableRawPointer?) -> Int32
    private static weak var listener: MenuBarNews?
    static var isListening: Bool { listener != nil }
    private static let register = PrivateCall.function(AppleMenuBar.library, "SLSRegisterNotifyProc", as: Register.self)
    private static let remove = PrivateCall.function(AppleMenuBar.library, "SLSRemoveNotifyProc", as: Register.self)
    private static let ask = PrivateCall.function(
        AppleMenuBar.library, "SLSRequestNotificationsForWindows", as: (@convention(c) (Int32, UnsafePointer<UInt32>, Int32) -> Int32).self)
    private static let levelOf = PrivateCall.function(
        AppleMenuBar.library, "SLSGetWindowLevel", as: (@convention(c) (Int32, UInt32, UnsafeMutablePointer<Int32>) -> Int32).self)
    private static let hear: Hear = { event, data, length, _ in
        guard let kind = Kind(rawValue: event), let data else { return }
        // A window that comes or goes is told after the number of its space.
        let at = kind == .resized ? 0 : 8
        guard length >= at + 4 else { return }
        listener?.hear(kind, data.loadUnaligned(fromByteOffset: at, as: UInt32.self))
    }
    private static func follow(_ windows: [UInt32]) { _ = ask?(AppleMenuBar.me, windows, Int32(windows.count)) }
    private static func level(_ window: UInt32) -> Int {
        var level: Int32 = 0
        return levelOf?(AppleMenuBar.me, window, &level) == 0 ? Int(level) : 0
    }
    /// The windows of all icons there are, also while the menu bar hides, or the names of these.
    private static func icons(_ windows: [UInt32]?) -> [UInt32: String] {
        let all: CFArray?
        if let windows {
            var numbers = windows.map { UnsafeRawPointer(bitPattern: UInt($0)) }
            all = CGWindowListCreateDescriptionFromArray(CFArrayCreate(nil, &numbers, numbers.count, nil))
        } else {
            all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)
        }
        return (all as? [Table] ?? []).reduce(into: [:]) {
            guard $1[kCGWindowLayer as String] as? Int == level, let number = $1[kCGWindowNumber as String] as? UInt32 else { return }
            $0[number] = $1[kCGWindowName as String] as? String ?? ""
        }
    }
}
