import SwiftUI

/// Search over the settings list. A result is the setting itself, so it can be changed right there.
struct Found: Identifiable {
    let place: String, open: String, items: [(s: Setting, t: Target)]
    var id: String { open }
}
struct Jump: Identifiable {
    let name: String, icon: String, open: String
    var id: String { open + name }
}

extension SettingsModel {
    /// Lower case, one spelling, split into words.
    static func words(_ s: String) -> [String] {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "color", with: "colour").replacingOccurrences(
            of: "center", with: "centre"
        ).replacingOccurrences(of: "grey", with: "gray")
            .replacingOccurrences(of: "wi-fi", with: "wifi").components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    /// Every place where something can be set, in the order in which answers are shown.
    struct Spot {
        let settings: [Setting], target: Target, place: String, open: String
        /// What many places share. It only answers when the place is asked for as well.
        let named: Bool
    }
    var everywhere: [Spot] {
        var all: [Spot] = []
        func add(_ settings: [Setting], _ target: Target, _ place: String, _ open: String, named: Bool = false) {
            all.append(Spot(settings: settings, target: target, place: place, open: open, named: named))
        }
        if hasSeveralBars {
            let one = Set(SettingsList.behaviourOfOne.map(\.key))
            add(SettingsList.looksOfOne, .bar, Bars.title(Config.main), "look.bar." + Config.main)
            for name in config.names.dropFirst() { add(SettingsList.looksOfOne, .bars(name), Bars.fullTitle(name), "look.bar." + name) }
            for name in config.names { add(SettingsList.behaviourOfOne, .bar(called: name), Bars.fullTitle(name), "bar." + name) }
            add(SettingsList.behaviour.filter { !one.contains($0.key) }, .bar, "All bars", "bar")
        } else {
            add(SettingsList.look, .bar, "Whole bar", "look.bar")
            add(SettingsList.behaviour, .bar, "Whole bar", "bar")
        }
        add(SettingsList.of("style"), .style, "All widgets", "look.all widgets")
        add(SettingsList.of("panel"), .panel, "Panels", "look.panels")
        add(SettingsList.of("control"), .control, "Control center", "control")
        add(SettingsList.of("calendar"), .calendar, "Calendar", "control.calendar")
        add(SettingsList.of("weather"), .weather, "Weather", "control.weather")
        add(SettingsList.of("notifications"), .notifications, "Notifications", "notifications")
        add(SettingsList.of("popups"), .popups, "Pop-ups", "notifications.popups")
        add(SettingsList.of("shelf"), .shelf, "Notch shelf", "extensions.shelf")
        add(SettingsList.of("theme"), .theme, "Colours", "colors")
        add(SettingsList.of("wallpaper"), .wallpaper, "Wallpaper", "colors.wallpaper")
        add(SettingsList.of("picker"), .picker, "Wallpaper picker", PanelRequest.pickerPage)
        add(SettingsList.of("zoom"), .zoom, "Zoom", "zoom")
        add(SettingsList.of("launcher"), .pair, "Launcher", "launcher.look")
        if LauncherApp.installed {
            add(launcher.rows.map(\.setting), .shows, "What the launcher shows", "launcher." + Launcher.shown)
            for part in Launcher.parts {
                for path in launcher.sections(part) { add(launcher.settings(path), .launcher(path), "Launcher", "launcher." + part) }
            }
            for id in launcher.features {
                add(SettingsList.calm(launcher.settings(["extensions", id])), .launcher(["extensions", id]), launcher.about(id).name, "extensions.launcher." + id)
            }
        }
        let away = Set(available)
        for w in placed + available {
            let type = config.type(w)
            let a = Self.about(w, config).name
            let place = away.contains(w) ? a + " (not in the bar)" : a
            let open = "widget." + w
            add(ownSettings(w), .widget(w), place, open)
            if type == "workspaces" {
                for (s, n) in [("focused", "Current workspace"), ("occupied", "Workspaces in use"), ("empty", "Empty workspaces")] {
                    add(SettingsList.of("state"), .state(w, s), n, open + "." + s, named: true)
                }
            }
            add(SettingsList.shared(with: type), .widget(w), place, open, named: true)
        }
        for g in groupNames { add(SettingsList.of("group"), .group(g), "Group “\(g)”", "group." + g, named: true) }
        return all
    }
    func find(_ query: String) -> (jumps: [Jump], found: [Found]) {
        let q = Self.words(query)
        guard !q.isEmpty else { return ([], []) }
        let exact = search(q, loose: false)
        return exact.jumps.isEmpty && exact.found.isEmpty ? search(q, loose: true) : exact  // forgive a typing mistake only when nothing else fits
    }
    struct Hit { let setting: Setting, target: Target, place: String, open: String, score: Int }
    /// Every word must fit somewhere; words in the name count most.
    func hits(_ q: [String], loose: Bool) -> [Hit] {
        func hit(_ w: String, _ list: [String]) -> Bool { Self.hit(w, list, loose) }
        return everywhere.flatMap { spot in
            let at = Self.words(spot.place)
            return spot.settings.compactMap { s -> Hit? in
                guard !s.hidden, s.name != s.key else { return nil }
                let name = Self.words(s.name)
                let also = Self.words(s.words + " " + s.key)
                let help = Self.words(s.help + " " + s.section + " " + s.options.joined(separator: " "))
                var score = 0
                var own = false
                var here = false
                for w in q {
                    if hit(w, name) {
                        score += name.first?.hasPrefix(w) == true ? 6 : 5
                        own = true
                    } else if hit(w, also) {
                        score += 4
                        own = true
                    } else if hit(w, at) {
                        score += 3
                        here = true
                    } else if hit(w, help) {
                        score += 1
                        own = true
                    } else {
                        return nil
                    }
                    if spot.named, hit(w, at) { here = true }
                }
                return !spot.named || (own && here) ? Hit(setting: s, target: spot.target, place: spot.place, open: spot.open, score: score) : nil
            }
        }
    }
    private static func hit(_ w: String, _ list: [String], _ loose: Bool) -> Bool {
        list.contains {
            $0.hasPrefix(w) || (loose && w.count > 3 && SettingsList.distance(w, String($0.prefix(w.count))) <= 1)
                || (loose && w.count > 3 && SettingsList.distance(w, $0) <= 2)
        }
    }
    private func search(_ q: [String], loose: Bool) -> (jumps: [Jump], found: [Found]) {
        func hit(_ w: String, _ list: [String]) -> Bool { Self.hit(w, list, loose) }
        func best(_ list: [Hit]) -> [Hit] { list.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element) }
        var out: [[Hit]] = []
        for one in hits(q, loose: loose) {
            if let i = out.firstIndex(where: { $0[0].open == one.open }) { out[i].append(one) } else { out.append([one]) }
        }
        out = out.map(best)
        var jumps: [Jump] = []
        func jump(_ n: String, _ icon: String, _ open: String, _ more: String = "") {
            let list = Self.words(n + " " + more)
            if q.allSatisfy({ hit($0, list) }) { jumps.append(Jump(name: n, icon: icon, open: open)) }
        }
        for p in Page.all { jump(p.name, p.icon, p.id, p.words) }
        if hasSeveralBars { for name in config.names { jump(Bars.fullTitle(name), "menubar.rectangle", "bar." + name, "bar screen edge position") } }
        for w in placed + available {
            let a = Self.about(w, config)
            jump(a.name, a.icon, "widget." + w, "widget")
        }
        for g in groupNames { jump(g, "rectangle.3.group", "group." + g, "group") }
        for n in names("looks", "toml") { jump(n.capitalized, "paintbrush", "look", "look style") }
        for n in names("palettes", "json") { jump(n.replacingOccurrences(of: "-", with: " ").capitalized, "circle.lefthalf.filled", "colors", "palette theme") }
        for one in addOns { jump(one.name, one.icon, "extensions." + one.id, "extension " + one.words) }
        for one in moreAddOns { jump(one.name, one.icon, "extensions", "extension install " + one.words) }
        if LauncherApp.installed {
            for c in launcher.commands where c.owner != Launcher.yours { jump(c.name, "command", "launcher.commands", c.id + " command launcher") }
        }
        let sorted = out.enumerated().sorted { ($1.element[0].score, $0.offset) < ($0.element[0].score, $1.offset) }.map(\.element)
        return (
            Array(jumps.prefix(8)),
            sorted.prefix(12).map { list in Found(place: list[0].place, open: list[0].open, items: list.prefix(8).map { (s: $0.setting, t: $0.target) }) }
        )
    }
    /// "look", "look.panels", "look.bar.side", "bar.side", "widget.weather", "widget.weather.side", "widget.workspaces.empty", "group.system"
    func open(_ place: String) {
        let parts = place.split(separator: ".").map(String.init)
        guard let first = parts.first else { return }
        let isAtTheBar = page == "bar" && query.isEmpty
        query = ""
        widget = nil
        addOn = nil
        kind = ""
        switch first {
        case "find": query = parts.dropFirst().joined(separator: ".")
        case "widget", "group":
            page = "bar"
            if parts.count > 1 {
                widget = first + "." + parts[1]
                if !isAtTheBar { pick(theOneWith: parts[1]) }  // from somewhere else, so nobody has said which bar
                if parts.count > 2, SettingsList.states.contains(parts[2]) { kind = parts[2] } else { pick(parts.dropFirst(2)) }
            }
        case "bar":
            page = first
            pick(parts.dropFirst())
        case "look":
            page = first
            if parts.count > 1 {
                lookPart = parts[1]
                if lookPart == "bar" { pick(parts.dropFirst(2)) }
            }
        case "colors":
            page = first
            colorsPart = parts.count > 1 && ["wallpaper", "picker"].contains(parts[1]) ? parts[1] : "colours"
        case "extensions":
            page = first
            if parts.count > 1 { addOn = parts.dropFirst().joined(separator: ".") }
        case "desktops":
            page = first
            savingDesktop = parts.count > 1 && parts[1] == "save" ? "" : nil
        case "launcher":
            page = first
            if parts.count > 1 { launcherPart = parts[1] }
        default: page = Page.all.contains { $0.id == first } ? first : "bar"
        }
    }
}

extension SettingsModel {
    /// A bar by its name, which may hold dots.
    private func pick(_ parts: ArraySlice<String>) {
        let name = parts.joined(separator: ".")
        if config.names.contains(name) { picked = name }
    }
    private func pick(theOneWith name: String) {
        func has(_ bar: Config) -> Bool { bar.widgets.contains(name) || bar.groupOf.values.contains(name) }
        if !has(shown), let bar = config.bars.first(where: has) { picked = bar.name }
    }
}

struct SearchField: View {
    @ObservedObject var m: SettingsModel
    @FocusState private var on: Bool
    var body: some View {
        HStack(spacing: 7) {
            Symbol(name: "magnifyingglass", size: 12).foregroundStyle(ink("on_surface_variant"))
            TextField("Search settings", text: $m.query).textFieldStyle(.plain).focused($on).onExitCommand {
                m.query = ""
                on = false
            }
            if !m.query.isEmpty {
                Button {
                    m.query = ""
                } label: {
                    Symbol(name: "xmark.circle.fill", size: 12).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(ink("on_surface_variant")).help("Clear")
            }
        }.padding(.horizontal, 10).frame(width: 220, height: 30).background(ink("on_surface/0.07"), in: RoundedRectangle(cornerRadius: 8)).overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(ink(on ? "primary" : "none"), lineWidth: 1.5)
        )
        .onChange(of: m.searching) { on = true }.onChange(of: on) { if $1 { m.meetLauncher() } }.help("Search settings (⌘F)")
    }
}
struct ResultsPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        let r = m.find(m.query)
        if !r.jumps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Go to").font(.system(size: 12, weight: .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4)
                Flow(spacing: 8) {
                    ForEach(r.jumps) { j in
                        Button {
                            m.open(j.open)
                        } label: {
                            HStack(spacing: 7) {
                                Symbol(name: j.icon, size: 12)
                                Text(j.name)
                            }.padding(.horizontal, 11).frame(height: 32).background(ink("on_surface/0.06"), in: RoundedRectangle(cornerRadius: 8)).contentShape(
                                Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        ForEach(r.found) { f in
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    m.open(f.open, showing: f.items)
                } label: {
                    HStack(spacing: 5) {
                        Text(f.place)
                        Symbol(name: "chevron.right", size: 9)
                    }.font(.system(size: 12, weight: .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.leading, 4).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Open this page")
                Card {
                    ForEach(Array(f.items.enumerated()), id: \.element.s.key) { i, x in
                        if i > 0 { Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14) }
                        SettingRow(m: m, s: x.s, t: x.t)
                    }
                }
            }
        }
        if r.jumps.isEmpty && r.found.isEmpty {
            VStack(spacing: 6) {
                Text("Nothing found for “\(m.query)”").fontWeight(.semibold)
                Text("Try a simpler word, such as colour, size or space.").foregroundStyle(ink("on_surface_variant"))
            }.frame(maxWidth: .infinity).padding(.top, 70)
        }
    }
}
