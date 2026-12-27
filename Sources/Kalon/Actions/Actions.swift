import AppKit

/// Something a click, a scroll, a shortcut or another program can make Kalon do.
struct Action {
    let name: String, title: String
    /// A picture for it, and what else people call it. Both are for the launcher.
    var symbol = "menubar.rectangle", words = ""
    /// Shown as a choice in the settings app.
    var listed = true
    /// A command in the launcher. Not for what the launcher finds or does by itself.
    var launcher = true
    /// Never for an extension or another program, because work could be lost.
    var personal = false
    let run: () -> Void
}

/// An action that needs a word more, such as "volume.set.40" or "sound.output.AirPods".
struct TypedAction {
    let name: String, title: String, symbol: String, words: String
    /// What may be typed.
    let hint: String
    /// Opens when the words fit nothing, so that it can be chosen there.
    var panel: String?
    /// What to do about these words, or nil when they fit nothing. Asking does nothing yet.
    let take: (String) -> (() -> Void)?
}

/// Every click, scroll and button goes through here.
enum Actions {
    /// Who asks decides what is allowed. Only the person's own settings may run commands or press keys.
    enum Origin { case person, stranger }

    static let all: [Action] = music + levels + workspaces + connections + screen + zoom + recording + notes + session + system
    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    /// Earlier names of actions, as they may still stand in a settings file.
    private static let earlier = ["raymarch.open": "launcher.open"]
    static func current(_ action: String) -> String { earlier[action] ?? action }

    /// Whether these words are an action of Kalon's own, rather than a command for the shell.
    static func isNamed(_ given: String) -> Bool {
        let action = current(given)
        let parts = action.split(separator: ".", maxSplits: 1).map(String.init)
        guard byName[action] == nil, action != "none", !action.isEmpty else { return true }
        guard parts.count == 2 else { return false }
        return ["panel", "settings", "send", "tray", "keys", "link"].contains(parts[0]) || (parts[0] == "bar" && BarChange(parts[1]) != nil)
            || find(typed: action).map { $0.take($1) != nil } == true
    }
    /// "volume.set.40" is "volume.set" with "40".
    private static func find(typed action: String) -> (TypedAction, String)? {
        typed.first { action.hasPrefix($0.name + ".") }.map { ($0, action.dropFirst($0.name.count + 1).trimmingCharacters(in: .whitespaces)) }
    }
    /// "muisc.next" is meant for Kalon and not for the shell, so it deserves a word instead of silence.
    static func looksMisspelt(_ action: String) -> Bool { action.range(of: #"^[a-z]+\.[a-z_]+$"#, options: .regularExpression) != nil && !isNamed(action) }

    /// Web pages only, so nothing on this Mac is opened by an extension.
    private static func openLink(_ address: String) -> Bool {
        guard let url = URL(string: address), url.scheme == "https", url.host()?.isEmpty == false else { return false }
        return Rehearsal.quiet || NSWorkspace.shared.open(url)
    }
    /// A choice or a typed number in an extension's panel: one of its own settings, and only a value that Settings offers as well.
    private static func change(_ key: String, to value: SentValue, of widget: String) -> Bool {
        guard case .text(let value) = value, let dir = Skin.config?.dir,
            let setting = Extension.installed(widget, dir)?.settings.first(where: { $0.key == key })
        else { return false }
        switch setting.type {
        case "choice" where setting.options.contains(value): Bridges.current.put(key, TomlEdit.literal(value), of: widget)
        case "number":
            guard let number = Double(value), (setting.min...setting.max).contains(number), setting.step < 1 || number == number.rounded() else { return false }
            Bridges.current.put(key, TomlEdit.literal(number), of: widget)
        default: return false
        }
        return true
    }
    private static let captures: Set = ["record.screen", "record.region", "record.window", "record.toggle", "shot.screen", "shot.region", "shot.window"]
    /// `false` when a stranger asked for something only the person may do.
    @discardableResult
    static func perform(_ given: String, by origin: Origin = .person, from view: NSView? = nil, widget: String? = nil, value: SentValue? = nil) -> Bool {
        let action = current(given)
        if action.isEmpty || action == "none" { return true }
        // A click in an extension's panel: only one that was allowed to record may do anything with recordings and screenshots. Another
        // program (the launcher's command is one) may only start and stop, never copy or open one. Anyone may stop.
        if action.hasPrefix("record.") || action.hasPrefix("shot."), action != "record.stop", origin == .stranger,
            !(widget.map(Extension.mayRecord) ?? captures.contains(action))
        {
            NSLog("Kalon: refused “\(action)” from \(widget ?? "another program")")
            return false
        }
        if let known = byName[action] {
            if known.personal, origin != .person {
                NSLog("Kalon: refused “\(action)”, which only you may do")
                return false
            }
            known.run()
            return true
        }
        if let (known, words) = find(typed: action) {
            if let act = known.take(words) {
                act()
                return true
            }
            if let panel = known.panel {
                Bridges.current.openPanel(panel, from: view, widget: nil)
                return true
            }
        }
        let parts = action.split(separator: ".", maxSplits: 1).map(String.init)
        let rest = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "panel": Bridges.current.openPanel(rest, from: view, widget: widget)
        case "settings": Bridges.current.openSettings(rest)
        case "send": if let widget { Bridges.current.send(rest, value, to: widget) }
        case "setting":
            guard let widget, let value, change(rest, to: value, of: widget) else {
                NSLog("Kalon: refused to change “\(rest)” of \(widget ?? "another program")")
                return false
            }
        case "bar" where BarChange(rest) != nil: Bridges.current.change(BarChange(rest)!)
        case "link":
            if !openLink(rest) {
                NSLog("Kalon: refused the link “\(rest)”")
                return false
            }
        case "tray": Bridges.current.openMenu(of: rest)
        case "keys" where origin == .person: Keys.press(rest, byLetter: true)
        case _ where origin == .person: Bridges.current.runCommand(action, for: widget)
        default:
            NSLog("Kalon: refused “\(action)”, which came from an extension or another program")
            return false
        }
        return true
    }
}

/// One of the few things about the bars that may be changed by name, such as "position.left". Only values that exist are accepted.
enum BarChange: Equatable {
    /// An edge for the main bar, "position.left", or for another one, "position.NAME.left".
    case position(String, of: String)
    /// Hides one bar until it is asked for again.
    case toggle(String)
    case look(String)
    case colors(String)
    /// Light or dark, for a bar that does not follow macOS.
    case mode(String)
    /// A bar saved under this name.
    case use(String)
    /// Keeps the bar as it is now under this name.
    case save(String)
    /// A whole desktop saved under this name.
    case desktop(String)
    init?(_ words: String) {
        let parts = words.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[1].contains("/") else { return nil }
        switch parts[0] {
        case "position":
            // A name may hold dots, an edge does not.
            var words = parts[1].components(separatedBy: ".")
            guard let edge = words.popLast(), BarPlaces.edges.contains(edge), !words.contains("") else { return nil }
            self = .position(edge, of: words.isEmpty ? Config.main : words.joined(separator: "."))
        case "toggle": self = .toggle(parts[1])
        case "look": self = .look(parts[1])
        case "colors": self = .colors(parts[1])
        case "mode" where ["light", "dark"].contains(parts[1]): self = .mode(parts[1])
        case "save" where Shelf.safe(parts[1]) != nil: self = .save(parts[1])
        case "use" where Shelf.safe(parts[1]) != nil: self = .use(parts[1])
        case "desktop" where Shelf.safe(parts[1]) != nil: self = .desktop(parts[1])
        default: return nil
        }
    }
    var words: String {
        switch self {
        case .position(let edge, let name): name == Config.main ? "position.\(edge)" : "position.\(name).\(edge)"
        case .toggle(let name): "toggle.\(name)"
        case .look(let name): "look.\(name)"
        case .colors(let name): "colors.\(name)"
        case .mode(let side): "mode.\(side)"
        case .use(let name): "use.\(name)"
        case .save(let name): "save.\(name)"
        case .desktop(let name): "desktop.\(name)"
        }
    }
}

/// What an action needs from the program it runs in. The bar does these itself; the panel program asks the bar.
protocol Bridge {
    func openPanel(_ kind: String, from view: NSView?, widget: String?)
    func openMenu(of app: String)
    func openSettings(_ page: String)
    func send(_ message: String, _ value: SentValue?, to widget: String)
    func change(_ change: BarChange)
    func runCommand(_ command: String, for widget: String?)
    func bar(_ order: BarOrder)
    /// Shows or hides one of other apps' icons.
    func icon(_ name: String, shown: Bool)
    func set(volume: Float, of app: String)
    func note(_ act: NoteAct, _ id: String?)
    func held(_ act: HeldAct)
    /// Puts a wallpaper among the favourites, or takes it out.
    func star(wallpaper name: String)
    /// Keeps the way the wallpaper picker lays out its tiles.
    func use(pickerLook name: String)
    func arrange(_ buttons: ButtonOrder)
    /// Changes one setting of one widget in the person's file.
    func put(_ key: String, _ literal: String, of widget: String)
    /// Switches events on, or keeps which calendars are left out.
    func calendar(_ change: CalendarChange)
}
/// What goes with a message to an extension: where a slider stands, or what was typed.
enum SentValue: Codable, Equatable {
    case number(Double)
    case text(String)
}
enum BarOrder: String {
    case toggle, reload, config, quit, awake, lid, appleMenu, wmRoom, next, wallpaper, desktopBack
    case recordToggle, recordScreen, recordRegion, recordWindow, recordStop, recordOpen, recordShow, recordCopy, recordShrink
    case shotScreen, shotRegion, shotWindow, shotOpen, shotShow, shotCopy
    case zoomIn, zoomOut, zoomReset, zoomToggle
}
enum Bridges { static var current: Bridge = NoBridge() }

/// Used by the settings app, which only lists actions.
struct NoBridge: Bridge {
    func openPanel(_: String, from _: NSView?, widget _: String?) {}
    func openMenu(of _: String) {}
    func openSettings(_: String) {}
    func send(_: String, _: SentValue?, to _: String) {}
    func change(_: BarChange) {}
    func runCommand(_: String, for _: String?) {}
    func bar(_: BarOrder) {}
    func icon(_: String, shown _: Bool) {}
    func set(volume _: Float, of _: String) {}
    func note(_: NoteAct, _: String?) {}
    func held(_: HeldAct) {}
    func star(wallpaper _: String) {}
    func use(pickerLook _: String) {}
    func arrange(_: ButtonOrder) {}
    func put(_: String, _: String, of _: String) {}
    func calendar(_: CalendarChange) {}
}
