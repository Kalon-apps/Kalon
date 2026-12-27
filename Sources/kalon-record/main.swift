// `kalon-record screen|region|window key=value …`: records until it is told to stop, then ends. The bar starts it; nothing of it
// runs otherwise. It stops at a line "stop" or the end of its input (so also when Kalon is gone), at SIGINT or SIGTERM,
// and before the Mac sleeps. It says one line for each step: count N, recording FILE, saved FILE, cancelled, problem WORDS.
// With shot=yes it takes one screenshot instead, says copied, saved FILE or both, and ends.
import AVFoundation
import AppKit

signal(SIGPIPE, SIG_IGN)

let session = Session(Plan(Array(CommandLine.arguments.dropFirst())))
session.listen()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
DispatchQueue.main.async { session.begin() }
app.run()
