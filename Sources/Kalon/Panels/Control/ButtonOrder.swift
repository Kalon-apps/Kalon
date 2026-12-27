import SwiftUI

/// The buttons on the first page of the control center: which there are, in what order, and which show only their icon.
struct ButtonOrder: Codable, Equatable {
    private(set) var list: [String], small: [String]
    /// "Words on the buttons". Without them all are small, whatever `small` says.
    private(set) var words: Bool
    init(_ config: Config) {
        list = config.list("control", "shortcuts")
        small = config.list("control", "small")
        words = config.flag("control", "labels")
    }

    func isSmall(_ name: String) -> Bool { !words || small.contains(name) }
    mutating func arrange(_ new: [String]) { list = new }
    mutating func add(_ name: String) { if !list.contains(name) { list.append(name) } }
    mutating func remove(_ name: String) {
        list.removeAll { $0 == name }
        small.removeAll { $0 == name }
    }
    mutating func resize(_ name: String, small isSmall: Bool) {
        guard isSmall != self.isSmall(name) else { return }
        if !words { (words, small) = (true, list) }  // the first with words again: from now on each has its own size
        small.removeAll { $0 == name }
        if isSmall { small.append(name) }
    }
    /// One place back or on.
    mutating func move(_ name: String, by step: Int) {
        guard let now = list.firstIndex(of: name), list.indices.contains(now + step) else { return }
        list.swapAt(now, now + step)
    }

    /// The settings with these buttons. Only what differs is written, and what is so anyway needs no line.
    func text(_ text: String, instead config: Config) -> String {
        let before = Self(config)
        var text = text
        func put(_ key: String, _ new: Any, _ old: Any) {
            guard TomlEdit.literal(new) != TomlEdit.literal(old) else { return }
            let usual = SettingsList.of("control").first { $0.key == key }?.fallback
            text = TomlEdit.set(text, ["control"], key, usual.map(TomlEdit.literal) == TomlEdit.literal(new) ? nil : new)
        }
        put("shortcuts", list as [Any], before.list as [Any])
        put("small", list.filter(small.contains) as [Any], before.small as [Any])
        put("labels", words, before.words)
        return text
    }
}

/// Those that are on the page now. Arranged there by hand, each change goes to the settings at once.
final class ControlButtons: ObservableObject {
    static let shared = ControlButtons()
    @Published var editing = false
    @Published private(set) var order = ButtonOrder(Config(user: [:], dir: Shelf.folder))
    private(set) var folder = Shelf.folder
    /// The bar writes it down.
    var put: (ButtonOrder) -> Void = { Bridges.current.arrange($0) }
    /// What the panel opens with.
    func load(_ config: Config, editing: Bool = false) {
        folder = config.dir
        order = ButtonOrder(config)
        self.editing = editing
    }
    /// What could be there too.
    var others: [String] { Shortcut.offered(folder).filter { !order.list.contains($0) } }
    func change(_ change: (inout ButtonOrder) -> Void) {
        var new = order
        change(&new)
        guard new != order else { return }
        withAnimation(.snappy(duration: Motion.still ? 0 : 0.25)) { order = new }
        put(new)
    }

    /// What a key does to the one that is chosen, and which is chosen then. nil when it is no key for this.
    func press(_ key: KeyEquivalent, _ held: EventModifiers, on name: String) -> String? {
        let all = order.list + others
        guard let place = all.firstIndex(of: name) else { return nil }
        let isThere = order.list.contains(name)
        switch key {
        case .leftArrow, .upArrow, .rightArrow, .downArrow:
            let step = key == .leftArrow || key == .upArrow ? -1 : 1
            guard held.contains(.command) || held.contains(.option) else { return all[min(max(place + step, 0), all.count - 1)] }
            if isThere { change { $0.move(name, by: step) } }
            return name
        case .return, .space:
            change { isThere ? $0.resize(name, small: !$0.isSmall(name)) : $0.add(name) }
            return name
        case .delete, .deleteForward:
            guard isThere else { return name }
            change { $0.remove(name) }
            return order.list.isEmpty ? nil : order.list[min(place, order.list.count - 1)]
        default: return nil
        }
    }
}
