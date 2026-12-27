import AppKit

/// What an app wants said on its icon in the Dock: how many messages are unread, or only that there is something.
enum AppBadge: Equatable {
    case number(Int), dot
    init?(_ label: String?) {
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        let digits = label.filter { !",. \u{a0}\u{202f}'’+".contains($0) }  // "1,234" and "99+"
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let count = Int(digits) else {
            self = .dot
            return
        }
        if count == 0 { return nil }
        self = .number(count)
    }
    var text: String? { if case .number(let count) = self { count > 99 ? "99+" : "\(count)" } else { nil } }
    var spoken: String { if case .number(let count) = self { "\(count) unread" } else { "something new" } }

    // MARK: asking
    /// The badges of these apps. macOS keeps them for every app, also for one that is not in the Dock. Asking for them takes no answer from the app.
    static func of(_ apps: Set<pid_t>) -> [pid_t: AppBadge] {
        guard !apps.isEmpty, let all = running?(session)?.takeRetainedValue() as? [AnyObject], let item else { return [:] }
        var left = apps
        return all.reversed().reduce(into: [:]) { found, app in
            guard !left.isEmpty, let pid = item(session, app, "pid" as CFString)?.takeRetainedValue() as? pid_t, left.remove(pid) != nil else { return }
            let label = item(session, app, "StatusLabel" as CFString)?.takeRetainedValue() as? Table
            if let badge = AppBadge(label?["label"] as? String) { found[pid] = badge }
        }
    }
    /// A number that macOS counts up whenever something about any app changes. It lies in memory that every program can see, so looking at it
    /// takes a billionth of a second. As long as it stays the same, no badge is different either.
    static func seed() -> UInt32? { memory.flatMap { seedOf?($0) } }

    private static let library = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/LaunchServices"
    private static let session = -2  // the one of whoever asks
    private static let memory = PrivateCall.function(library, "_LSSharedMemoryCopyForSessionID", as: (@convention(c) (Int, Bool) -> Unmanaged<CFTypeRef>?).self)?(
        session, true)?.takeRetainedValue()
    private static let seedOf = PrivateCall.function(
        library, "_LSSharedMemoryGetApplicationInformationSeed", as: (@convention(c) (CFTypeRef) -> UInt32).self)
    private static let running = PrivateCall.function(
        library, "_LSCopyRunningApplicationArray", as: (@convention(c) (Int) -> Unmanaged<CFArray>?).self)
    private static let item = PrivateCall.function(
        library, "_LSCopyApplicationInformationItem", as: (@convention(c) (Int, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?).self)
}
