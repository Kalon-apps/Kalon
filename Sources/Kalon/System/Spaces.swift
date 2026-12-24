import AppKit

/// The Spaces of macOS itself, numbered like in Mission Control. Full screen apps have no number there, so they have none here.
final class Spaces: WorkspaceKeeper {
    private typealias Me = @convention(c) () -> Int32
    private typealias Displays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias SpacesOfWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let library = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let me = PrivateCall.function(library, "CGSMainConnectionID", as: Me.self)?() ?? 0
    private static let displays = PrivateCall.function(library, "CGSCopyManagedDisplaySpaces", as: Displays.self)
    private static let spacesOfWindows = PrivateCall.function(library, "CGSCopySpacesForWindows", as: SpacesOfWindows.self)

    private var watch: WorkspaceWatch?
    private var heard: ([Workspace]) -> Void = { _ in }
    private var now = 0, before: Int?

    func start(_ heard: @escaping ([Workspace]) -> Void) {
        self.heard = heard
        // Windows that open or close say nothing, but an app that comes to the front or ends does.
        watch = WorkspaceWatch(
            NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification
        ) { [weak self] _ in self?.look() }
        look()
    }
    func stop() { watch = nil }

    private func look() {
        guard let displays = Self.displays?(Self.me)?.takeRetainedValue() as? [Table] else { return }
        let list = Self.list(displays, windows: Self.windows())
        if let new = list.first(where: \.focused)?.number, new != now {
            before = now == 0 ? nil : now
            now = new
        }
        heard(list)
    }

    /// What Mission Control shows, from what macOS reports. `windows` counts them by the id of their Space.
    static func list(_ displays: [Table], windows: [Int: Int]) -> [Workspace] {
        displays.flatMap { display in
            let current = (display["Current Space"] as? Table)?["id64"] as? Int
            return (display["Spaces"] as? [Table] ?? []).filter { $0["type"] as? Int == 0 }.compactMap { $0["id64"] as? Int }.map { ($0, $0 == current) }
        }.enumerated().map { index, space in
            Workspace(number: index + 1, name: "\(index + 1)", focused: space.1, windows: windows[space.0] ?? 0)
        }
    }

    /// Whether an app fills the whole main screen right now.
    static var fullScreen: Bool { fullScreen(displays?(me)?.takeRetainedValue() as? [Table] ?? []) }
    /// No answer from macOS counts as no.
    static func fullScreen(_ displays: [Table]) -> Bool { ((displays.first?["Current Space"] as? Table)?["type"] as? Int ?? 0) != 0 }

    private static func windows() -> [Int: Int] {
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [Table] ?? []
        var count: [Int: Int] = [:]
        for window in all where window[kCGWindowLayer as String] as? Int == 0 && window[kCGWindowAlpha as String] as? Double ?? 0 > 0 {
            guard let id = window[kCGWindowNumber as String] as? Int, let box = window[kCGWindowBounds as String] as? Table,
                box["Width"] as? Double ?? 0 > 100, box["Height"] as? Double ?? 0 > 100
            else { continue }
            let places = spacesOfWindows?(me, 7, [id] as CFArray)?.takeRetainedValue() as? [Int] ?? []
            for place in places { count[place, default: 0] += 1 }
        }
        return count
    }

    /// macOS only changes Space for its own keyboard shortcuts, so Kalon presses them. Most Macs have them turned off:
    /// then the shortcut is on just for this one press.
    func go(_ place: WorkspacePlace) {
        let shortcut: Int32
        switch place {
        case .previous: shortcut = 79
        case .next: shortcut = 81
        case .number(let number) where number != now && (1...16).contains(number): shortcut = 117 + Int32(number)
        case .back: return before.map { go(.number($0)) } ?? ()
        default: return
        }
        MacShortcut.press(shortcut)
    }
}

/// A keyboard shortcut of macOS, by its number in the list of System Settings.
enum MacShortcut {
    private typealias Value = @convention(c) (Int32, UnsafeMutablePointer<UInt16>?, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> Int32
    private static let library = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let value = PrivateCall.function(library, "CGSGetSymbolicHotKeyValue", as: Value.self)
    private static let isOn = PrivateCall.function(library, "CGSIsSymbolicHotKeyEnabled", as: (@convention(c) (Int32) -> Bool).self)
    private static let turn = PrivateCall.function(library, "CGSSetSymbolicHotKeyEnabled", as: (@convention(c) (Int32, Bool) -> Int32).self)

    static func keys(_ shortcut: Int32) -> (code: CGKeyCode, flags: CGEventFlags)? {
        var code: UInt16 = 0, flags: UInt32 = 0
        guard value?(shortcut, nil, &code, &flags) == 0, code != .max else { return nil }
        return (code, CGEventFlags(rawValue: UInt64(flags)))
    }
    static func press(_ shortcut: Int32) {
        guard let keys = keys(shortcut) else { return }
        let on = isOn?(shortcut) ?? true
        if !on { _ = turn?(shortcut, true) }
        Keys.post(keys.code, keys.flags)
        if !on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { _ = turn?(shortcut, false) } }
    }
}
