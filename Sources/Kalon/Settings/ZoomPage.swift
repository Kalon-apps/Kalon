import SwiftUI

/// How the screen is made larger, and the keys for it.
struct ZoomPage: View {
    @ObservedObject var m: SettingsModel
    var body: some View {
        Text(Self.howTo(Zoom.shortcuts(m.config).map(\.keys))).fixedSize(horizontal: false, vertical: true).padding(.leading, 4)
        SettingGroups(m: m, groups: m.groups(SettingsList.of("zoom"), .zoom))
        Text("macOS has a zoom of its own, in System Settings, Accessibility, Zoom. Only one of the two can be on at a time, and they need different shortcuts.")
            .font(.system(size: 11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true).padding(.leading, 4)
    }
    /// The keys for in, out and back to normal, as a sentence. Those without keys are left out.
    static func howTo(_ keys: [String]) -> String {
        let (zoomIn, out, reset) = (keys[0], keys[1], keys[2])
        guard !zoomIn.isEmpty else { return "Choose a shortcut for Zoom in below. Without one, zoom from the launcher." }
        var words = "Press \(Keys.spoken(zoomIn)) to make the screen larger around the pointer, and again for the next step."
        if !out.isEmpty { words += " \(Keys.spoken(out)) goes back one step." }
        if !reset.isEmpty { words += " \(Keys.spoken(reset)) goes back to normal." }
        return words
    }
}
