import AppKit
import Testing

@testable import dbar

@MainActor @Suite struct TheBarsOwnMenu {
    init() { #expect(Project.ready) }

    @Test func anIconComesBackWhateverHidIt() {
        let icon = SeenIcon(id: "Teams/2", name: "Teams", hint: "", icon: "", bundle: "com.microsoft.teams2")
        var hidden = ["OmniWM", "Teams", "com.microsoft.teams2"]
        let away = icon.names(toShow: true, hidden)
        hidden.removeAll { away.contains($0) }
        #expect(hidden == ["OmniWM"] && !icon.isHidden(by: hidden))
        #expect(icon.isHidden(by: hidden + icon.names(toShow: false, hidden)))
    }
    @Test func hidingAnIconReachesItsOwnTable() throws {
        let home = Home("[widget.tray]\ngap = 12\nhide = [\"OmniWM\"]\n")
        try SettingsFile(home.file).put("widget.tray", "hide", ["OmniWM", "Rex"] as [Any])
        let config = try Config(file: SettingsFile(home.file))
        #expect(config.own("tray", "hide") as? [String] == ["OmniWM", "Rex"] && home.text()?.contains("\"widget.tray\"") == false)
    }
    @Test func whatItAsksForArrives() throws {
        guard case .icon("Teams/2", shown: false) = try #require(Wire.read(PanelReply.self, Wire.line(PanelReply.icon("Teams/2", shown: false)))) else {
            Issue.record("changed on the way")
            return
        }
        for order in [BarOrder.appleMenu, .omniwmRoom] { #expect(BarOrder(rawValue: order.rawValue) == order) }
        for action in [
            "mac.about", "mac.settings", "apple_menu.toggle", "omniwm_room.toggle", "bar.config", "bar.reload", "bar.quit", "bar.position.left",
            "bar.look.flat",
        ] {
            #expect(Actions.isNamed(action), "\(action)")
        }
        #expect(PanelKinds.find("bar") != nil)
    }
}
