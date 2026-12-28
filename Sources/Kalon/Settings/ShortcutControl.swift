import SwiftUI

/// Click, then press the keys. Escape leaves it as it was; Delete clears it.
struct ShortcutControl: View {
    let value: String, put: (String) -> Void
    @State private var listening: Any?
    private static let named: [UInt16: String] = [
        36: "return", 48: "tab", 49: "space", 123: "left", 124: "right", 125: "down", 126: "up", 122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6",
        98: "f7", 100: "f8", 101: "f9", 109: "f10", 103: "f11", 111: "f12", 50: "grave", 115: "home", 116: "pageup", 117: "forwarddelete", 119: "end",
        121: "pagedown", 105: "f13", 107: "f14", 113: "f15", 106: "f16", 64: "f17", 79: "f18", 80: "f19", 69: "padplus", 76: "padenter",
    ]
    /// What a key is called in a shortcut. "+" joins the keys, so the key that types it is written out.
    static func name(_ code: UInt16, typing: String?) -> String { named[code] ?? (typing == "+" ? "plus" : typing?.lowercased() ?? "") }
    static func combo(_ e: NSEvent) -> String? {
        let f = e.modifierFlags
        let name = name(e.keyCode, typing: e.characters(byApplyingModifiers: []))
        let mods = [(NSEvent.ModifierFlags.cmd, "cmd"), (.control, "ctrl"), (.option, "alt"), (.shift, "shift")].filter { f.contains($0.0) }.map(\.1)
        guard !name.isEmpty, name.first != " ", !mods.filter({ $0 != "shift" }).isEmpty || name.range(of: "^f[0-9]+$", options: .regularExpression) != nil
        else { return nil }
        return (mods + [name]).joined(separator: "+")
    }
    static func show(_ s: String) -> String {
        s.split(separator: "+", omittingEmptySubsequences: true).map {
            [
                "cmd": "⌘", "ctrl": "⌃", "alt": "⌥", "opt": "⌥", "option": "⌥", "shift": "⇧", "return": "↩", "tab": "⇥", "left": "←", "right": "→", "up": "↑",
                "down": "↓", "space": "Space",
                "grave": "`", "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟", "forwarddelete": "⌦",
                "plus": "+", "padplus": "Pad +", "padenter": "Pad ↩",
            ][String($0)] ?? $0.uppercased()
        }.joined(separator: " ")
    }
    private func stop() {
        if let l = listening { NSEvent.removeMonitor(l) }
        listening = nil
    }
    var body: some View {
        Button {
            if listening != nil {
                stop()
                return
            }
            listening = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                if e.keyCode == 53 {
                    stop()
                } else if e.keyCode == 51 {
                    put("")
                    stop()
                } else if let c = Self.combo(e) {
                    put(c)
                    stop()
                } else {
                    NSSound.beep()
                }
                return nil
            }
        } label: {
            Text(listening != nil ? "Press the keys…" : value.isEmpty ? "None" : Self.show(value)).fontWeight(.medium).frame(width: 130, height: 28).background(
                ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 7)
            ).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(ink(listening != nil ? "primary" : "none"), lineWidth: 1.5)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Click, then press the keys. Delete clears it.").onDisappear(perform: stop)
    }
}
extension NSEvent.ModifierFlags { fileprivate static let cmd = NSEvent.ModifierFlags.command }
