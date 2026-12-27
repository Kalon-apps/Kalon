import SwiftUI

/// Which files of the shelf the keys work on.
struct ShelfChoice: Equatable {
    enum Step { case left, right, up, down }
    private(set) var chosen: Set<String> = []
    /// The one an arrow goes on from.
    private(set) var at: String?

    mutating func move(_ step: Step, in files: [String], columns: Int) {
        guard var place = at.flatMap(files.firstIndex) else {
            if let first = files.first { pick(first) }
            return
        }
        switch step {
        case .left: place = max(0, place - 1)
        case .right: place = min(files.count - 1, place + 1)
        case .up: if place >= columns { place -= columns }
        // From above the end of a shorter row, down goes to its last one.
        case .down: if place / columns < (files.count - 1) / columns { place = min(files.count - 1, place + columns) }
        }
        pick(files[place])
    }
    mutating func pick(_ file: String) { (at, chosen) = (file, [file]) }
    mutating func all(_ files: [String]) { chosen = Set(files) }
    /// Forgets those that have left.
    mutating func keep(_ files: [String]) {
        chosen.formIntersection(files)
        if let file = at, !files.contains(file) { at = nil }
    }
    /// The chosen ones, as they stand on the shelf.
    func files(in all: [String]) -> [String] { all.filter(chosen.contains) }
}

enum ShelfKey: Equatable { case step(ShelfChoice.Step), open, remove, all, copy, paste }

/// Hears the keys for the shelf. It draws nothing and takes no clicks.
struct ShelfKeys: NSViewRepresentable {
    let press: (ShelfKey) -> Void

    func makeNSView(context _: Context) -> Area { Area(press) }
    func updateNSView(_ area: Area, context _: Context) { area.press = press }

    final class Area: NSView {
        var press: (ShelfKey) -> Void
        init(_ press: @escaping (ShelfKey) -> Void) {
            self.press = press
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            DispatchQueue.main.async { [weak self] in if let self { window?.makeFirstResponder(self) } }
        }
        private static let plain: [UInt16: ShelfKey] = [
            123: .step(.left), 124: .step(.right), 125: .step(.down), 126: .step(.up), 36: .open, 76: .open, 51: .remove, 117: .remove,
        ]
        override func keyDown(with event: NSEvent) {
            guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]), let key = Self.plain[event.keyCode] else {
                return super.keyDown(with: event)
            }
            press(key)
        }
        /// Shortcuts with Cmd come this way. There is no menu that would take them.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command else { return false }
            let letters: [String: ShelfKey] = ["a": .all, "c": .copy, "v": .paste]
            // Cmd + Delete is what Finder takes, so it works here as well.
            guard let key = letters[event.charactersIgnoringModifiers ?? ""] ?? ([51, 117].contains(event.keyCode) ? .remove : nil) else { return false }
            press(key)
            return true
        }
    }
}
