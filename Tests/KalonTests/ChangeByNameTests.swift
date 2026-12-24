import Foundation
import Testing

@testable import Kalon

@MainActor @Suite struct ChangingByName {
    private let home = Home("[bar]\nright = [\"clock\", \"battery\"]\n"), model: SettingsModel
    init() {
        #expect(Project.ready)
        SettingsList.launcherFile = Project.folder.appendingPathComponent("Resources/launcher.toml")  // whoever comes first reads it for all
        model = SettingsModel(file: home.file)
    }
    private func now(_ path: String) -> Any? { model.config.user.get(path.components(separatedBy: ".")) }

    @Test func wordsAndAValue() {
        #expect(model.change("top gap 20")?.contains("0 → 20") == true && now("bar.margin") as? Double == 20)
        #expect(model.change("Kalon: down gap 8") != nil && now("bar.wm_gap") as? Double == 8)
        #expect(model.change("clock text size 14") != nil && now("widget.clock.size") as? Double == 14)
        #expect(model.change("gap +2") != nil && now("bar.gap") != nil)
        #expect(model.change("bar opacity 50%") != nil && now("bar.background_opacity") as? Double == 0.5)
        #expect(model.change("light or dark dark") != nil && now("theme.mode") as? String == "dark")
        #expect(model.change("thicknes 44") != nil && now("bar.thickness") as? Double == 44)  // a slip of the finger
        #expect(model.change("edge left") != nil && now("bar.position") as? String == "left")
        #expect(model.change("colours wallp") != nil && now("theme.source") as? String == "wallpaper")
        #expect(model.change("wallpaper picker slices") != nil && now("picker.look") as? String == "slices")
        #expect(model.change("thickness reset") != nil && now("bar.thickness") == nil)
        #expect(model.config.problems == [])
    }
    @Test func aNewLookKeepsWhatIsYours() {
        #expect(model.change("thickness 44") != nil)
        home.write("[bar]\nthickness = 30\n", to: "looks/islands.toml")
        #expect(model.change("look isl") != nil && now("bar.look") as? String == "islands" && now("bar.thickness") as? Double == 44)
    }
    @Test func whatIsNotClearChangesNothing() {
        let before = home.text("kalon.toml")
        for words in ["", "size 14", "top gap", "banana 3", "thickness banana", "clock"] { #expect(model.change(words) == nil, "\(words)") }
        #expect(model.set("bar.margin", to: "banana")?.contains("0 to 30") == true)
        #expect(model.set("bar.margin", to: "9999") != nil && model.set("bar.nothing", to: "1") != nil)
        #expect(model.set("theme.mode", to: "purple")?.contains("auto, light, dark") == true)
        #expect(home.text("kalon.toml") == before)
    }
    @Test func aSwitchTurnsAround() {
        #expect(model.set("bar.shadow", to: "") != nil)
        let first = now("bar.shadow") as? Bool
        #expect(first != nil && model.set("bar.shadow", to: "") != nil && now("bar.shadow") as? Bool == first.map { !$0 })
        #expect(model.set("bar.shadow", to: "on") != nil && now("bar.shadow") as? Bool == true)
    }
    /// Whatever the list of settings holds, the launcher has it, under a name it accepts.
    @Test func theLauncherHasThemAll() throws {
        let all = model.commands(program: "/a \"b\"/kalon", icon: "/Kalon Settings.app")
        #expect(all.count > 90 && all.keys.allSatisfy { $0.count < 200 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) } })
        for s in SettingsList.look where !s.hidden && s.name != s.key {
            #expect(all.values.contains { $0.contains("\"bar.\(s.key)\"") }, "\(s.key)")
        }
        #expect(all.values.contains { $0.contains("widget.clock.format") } && !all.values.contains { $0.contains("widget.wifi.") })
        for text in all.values {
            let head = text.components(separatedBy: "]]")[0].replacingOccurrences(of: "--[[thyra\n", with: "")
            #expect(try Toml.parse(head)["name"] as? String != nil && Toml.parse(head)["app"] as? String == "/Kalon Settings.app")
        }
        #expect(all.keys.contains { $0.contains("top") && $0.contains("gap") })
    }
    @Test func askingForASearchOpensIt() {
        model.open("find.text size")
        #expect(model.query == "text size")
    }
}
