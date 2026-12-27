import SwiftUI

/// Settings under one name. The rare ones wait behind "more" at its end.
struct SettingGroup: Identifiable {
    let title: String, target: Target, all: [Setting]
    /// Those that show without asking, and how many of all the person has set.
    let first: [Setting], changed: Int
    var more: Int { all.count - first.count }
    /// Where the app remembers that it is open.
    let id: String
}

extension SettingsModel {
    /// The settings of one place in their groups, in the order of the list. What does nothing at the moment is left out, unless the person has set it.
    func groups(_ list: [Setting], _ t: Target) -> [SettingGroup] {
        let shown = SettingsList.calm(list).filter { !$0.hidden && (isSet($0, t) || waits($0, t) == nil) }
        let titles = shown.map(\.section).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        // What has no title is the place's own, and comes first.
        return (titles.filter(\.isEmpty) + titles.filter { !$0.isEmpty }).map { title in
            let all = shown.filter { $0.section == title }
            let first = all.filter { !$0.advanced || isSet($0, t) }
            // A button for a single one would take as much room as the setting itself.
            return SettingGroup(
                title: title, target: t, all: all, first: all.count - first.count == 1 ? all : first, changed: all.filter { isSet($0, t) }.count,
                id: Self.fold(t, title))
        }
    }
    /// The launcher's file spells everything out, so there only what differs from its start value counts.
    static func isSet(_ own: Any?, _ s: Setting, _ t: Target) -> Bool {
        guard let own else { return false }
        return !t.isLauncher || s.fallback.map { TomlEdit.literal($0) != TomlEdit.literal(own) } ?? false
    }
    func isSet(_ s: Setting, _ t: Target) -> Bool { Self.isSet(own(t, s.key), s, t) }

    // MARK: what does nothing
    /// Why a setting does nothing where it stands, in words. nil when it counts.
    func waits(_ s: Setting, _ t: Target) -> String? { waits(s, t, after: []) }
    /// `after` are the settings that led here. An extension may have two that need each other.
    private func waits(_ s: Setting, _ t: Target, after: [String]) -> String? {
        if case .widget(let name) = t, !(s.idle.isEmpty && s.only.isEmpty) {
            let type = config.type(name)
            if s.idle.contains(type) || !(s.only.isEmpty || s.only.contains(type)) { return "This widget makes no use of it." }
        }
        if let other = neighbours(t).first(where: { $0.key == s.yields }), !after.contains(other.key), waits(other, t, after: after + [s.key]) == nil,
            Self.fits(own(t, other.key) ?? inherited(t, other), [])
        {
            return "“\(other.name)” decides this."
        }
        guard let key = s.needs.first, !after.contains(key), let other = neighbours(t).first(where: { $0.key == key }) else { return nil }
        if let why = waits(other, t, after: after + [s.key]) { return why }
        let wanted = Array(s.needs.dropFirst())
        if Self.fits(own(t, key) ?? inherited(t, other), wanted) { return nil }
        if heirs(of: s.key, t).contains(where: { Self.fits(config.root.get($0.path + [key]), wanted) }) { return nil }
        guard wanted.isEmpty else {
            let names = wanted.map { $0 == "false" ? "off" : SettingRow.spoken($0) }
            return "Counts while “\(other.name)” is \(names.formatted(.list(type: .or).locale(Locale(identifier: "en_GB"))))."
        }
        return other.type == "switch" ? "Counts while “\(other.name)” is on." : "Counts once “\(other.name)” is set."
    }
    /// Whether a value is one of these, or without any, something and not nothing.
    private static func fits(_ value: Any?, _ wanted: [String]) -> Bool {
        let said = (value as? Bool).map { $0 ? "true" : "false" } ?? (value as? Double).map { TomlEdit.literal($0) } ?? value as? String
        guard wanted.isEmpty else { return wanted.contains(said ?? "") }
        switch value {
        case let on as Bool: return on
        case let text as String: return !["", "none", "never"].contains(text)
        case let number as Double: return number != 0
        case let list as [Any]: return !list.isEmpty
        default: return false
        }
    }
    /// All settings of the same place.
    private func neighbours(_ t: Target) -> [Setting] {
        switch t {
        case .widget(let name): ownSettings(name) + SettingsList.shared(with: config.type(name))
        case .group: SettingsList.of("group")
        case .state: SettingsList.of("state")
        case .bars: SettingsList.of("bars")
        case .launcher, .shows: []
        default: SettingsList.of(t.path[0])
        }
    }
    /// Those in use that take this setting from here when they have none themselves. The kinds of workspaces never take the opacity.
    private func heirs(of key: String, _ t: Target) -> [Target] {
        func states(_ name: String) -> [Target] {
            key != "background_opacity" && config.type(name) == "workspaces" ? SettingsList.states.map { .state(name, $0) } : []
        }
        switch t {
        case .bar: return config.names.dropFirst().map(Target.bars)
        case .style: return groupNames.map(Target.group) + placed.flatMap { [.widget($0)] + states($0) }
        case .widget(let name): return states(name)
        default: return []
        }
    }
    /// What only this widget or extension has.
    func ownSettings(_ name: String) -> [Setting] {
        SettingsList.calm(Extension.installed(name, dir)?.settings ?? SettingsList.of("widget." + config.type(name)))
    }

    // MARK: open and closed
    /// The kinds of workspaces share theirs with the widget, so that switching between them keeps the page as it is.
    private static func fold(_ t: Target, _ title: String) -> String {
        if case .state(let widget, _) = t { return fold(.widget(widget), title) }
        return (t.path + [title]).joined(separator: "/")
    }
    /// Unless the person has touched it, a group is as its page starts it.
    func isOpen(_ group: SettingGroup, _ start: Bool = false) -> Bool { folds[group.id] ?? start }
    func showsMore(_ group: SettingGroup) -> Bool { folds[group.id + "/more"] ?? false }
    func fold(_ group: SettingGroup, open: Bool) { folds[group.id] = open }
    func fold(_ group: SettingGroup, more: Bool) { folds[group.id + "/more"] = more }
    /// All of them at once, with the rare settings too.
    func fold(_ groups: [SettingGroup], open: Bool) {
        for group in groups {
            fold(group, open: open)
            fold(group, more: open)
        }
    }
    func isAllOpen(_ groups: [SettingGroup]) -> Bool { groups.allSatisfy { isOpen($0) && ($0.more == 0 || showsMore($0)) } }
    /// Opens a page with these settings in sight.
    func open(_ place: String, showing items: [(s: Setting, t: Target)]) {
        open(place)
        for (setting, target) in items {
            folds[Self.fold(target, setting.section)] = true
            if setting.advanced { folds[Self.fold(target, setting.section) + "/more"] = true }
        }
    }

    // MARK: pages
    /// What the page of a widget shows: its own settings, then the shared ones, or those of the kind of workspace that is picked.
    func groups(onPageOf name: String) -> [SettingGroup] {
        let type = config.type(name)
        let all = groups(ownSettings(name) + SettingsList.shared(with: type), .widget(name))
        guard type == "workspaces", !kind.isEmpty else { return all }
        return all.filter(\.title.isEmpty) + groups(SettingsList.of("state"), .state(name, kind))
    }
    /// When the bar shows, how it gets along with the rest of the Mac, and when it starts.
    var behaviour: [SettingGroup] {
        let one = Set(SettingsList.behaviourOfOne.map(\.key))
        // With several bars their screens are beside the edge already.
        return groups(SettingsList.behaviourOfOne.filter { !hasSeveralBars || $0.key != "screens" }, bar)
            + groups(SettingsList.behaviour.filter { !one.contains($0.key) }, .bar)
    }
}

// MARK: drawing
/// Groups under each other: all in sight, or folded, where there are many.
struct SettingGroups: View {
    @ObservedObject var m: SettingsModel
    let groups: [SettingGroup]
    /// How many are open when the page is new. nil shows all of them, with nothing to close.
    var opens: Int?
    /// The name of settings that belong to no group.
    var title = ""
    var body: some View {
        if let opens {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { place, group in
                    let open = m.isOpen(group, place < opens)
                    Fold(title: group.title, about: group.first.map(\.name), changed: group.changed, open: open) {
                        m.fold(group, open: !open)
                    } content: {
                        rows(group)
                    }
                }
            }
        } else {
            ForEach(groups) { group in Card(title: group.title.isEmpty ? title : group.title) { rows(group) } }
        }
    }
    @ViewBuilder private func rows(_ group: SettingGroup) -> some View {
        let more = m.showsMore(group)
        SettingRows(m: m, list: more ? group.all : group.first, t: group.target)
        if group.more > 0 {
            Rectangle().fill(ink("on_surface/0.06")).frame(height: 1).padding(.leading, 14)
            Button {
                withAnimation(.fold) { m.fold(group, more: !more) }
            } label: {
                HStack(spacing: 7) {
                    Symbol(name: more ? "chevron.up" : "chevron.down", size: 9)
                    Text(more ? "Show fewer" : "\(group.more) more")
                    Spacer(minLength: 0)
                }.font(.system(size: 12)).padding(.horizontal, 14).frame(height: 36).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(ink("primary"))
        }
    }
}
/// The way to see all groups of a page at once, with the rare settings too.
struct OpenEverything: View {
    @ObservedObject var m: SettingsModel
    let groups: [SettingGroup]
    var body: some View {
        let all = m.isAllOpen(groups)
        Button {
            withAnimation(.fold) { m.fold(groups, open: !all) }
        } label: {
            HStack(spacing: 7) {
                Symbol(name: all ? "chevron.up" : "chevron.down", size: 10)
                Text(all ? "Close everything" : "Open everything")
            }.padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(ink("primary")).padding(.leading, 4)
    }
}
/// A card that is only its name until it is opened. It says what is in it and how much of that was changed.
struct Fold<C: View>: View {
    let title: String, about: [String]
    var changed = 0
    let open: Bool, press: () -> Void
    @ViewBuilder let content: C
    @State private var over = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.fold) { press() }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).fontWeight(.medium)
                        if !open {
                            Text(about.joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if changed > 0, !open { Text("\(changed) changed").font(.system(size: 11)).foregroundStyle(ink("primary")).fixedSize() }
                    Symbol(name: "chevron.right", size: 10).rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(ink("on_surface_variant"))
                }.padding(.horizontal, 14).frame(height: open ? 44 : 54).contentShape(Rectangle())
            }.buttonStyle(.plain).background(ink(over ? "on_surface/0.04" : "none")).onHover { over = $0 }
                .accessibilityLabel(title).accessibilityValue((open ? "Open" : "Closed") + (changed > 0 ? ", \(changed) changed" : ""))
            if open {
                Rectangle().fill(ink("on_surface/0.06")).frame(height: 1)
                content
            }
        }.frame(maxWidth: .infinity, alignment: .leading).background(ink("on_surface/0.04")).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
extension Animation {
    /// Things open and close quickly, and at once for someone who gets sick from movement.
    fileprivate static var fold: Animation { .snappy(duration: Motion.still ? 0 : 0.22) }
}
