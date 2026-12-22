import AppKit

/// Leaving the Mac: locking, sleeping, logging out, restarting, shutting down.
enum Session {
    static func lock() { _ = PrivateCall.function("/System/Library/PrivateFrameworks/login.framework/login", "SACLockScreenImmediate", as: (@convention(c) () -> Int32).self)?() }
    static func sleep() { run("/usr/bin/pmset", ["sleepnow"]) }

    /// These end everything that is open, so macOS shows its own question first.
    enum Question: UInt32 { case logOut = 0x6C6F_676F, restart = 0x7272_7374, shutDown = 0x7273_646E }        // 'logo', 'rrst', 'rsdn'
    static func ask(_ question: Question) {
        let event = NSAppleEventDescriptor(eventClass: 0x6165_7674, eventID: question.rawValue, targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow"), returnID: -1, transactionID: 0)      // 'aevt'
        DispatchQueue.global().async { do { _ = try event.sendEvent(options: .noReply, timeout: 5) } catch { NSLog("dbar: macOS did not take the request: \(error.localizedDescription)") } }
    }
}
