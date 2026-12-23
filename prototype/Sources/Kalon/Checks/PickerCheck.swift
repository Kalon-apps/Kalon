import AppKit

/// Presses keys in a hidden wallpaper picker, for measuring: KALON_KEYS="124 124 49", the codes of the keys, one every second from the third on.
enum PickerCheck {
    static func play(_ picker: NSWindow) {
        guard Rehearsal.quiet, let keys = ProcessInfo.processInfo.environment["KALON_KEYS"] else { return }
        for (index, key) in keys.split(separator: " ").compactMap({ UInt16($0) }).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(index)) { [weak picker] in
                guard let picker,
                    let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: picker.windowNumber,
                        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key)
                else { return }
                let start = CACurrentMediaTime()
                picker.sendEvent(event)
                CATransaction.flush()
                Rehearsal.mark("key \(key) took \(String(format: "%.2f", (CACurrentMediaTime() - start) * 1000)) ms, at")
            }
        }
    }
}
