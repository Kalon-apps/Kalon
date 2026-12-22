import AppKit

/// Leaving the Mac: locking, sleeping, logging out, restarting, shutting down.
enum Session {
    static func lock() {
        if Rehearsal.quiet { return }
        _ = PrivateCall.function("/System/Library/PrivateFrameworks/login.framework/login", "SACLockScreenImmediate", as: (@convention(c) () -> Int32).self)?()
    }
    static func sleep() {
        if Rehearsal.quiet { return }
        run("/usr/bin/pmset", ["sleepnow"])
    }

    /// These end everything that is open, so macOS shows its own question first.
    enum Question: String { case logOut = "_logOutRequested:", restart = "_restartRequested:", shutDown = "_shutDownRequested:" }
    /// Presses the entry in the Apple menu, which every program has. That needs no permission beyond the one the app icons use.
    static func ask(_ question: Question) {
        guard !Rehearsal.quiet,
            let program = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
                ?? NSWorkspace.shared.frontmostApplication
        else { return }
        DispatchQueue.global().async {
            let apple = AXUIElementCreateApplication(program.processIdentifier).child("AXMenuBar")?.children.first
            apple?.children.first?.children.first { $0.text("AXIdentifier") == question.rawValue }?.press()
        }
    }
}
