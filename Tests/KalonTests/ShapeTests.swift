import CoreAudio
import Foundation
import SwiftUI
import Testing

@testable import Kalon

@MainActor @Suite struct Shape {
    private func files(_ folder: String) -> [URL] {
        (FileManager.default.enumerator(at: Project.folder.appendingPathComponent("Sources/Kalon/" + folder), includingPropertiesForKeys: nil)?.allObjects
            as? [URL] ?? []).filter { $0.pathExtension == "swift" }
    }
    /// SwiftUI costs megabytes as soon as it is used, so the bar never does. Panels and settings are programs of their own.
    @Test(arguments: ["Core", "System", "Bar", "Actions", "Launcher"]) func theBarStaysSmall(_ folder: String) throws {
        #expect(!files(folder).isEmpty)
        for file in files(folder) { #expect(try !String(contentsOf: file, encoding: .utf8).contains("import SwiftUI"), "\(file.lastPathComponent)") }
    }
    /// Swift 6.3 mixes up the closures of `static let a = x { … }, b = y { … }` and uses the first for both.
    @Test func noTwoClosuresInOneSharedDeclaration() throws {
        for file in files("") {
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated()
            where line.range(
                of: #"^    (private |fileprivate )?(static |lazy )*(let|var) [^{]*\{.*\}[^{]*, \w+(: [^=]+)? = [^{]*\{"#, options: .regularExpression) != nil
            { Issue.record("\(file.lastPathComponent):\(index + 1)") }
        }
    }
    @Test func namesAreUnique() {
        #expect(Set(WidgetKinds.all.map { $0.name }).count == WidgetKinds.all.count && Set(PanelKinds.all.map { $0.name }).count == PanelKinds.all.count)
    }
    @Test func everyPanelThatIsOfferedExists() {
        for choice in Actions.choices where choice.name.hasPrefix("panel.") {
            #expect(PanelKinds.find(String(choice.name.dropFirst(6))) != nil, "\(choice.name)")
        }
    }
    @Test func messagesBetweenTheProgramsSurvive() throws {
        let request = PanelRequest(
            kind: "script", widget: "x", anchor: CGRect(x: 1, y: 2, width: 3, height: 4), bar: .zero, edge: "top", menu: .init(pid: 3, index: 1, name: "a\nb", count: 2, said: "c"),
            feed: Data("[]".utf8), trusted: true, files: ["shot": "/a b.png"])
        let line = Wire.line(PanelOrder.open(request))
        #expect(!line.contains(10))
        guard case .open(let back)? = Wire.read(PanelOrder.self, line) else {
            Issue.record("lost")
            return
        }
        #expect(back.identity == request.identity && back.menu == request.menu && back.trusted && back.files == ["shot": "/a b.png"])
        #expect(Wire.read(PanelReply.self, Data("nonsense".utf8)) == nil)
    }
}

@Suite(.serialized) @MainActor struct Listeners {
    @Test func turningSourcesOnAndOffLeavesNothingBehind() async {
        let before = Tickets.count
        for _ in 0..<50 {
            for source in [SoundSource.output, SoundSource.input, PrivacySource.shared, BrightnessSource.shared] as [Source] {
                source.turn(on: true)
                source.turn(on: false)
            }
        }
        #expect(Tickets.count == before)
    }
    @Test func aSourceUsedTwiceStopsOnce() {
        let source = SoundSource.output
        source.turn(on: true)
        source.turn(on: true)
        #expect(source.running)
        source.turn(on: false)
        #expect(!source.running)
    }
}

/// Takes a click even while its window is inactive, so the checks never take the keyboard away from the app in use.
private final class FirstClick<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

/// A drag of 40 small steps, sent to a real slider in an invisible window off the screen.
@Suite(.serialized) @MainActor struct Sliders {
    private let home = Home("")
    init() { Skin.use(Config(user: [:], dir: home.folder)) }
    private func drag<V: View>(_ view: V, pause: Double = 0, count: () -> Int) async -> Int {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = FirstClick(rootView: view.frame(width: 300, height: 40))
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.orderFrontRegardless()
        window.contentView!.layoutSubtreeIfNeeded()
        defer { window.close() }
        try? await Task.sleep(for: .milliseconds(150))
        func send(_ kind: NSEvent.EventType, _ x: Double) async {
            window.sendEvent(
                NSEvent.mouseEvent(
                    with: kind, location: NSPoint(x: x, y: 20), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            try? await Task.sleep(for: .milliseconds(6))
        }
        await send(.leftMouseDown, 60)
        for step in 1...40 { await send(.leftMouseDragged, 60 + Double(step) * 2) }
        if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
        let held = count()
        await send(.leftMouseUp, 140)
        try? await Task.sleep(for: .milliseconds(100))
        return held
    }
    @Test func panelsStayLiveAndSettingsWait() async {
        var puts = 0
        var last = 0.0
        _ = await drag(Slide(value: 0) { _ in puts += 1 }) { puts }
        #expect(puts > 20)
        puts = 0
        var held = await drag(
            Slide(value: 0, live: false, rest: 1) {
                puts += 1
                last = $0
            }
        ) { puts }
        #expect(held == 0 && puts == 1 && abs(last - 140.0 / 300) < 0.02)
        puts = 0
        held = await drag(
            Slide(value: 0, live: false, rest: 1) {
                puts += 1
                last = $0
            }, pause: 1.2
        ) { puts }
        #expect(held == 1)
        puts = 0
        held = await drag(NumberControl(value: 1.0, s: SettingsList.all.first { $0.key == "background_opacity" }!) { _ in puts += 1 }) { puts }
        #expect(held == 0 && puts == 1)
    }
}
