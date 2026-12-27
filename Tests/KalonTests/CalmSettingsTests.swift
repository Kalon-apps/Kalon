import Foundation
import Testing

@testable import Kalon

/// The pages of the settings app stay calm: few settings at once, and still all of them.
@MainActor @Suite struct CalmSettings {
    init() { #expect(Project.ready) }
    private static let text = """
        [bar]
        left = ["workspaces", "clock", "music"]
        right = ["sys", "battery", "tray"]
        [group.sys]
        widgets = ["wifi", "volume"]
        [bars.side]
        position = "left"
        """
    private let home = Home(text)
    private func model(_ more: String = "") -> SettingsModel {
        home.write(Self.text + "\n" + more)
        return SettingsModel(file: home.file)
    }
    private func keys(_ groups: [SettingGroup], _ title: String) -> [String] { groups.first { $0.title == title }.map { $0.first.map(\.key) } ?? [] }
    private func all(_ groups: [SettingGroup]) -> Set<String> { Set(groups.flatMap { $0.all.map(\.key) }) }
    private func widget(_ model: SettingsModel, _ name: String) -> [SettingGroup] {
        model.groups(model.ownSettings(name) + SettingsList.shared(with: model.config.type(name)), .widget(name))
    }

    // MARK: nothing is lost
    /// What the app could reach before there were groups, written down by that version.
    private static let before = [
        "bar":
            "hide_apple_menu wm_room wm_gap background_opacity blur thickness margin margin_ends padding gap background opacity radius corners border border_width shadow animation auto_hide fullscreen screens start_at_login",
        "bars":
            "background_opacity blur thickness margin margin_ends padding gap background opacity radius corners border border_width shadow animation auto_hide fullscreen screens",
        "style":
            "font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding height inset radius corners background background_opacity border border_width hover_background tooltip opacity right_click",
        "panel": "font size background border border_width radius padding attached animation distance background_opacity blur shadow",
        "control": "cards shortcuts labels pages remember sidebar width",
        "weather": "town units",
        "notifications": "enabled position seconds leave_alone width",
        "popups": "show position seconds",
        "picker": "look hints background blur tint tile_size rows columns beside tile_gap dim",
        "wallpaper": "folder change order light_folder dark_folder",
        "theme": "mode eink command colors",
        "group":
            "font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity gap separator fold fold_delay enabled right_click",
        "state": "font size weight foreground height radius background background_opacity border border_width width",
        "launcher": "match_colors match_shape",
        "shelf": "keep",
        "widget.workspaces":
            "style gap width hide_empty label_on separator sliding labels font size weight foreground detail detail_font detail_size detail_weight offset icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon right_click middle_click scroll_up scroll_down on_hover",
        "widget.clock":
            "format vertical_format timezone font size weight foreground detail detail_font detail_size detail_weight offset icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.music":
            "player art art_size art_radius artist hide_when font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.battery":
            "value icon_style low low_color charging_color hide_when font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.wifi":
            "show_name font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.bluetooth":
            "hide_when font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.volume":
            "text font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.brightness":
            "text font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.privacy":
            "screen show_app active_color hide_idle idle_color gap watch font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.modes":
            "show gap foreground icon_size padding margin height radius corners background background_opacity border border_width hover_background opacity enabled min_width right_click middle_click scroll_up scroll_down on_hover",
        "widget.tray":
            "icon_colors badges real_icons gap hide icons font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon middle_click scroll_up scroll_down on_hover",
        "widget.app":
            "font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.control":
            "font weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.notifications":
            "count hide_when font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.shelf":
            "hide_when font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.session":
            "font weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.text":
            "content font size weight foreground detail detail_font detail_size detail_weight offset icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.spacer":
            "width font weight foreground detail detail_font detail_size detail_weight offset icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity label enabled min_width max_width icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.script":
            "run every stream font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
        "widget.extension":
            "font size weight foreground detail detail_font detail_size detail_weight offset icon_size icon_color icon_gap icon_side padding margin height radius corners background background_opacity border border_width hover_background tooltip opacity text label enabled min_width max_width icon show_icon click right_click middle_click scroll_up scroll_down on_hover",
    ]
    /// Every setting of a page, whether it shows, waits behind "more" or does nothing at the moment. The search leads to the last ones.
    @Test func everySettingCanStillBeReached() {
        let model = model()
        let now = Dictionary(grouping: model.everywhere) { spot -> String in
            if case .state = spot.target { return "state" }
            if case .widget(let name) = spot.target { return "widget." + model.config.type(name) }
            if case .group = spot.target { return "group" }
            if case .bars = spot.target { return "bars" }
            return spot.target.path[0]
        }.mapValues { Set($0.flatMap { $0.settings.filter { !$0.hidden }.map(\.key) }) }
        for (place, words) in Self.before {
            let then = Set(words.split(separator: " ").map(String.init))
            let type = place.split(separator: ".").last.map(String.init) ?? ""
            // Kinds of widgets that are not in this bar are looked up in the list.
            let found = now[place] ?? Set((SettingsList.of(place) + SettingsList.shared(with: type)).filter { !$0.hidden }.map(\.key))
            #expect(then.subtracting(found).isEmpty, "\(place)")
        }
    }
    /// Set everything, so that nothing may hide, and count what the groups hold.
    @Test func whateverIsSetIsOnItsPage() {
        for type in WidgetKinds.ready {
            let list = SettingsList.of("widget." + type) + SettingsList.shared(with: type)
            let model = model("[widget.\(type)]\n" + Self.lines(list))
            #expect(model.problem == nil, "\(type): \(model.problem ?? "")")
            let groups = widget(model, type)
            #expect(all(groups) == Set(list.filter { !$0.hidden }.map(\.key)), "\(type)")
            #expect(groups.allSatisfy { $0.more == 0 && $0.changed == $0.all.count }, "\(type)")
        }
    }
    /// Lines for a settings file that say what is so anyway.
    private static func lines(_ list: [Setting]) -> String {
        func usual(_ s: Setting) -> Any {
            if let value = s.fallback { return value }
            switch s.type {
            case "number", "spacing": return s.min
            case "switch": return true
            case "color": return "primary"
            case "list", "shown", "arrange": return ["x"] as [Any]
            default: return s.options.first ?? "none"
            }
        }
        return list.filter { !$0.hidden }.map {
            $0.type == "icons" ? "\($0.key) = { a = \"gear\" }" : "\($0.key) = \(TomlEdit.literal(usual($0)))"
        }.joined(separator: "\n") + "\n"
    }

    // MARK: groups
    @Test func theSameGroupsForEveryWidget() {
        let model = model()
        let names = ["", "Text", "Colours", "Icon", "Size and shape", "Clicks and pointer"]
        for name in ["clock", "wifi", "music", "battery"] {
            #expect(widget(model, name).map(\.title) == names, "\(name)")
        }
        #expect(model.groups(SettingsList.of("group"), .group("sys")).map(\.title).sorted() == names.sorted())
        #expect(widget(model, "workspaces").map(\.title) == names.filter { $0 != "Icon" }, "it has none")
        let looks = SettingsList.of("style") + SettingsList.of("panel") + SettingsList.look
        #expect(Set(looks.filter { !$0.hidden }.map(\.section)).isSubset(of: Set(names).union(["How they open"])))
    }
    @Test func noNameTwiceInAGroup() {
        let model = model()
        var pages = WidgetKinds.ready.map { widget(model, $0) }
        pages += SettingsList.states.map { model.groups(SettingsList.of("state"), .state("workspaces", $0)) }
        pages += [("style", Target.style), ("panel", .panel), ("control", .control), ("picker", .picker), ("group", .group("sys"))].map {
            model.groups(SettingsList.of($0.0), $0.1)
        }
        pages += [model.groups(SettingsList.look, .bar), model.groups(SettingsList.looksOfOne, .bars("side")), model.behaviour]
        #expect(pages.contains { $0.count > 3 })
        for groups in pages {
            #expect(Set(groups.map(\.title)).count == groups.count, "\(groups.map(\.title))")
            for group in groups {
                let names = group.all.map(\.name)
                #expect(Set(names).count == names.count && !names.isEmpty && names.allSatisfy { !$0.isEmpty }, "\(group.title): \(names)")
            }
        }
    }
    /// The point of it all: how much there is to read when a page opens, and in one opened group.
    @Test func aPageStartsShort() {
        let model = model()
        for type in WidgetKinds.ready {
            let groups = widget(model, type)
            #expect(groups[0].title.isEmpty && groups[0].first.count <= 8, "\(type)")
            #expect(groups.allSatisfy { $0.first.count <= 8 && $0.more != 1 }, "\(type): \(groups.map { ($0.title, $0.first.count, $0.more) })")
        }
    }
    @Test func rareOnesWaitAtTheEnd() {
        let model = model()
        let size = widget(model, "clock").first { $0.title == "Size and shape" }
        #expect(size?.first.map(\.key) == ["padding", "margin", "height", "radius"] && size?.more == 3)
    }

    // MARK: what does nothing
    @Test(arguments: [
        ("clock", "border_width", "border = \"primary\""), ("clock", "background_opacity", "background = \"primary\""), ("wifi", "icon_side", ""),
        ("music", "art_size", "art = true"), ("workspaces", "label_on", "style = \"numbers\""), ("workspaces", "labels", "label_on = \"in use\""),
        ("clock", "corners", "radius = 4"), ("privacy", "idle_color", "hide_idle = false"),
    ])
    func itShowsWhenItCounts(_ name: String, _ key: String, _ with: String) {
        let groups = widget(model("[widget.\(name)]\n\(with)\n"), name)
        #expect(all(groups).contains(key))
    }
    @Test(arguments: [
        ("clock", "border_width", ""), ("clock", "border_width", "border = \"none\""), ("clock", "background_opacity", ""),
        ("wifi", "icon_side", "show_icon = false"),
        ("music", "art_size", "art = false"), ("workspaces", "label_on", "style = \"dots\""), ("workspaces", "labels", "label_on = \"none\""),
        ("workspaces", "labels", "style = \"dots\""), ("clock", "corners", "radius = 0"), ("privacy", "idle_color", ""), ("wifi", "detail", ""),
        ("workspaces", "icon", ""), ("tray", "max_width", ""),
    ])
    func itHidesWhileItDoesNothing(_ name: String, _ key: String, _ with: String) {
        let quiet = model("[widget.\(name)]\n\(with)\n")
        #expect(!all(widget(quiet, name)).contains(key))
        let list = quiet.ownSettings(name) + SettingsList.shared(with: name)
        guard let setting = list.first(where: { $0.key == key }) else {
            Issue.record("no \(key)")
            return
        }
        #expect(quiet.waits(setting, .widget(name))?.hasSuffix(".") == true, "it can say why")
        // Set by the person it stays in sight.
        let mine = model("[widget.\(name)]\n\(with)\n" + Self.lines([setting]))
        let group = widget(mine, name).first { $0.all.contains { $0.key == key } }
        #expect(mine.problem == nil && group?.first.contains { $0.key == key } == true && (group?.changed ?? 0) > 0)
    }
    /// Shared by all widgets, it counts as soon as one of them uses it, also when the shared value itself is "none".
    @Test func aSharedSettingCountsForThoseBelow() {
        func shared(_ text: String) -> Set<String> { all(model(text).groups(SettingsList.of("style"), .style)) }
        #expect(!shared("").contains("border_width") && shared("[widget.clock]\nborder = \"primary\"").contains("border_width"))
        let grouped = model()
        grouped.set(.group("sys"), "border", "primary")
        #expect(all(grouped.groups(SettingsList.of("style"), .style)).contains("border_width"))
        #expect(!shared("[widget.bluetooth]\nborder = \"primary\"").contains("border_width"), "that one is not in the bar")
        #expect(!all(widget(model(), "workspaces")).contains("border_width"))
        #expect(all(widget(model("[widget.workspaces.focused]\nborder = \"primary\""), "workspaces")).contains("border_width"))
        let main = model("[bars.other]\nborder = \"primary\"")
        #expect(all(main.groups(SettingsList.look, .bar)).contains("border_width"))
    }
    @Test func otherPagesHideThemToo() {
        let quiet = model("[notifications]\nenabled = false\n[popups]\nshow = []\n[picker]\nlook = \"depth\"\nbackground = \"nothing\"")
        #expect(all(quiet.groups(SettingsList.of("notifications"), .notifications)) == ["enabled"])
        #expect(all(quiet.groups(SettingsList.of("popups"), .popups)) == ["show"])
        #expect(all(quiet.groups(SettingsList.of("picker"), .picker)) == ["width", "height", "look", "hints", "background", "tile_size", "beside", "dim"])
    }
    /// The command for the next wallpaper follows the order too, also while the bar changes nothing by itself.
    @Test func theOrderOfWallpapersAlwaysCounts() { #expect(all(model().groups(SettingsList.of("wallpaper"), .wallpaper)).contains("order")) }
    /// The kinds of workspaces have an opacity of their own, so that of the widget needs a background of the widget.
    @Test func anOpacityThatReachesNoKindWaits() {
        #expect(!all(widget(model(), "workspaces")).contains("background_opacity"))
        #expect(all(widget(model("[widget.workspaces]\nbackground = \"surface\""), "workspaces")).contains("background_opacity"))
    }

    // MARK: what was changed
    @Test func changedOnesAreCountedAndNeverWait() throws {
        let model = model("[widget.clock]\nmin_width = 40\npadding = 3\n")
        let size = try #require(widget(model, "clock").first { $0.title == "Size and shape" })
        #expect(size.changed == 2 && size.first.map(\.key) == ["padding", "margin", "height", "radius", "min_width"] && size.more == 2)
        #expect(widget(model, "clock").filter { $0.title != "Size and shape" }.allSatisfy { $0.changed == 0 })
    }

    @Test(arguments: ["clock", "workspaces"]) func everythingOpensWithOneClick(_ name: String) {
        let model = model()
        let groups = model.groups(onPageOf: name)
        #expect(groups.contains { $0.title.isEmpty } && groups.count > 4 && !model.isAllOpen(groups))
        model.fold(groups, open: true)
        #expect(groups.allSatisfy { model.isOpen($0) && ($0.more == 0 || model.showsMore($0)) } && model.isAllOpen(groups))
        model.fold(groups, open: false)
        #expect(!groups.contains { model.isOpen($0) || model.showsMore($0) })
    }

    // MARK: extensions
    @Test func anExtensionThatGoesInCirclesDoesNoHarm() {
        extensionSettings(3) { "needs = [\"k\(($0 + 1) % 3)\"]\ndefault = true\n" }
        #expect(all(widget(model("[bar]\nleft = [\"many\"]"), "many")).isSuperset(of: ["k0", "k1", "k2"]))
    }
    private func extensionSettings(_ count: Int, _ extra: (Int) -> String = { _ in "" }) {
        home.write(
            "name = \"Many\"\n" + (0..<count).map { "[[setting]]\nkey = \"k\($0)\"\nname = \"Name \($0)\"\ntype = \"switch\"\n" + extra($0) }.joined(),
            to: "extensions/many/extension.toml")
        home.write("", to: "extensions/many/main.lua")
    }
    @Test func anExtensionThatSaysNothingIsCalmToo() {
        extensionSettings(12)
        let groups = widget(model(), "many")
        #expect(groups[0].first.map(\.key) == (0..<6).map { "k\($0)" } && groups[0].more == 7, "six, and the rest with the switch of the widget behind more")
        #expect(groups.map(\.title) == ["", "Text", "Colours", "Icon", "Size and shape", "Clicks and pointer"])
        extensionSettings(8)
        #expect(widget(model(), "many")[0].first.count >= 8)
    }
    @Test func anExtensionCanSayMore() {
        extensionSettings(4) { ["section = \"Lines\"\n", "section = \"Lines\"\nneeds = [\"k0\"]\n", "advanced = true\n", "advanced = true\n"][$0] }
        let model = model()
        #expect(keys(widget(model, "many"), "Lines") == ["k0"] && !all(widget(model, "many")).contains("k1"))
        model.set(.widget("many"), "k0", true)
        #expect(keys(widget(model, "many"), "Lines") == ["k0", "k1"])
        #expect(widget(model, "many").first { $0.title.isEmpty }?.more == 3)
    }

    // MARK: open and closed
    @Test func theSearchOpensTheRightGroup() async throws {
        let model = model("[widget.clock]\nborder = \"primary\"")
        for spot in spots(model) where spot.target != .pair {
            let groups = model.groups(spot.settings, spot.target)
            for setting in spot.settings where !setting.hidden && model.waits(setting, spot.target) == nil {
                await Task.yield()  // others have work to do meanwhile
                model.folds = [:]
                model.open(spot.open, showing: [(setting, spot.target)])
                let group = try #require(groups.first { $0.all.contains { $0.key == setting.key } })
                let shows = group.first.contains { $0.key == setting.key } || model.showsMore(group)
                #expect(model.isOpen(group) && shows, "\(spot.open) \(setting.key)")
                #expect(model.folds.keys.allSatisfy { $0.hasPrefix(group.id) }, "and no other")
                if case .state(_, let kind) = spot.target { #expect(model.kind == kind) }
            }
        }
    }
    /// Every place, with a few widgets standing for all of them.
    private func spots(_ model: SettingsModel) -> [SettingsModel.Spot] {
        model.everywhere.filter { spot in
            if case .widget(let name) = spot.target { return ["clock", "wifi", "workspaces"].contains(name) }
            return !spot.target.isLauncher
        }
    }
    /// Also what does nothing at the moment and is on no page.
    @Test func theSearchFindsEachOfThem() async {
        let model = model()
        for spot in spots(model) {
            for setting in spot.settings where !setting.hidden {
                await Task.yield()
                let hits = model.hits(SettingsModel.words(setting.name + " " + spot.place), loose: false)
                #expect(hits.contains { $0.setting.key == setting.key && $0.target == spot.target }, "\(spot.place): \(setting.name)")
            }
        }
    }
    @Test func groupsOfOnePageAreNotThoseOfAnother() throws {
        let model = model()
        let clock = widget(model, "clock")
        let music = widget(model, "music")
        #expect(Set(clock.map(\.id)).isDisjoint(with: music.map(\.id)) && Set(clock.map(\.id)).count == clock.count)
        // The kinds of workspaces share theirs, so that switching between them keeps the page as it is.
        let states = SettingsList.states.map { model.groups(SettingsList.of("state"), .state("workspaces", $0)).map(\.id) }
        #expect(states[0] == states[1] && Set(states[0]).isSubset(of: widget(model, "workspaces").map(\.id)))
    }
    @Test func aKindOfWorkspaceIsPickedByItsAddress() {
        let model = model()
        model.open("widget.workspaces.empty")
        #expect(model.kind == "empty" && model.widget == "widget.workspaces")
        model.open("widget.workspaces")
        #expect(model.kind.isEmpty)
    }

    // MARK: pages
    @Test func howTheBarBehavesIsOnItsOwnPage() {
        let model = model()
        #expect(model.behaviour.map(\.title) == ["How it behaves", "With the rest of your Mac"])
        #expect(!all(model.behaviour).contains("screens"), "with several bars that is beside the edge already")
        #expect(model.behaviour[0].target == .bar)
        model.picked = "side"
        #expect(model.behaviour[0].target == .bars("side") && model.behaviour[1].target == .bar)
        #expect(model.find("start when you log in").found.first?.open == "bar" && model.find("side bar fullscreen").found.first?.open == "bar.side")
        home.write("")
        #expect(all(SettingsModel(file: home.file).behaviour).contains("screens"))
    }
    @Test func thePartsOfAPageHaveAnAddress() {
        let model = model()
        for (place, part) in [("look.panels", "panels"), ("look.all widgets", "all widgets"), ("look.bar", "bar")] {
            model.open(place)
            #expect(model.lookPart == part)
        }
    }

    // MARK: the menu in the bar
    private static let menus = [
        "workspaces": "style hide_empty label_on sliding size",
        "clock": "size",
        "music": "player art art_size artist hide_when",
        "battery": "value icon_style low hide_when size",
        "wifi": "show_name size icon_size text show_icon",
        "bluetooth": "hide_when size icon_size text show_icon",
        "volume": "text size icon_size show_icon",
        "brightness": "text size icon_size show_icon",
        "privacy": "screen show_app hide_idle gap watch",
        "modes": "gap icon_size",
        "tray": "icon_colors badges gap size icon_size",
        "app": "size icon_size text show_icon",
        "control": "icon_size",
        "notifications": "count hide_when size icon_size text",
        "shelf": "hide_when size icon_size text show_icon",
        "session": "icon_size",
        "text": "size",
        "spacer": "width",
        "script": "stream size icon_size text show_icon",
        "extension": "size icon_size text show_icon",
    ]
    @Test func theMenuOfAWidgetIsAsItWas() throws {
        for (type, keys) in Self.menus {
            let name = WidgetKinds.builtIn.contains(type) ? type : "mine"
            let config = try home.config("[widget.\(name)]\n" + (name == "mine" ? "type = \"\(type)\"" : ""))
            #expect(WidgetMenu(name, config).entries.map(\.setting.key).joined(separator: " ") == keys, "\(type)")
        }
    }
}
