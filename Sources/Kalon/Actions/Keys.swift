import Carbon.HIToolbox
import CoreGraphics

/// Presses a shortcut such as "alt+d", to reach any launcher or app that listens for one.
enum Keys {
    private static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand, "super": .maskCommand, "alt": .maskAlternate, "opt": .maskAlternate, "option": .maskAlternate,
        "ctrl": .maskControl, "control": .maskControl, "shift": .maskShift,
    ]
    private static let codes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31,
        "u": 32, "i": 34, "p": 35,
        "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
        "=": 24, "-": 27, "]": 30, "[": 33, "'": 39, ";": 41, "\\": 42, ",": 43, "/": 44, ".": 47, "`": 50, "return": 36, "tab": 48, "space": 49, "delete": 51,
        "escape": 53,
        "grave": 50, "enter": 36, "esc": 53, "backspace": 51, "forwarddelete": 117,  // the launcher's names for them
        "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "f13": 105, "f14": 107, "f15": 113, "f16": 106, "f17": 64, "f18": 79, "f19": 80, "padplus": 69, "padenter": 76,
        "plus": 24,  // where "+" stands on the American keyboard, with Shift there
    ]

    /// The key that types this letter on the keyboard in use. `codes` has the places of the American one, which is right
    /// for the other keys and for a letter the keyboard cannot type.
    static func code(_ key: String, typed: (CGKeyCode) -> String?) -> CGKeyCode? {
        let letter = key == "plus" ? "+" : key
        return (letter.count == 1 ? (0..<51).first { typed($0) == letter } : nil) ?? codes[key]
    }
    /// What a key types on its own, with the current layout.
    private static func typed(_ code: CGKeyCode) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let found = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(found).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, letters = [UniChar](repeating: 0, count: 4)
        let result = data.withUnsafeBytes {
            UCKeyTranslate(
                $0.bindMemory(to: UCKeyboardLayout.self).baseAddress, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, letters.count, &length, &letters)
        }
        return result == noErr && length > 0 ? String(decoding: letters[0..<length], as: UTF16.self).lowercased() : nil
    }

    /// The keys of a shortcut such as "ctrl+cmd+=", taken apart. nil when it is none, or when it would take a plain letter away from every app.
    static func split(_ shortcut: String) -> (key: String, flags: CGEventFlags)? {
        let words = shortcut.lowercased().components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = words.last, key.count == 1 || codes[key] != nil else { return nil }
        let held = words.dropLast().compactMap { modifiers[$0] }.reduce(into: CGEventFlags()) { $0.insert($1) }
        let isFree = !held.subtracting(.maskShift).isEmpty || key.range(of: "^f[0-9]+$", options: .regularExpression) != nil
        return isFree && words.dropLast().allSatisfy { modifiers[$0] != nil } ? (key, held) : nil
    }
    /// The same as macOS wants it for a shortcut that works in every app.
    static func hot(_ shortcut: String) -> (code: UInt32, modifiers: UInt32)? {
        guard let (key, flags) = split(shortcut), let code = code(key, typed: typed) else { return nil }
        let carbon = [(CGEventFlags.maskCommand, cmdKey), (.maskShift, shiftKey), (.maskAlternate, optionKey), (.maskControl, controlKey)]
        return (UInt32(code), carbon.filter { flags.contains($0.0) }.reduce(0) { $0 | UInt32($1.1) })
    }
    /// "ctrl+cmd+=" as a person reads it: "Ctrl + Cmd + =".
    static func spoken(_ shortcut: String) -> String {
        let names = [
            "alt": "Option", "opt": "Option", "command": "Cmd", "control": "Ctrl", "pageup": "Page Up", "pagedown": "Page Down",
            "forwarddelete": "Forward Delete", "grave": "`", "plus": "+", "padplus": "Pad +", "padenter": "Pad Enter",
        ]
        return shortcut.split(separator: "+").map { names[String($0)] ?? $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " + ")
    }

    /// `byLetter`: by what the keys type, for an app that listens for the letter. The launcher reads the American places itself.
    static func press(_ shortcut: String, byLetter: Bool = false) {
        let parts = shortcut.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last, let code = byLetter ? code(key, typed: typed) : codes[key] else { return }
        let flags = parts.dropLast().compactMap { modifiers[$0] }.reduce(into: CGEventFlags()) { $0.insert($1) }
        post(code, flags)
    }
    static func post(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
