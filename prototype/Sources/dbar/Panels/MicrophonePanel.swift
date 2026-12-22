import SwiftUI

/// Voice Isolation, Wide Spectrum and the camera effects. Apple gives other apps no way to set them, but its own
/// panel lists them for each app that is using the mic or camera, and that panel can be read and pressed.
final class MicModes: ObservableObject {
    static let shared = MicModes()
    struct Choice: Identifiable { let name: String, on: Bool; var id: String { name } }
    struct Section: Identifiable { let title: String, choices: [Choice]; var id: String { title } }
    struct App: Identifiable { let name: String, sections: [Section]; var id: String { name } }
    @Published private(set) var apps: [App] = []
    @Published private(set) var busy = false
    private var seen = Privacy()

    /// Reads once for each set of apps, so Apple's panel shows for a moment only when something is new.
    func refresh() {
        let now = Store.shared.privacy
        if now.mic.isEmpty && !now.camera { apps = []; seen = now; return }
        if now != seen || apps.isEmpty { seen = now; go(nil) }
    }
    func choose(_ app: String, _ section: String, _ choice: String) { go((app, section, choice)) }

    private func go(_ pick: (app: String, section: String, choice: String)?) {
        guard !busy, AXIsProcessTrusted() else { return }; busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Self.visit(pick); DispatchQueue.main.async { self.busy = false; self.apps = found }
        }
    }
    private static func text(_ e: AXUIElement, _ k: String) -> String { AX.attr(e, k) as? String ?? "" }
    private static func press(_ e: AXUIElement) { AXUIElementPerformAction(e, "AXPress" as CFString) }
    private static func visit(_ pick: (app: String, section: String, choice: String)?) -> [App] {
        guard let cc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else { return [] }
        let root = AXUIElementCreateApplication(cc.processIdentifier); AXUIElementSetMessagingTimeout(root, 1)
        guard let bar = AX.attr(root, "AXExtrasMenuBar"), let item = AX.children(bar as! AXUIElement).first(where: { text($0, "AXIdentifier") == "com.apple.menuextra.audiovideo" }) else { return [] }
        func parts() -> [AXUIElement] { (AX.attr(root, "AXWindows") as? [AXUIElement] ?? []).flatMap(AX.children).flatMap(AX.children) }
        func wait(_ ok: ([AXUIElement]) -> Bool) -> [AXUIElement] { for _ in 0..<40 { let p = parts(); if ok(p) { return p }; usleep(20_000) }; return parts() }
        func current(_ p: [AXUIElement]) -> String { p.first { text($0, "AXIdentifier") == "app-name" }.map { text($0, "AXDescription") } ?? "" }
        press(item); var p = wait { !current($0).isEmpty }; defer { if !parts().isEmpty { press(item) } }
        let first = current(p); guard !first.isEmpty else { return [] }
        let names = [first] + p.filter { text($0, "AXRole") == "AXButton" && text($0, "AXIdentifier") != "app-name" }.map { text($0, "AXDescription") }.filter { !$0.isEmpty && $0 != first }
        var out: [App] = []
        for n in names {
            if current(p) != n, let b = p.first(where: { text($0, "AXRole") == "AXButton" && text($0, "AXDescription") == n }) { press(b); p = wait { current($0) == n } }
            guard current(p) == n else { continue }
            for d in p where text(d, "AXRole") == "AXDisclosureTriangle" && (AX.attr(d, "AXValue") as? Int) == 0 { press(d); usleep(150_000) }
            p = parts()
            func sections() -> [(String, [AXUIElement])] {
                var s: [(String, [AXUIElement])] = []
                for e in p { switch text(e, "AXRole") { case "AXStaticText": s.append((text(e, "AXValue"), [])); case "AXCheckBox": if s.isEmpty { s.append(("", [])) }; s[s.count - 1].1.append(e); default: break } }
                return s.filter { !$0.1.isEmpty }
            }
            if let k = pick, k.app == n, let e = sections().first(where: { $0.0 == k.section })?.1.first(where: { text($0, "AXDescription") == k.choice }) { press(e); usleep(200_000); p = wait { current($0) == n } }
            let read = sections().map { Section(title: $0.0, choices: $0.1.map { Choice(name: text($0, "AXDescription"), on: (AX.attr($0, "AXValue") as? Int) == 1) }) }
            out.append(App(name: n, sections: read))
        }
        return out
    }
}

struct MicPanel: View {
    @ObservedObject var s = Store.shared
    @ObservedObject var modes = MicModes.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Microphone").font(face(15, .semibold)); Spacer(); Text(s.privacy.mic.isEmpty ? "Not in use" : "In use").foregroundStyle(ink(s.privacy.mic.isEmpty ? "on_surface_variant" : "error")) }
            if let l = s.mic.level {
                HStack(spacing: 10) {
                    Button { if let m = s.mic.muted { PrivacySource.shared.mute(!m) } } label: { Symbol(name: s.mic.muted == true ? "mic.slash.fill" : "mic.fill").frame(width: 22) }.buttonStyle(.plain).disabled(s.mic.muted == nil)
                    Slide(value: Double(l)) { PrivacySource.shared.level(Float($0)) }
                    Text("\(Int((l * 100).rounded()))%").foregroundStyle(ink("on_surface_variant")).monospacedDigit().frame(width: 40, alignment: .trailing)
                }
            }
            VStack(spacing: 0) {
                ForEach(s.mic.inputs) { i in
                    Row { PrivacySource.shared.use(i.id) } label: { HStack { Text(i.name).lineLimit(1); Spacer(); if i.id == s.mic.current { Symbol(name: "checkmark", size: 11) } } }
                }
            }.padding(.horizontal, -10)
            if !modes.apps.isEmpty || modes.busy {
                Divider().overlay(ink("outline_variant"))
                ForEach(modes.apps) { a in
                    ForEach(a.sections) { sec in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack { Text(a.name).fontWeight(.semibold); Spacer(); Text(sec.title).font(face(11)).foregroundStyle(ink("on_surface_variant")) }
                            VStack(spacing: 4) { ForEach(sec.choices) { c in
                                Button { modes.choose(a.name, sec.title, c.name) } label: { HStack { Text(c.name); Spacer(); if c.on { Symbol(name: "checkmark", size: 11) } }.padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle()) }.buttonStyle(.plain)
                                    .foregroundStyle(ink(c.on ? "on_primary" : "on_surface")).background(ink(c.on ? "primary" : "on_surface/0.08"), in: RoundedRectangle(cornerRadius: 8))
                            } }
                        }
                    }
                }.opacity(modes.busy ? 0.5 : 1)
                if modes.apps.isEmpty { Text("Reading the voice options…").foregroundStyle(ink("on_surface_variant")) }
            } else {
                Text(s.privacy.mic.isEmpty ? "Voice Isolation appears here while an app is using the microphone." : "This app has no voice options.").font(face(11)).foregroundStyle(ink("on_surface_variant")).fixedSize(horizontal: false, vertical: true)
            }
            Row { Actions.perform("volume.settings") } label: { Text("Sound settings…") }.padding(.horizontal, -10)
        }.onAppear { PrivacySource.shared.readMic(); modes.refresh() }.onChange(of: s.privacy) { modes.refresh() }
    }
}
