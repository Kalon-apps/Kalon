import CoreGraphics
import Foundation
import Testing

@testable import Kalon

@Suite struct Workspaces {
    init() { #expect(Project.ready) }
    @Test func aWindowManagersReport() {
        let line =
            #"{"result":{"kind":"workspace-bar","payload":{"monitors":[{"workspaces":[{"number":2,"displayName":"web","isFocused":true,"windows":[{},{}]},{"number":1}]}]}}}"#
        #expect(
            ManagedWorkspaces.read(Data(line.utf8)) == [
                Workspace(number: 1, name: "?", focused: false, windows: 0), Workspace(number: 2, name: "web", focused: true, windows: 2),
            ])
        #expect(ManagedWorkspaces.read(Data("nonsense".utf8)) == nil)
    }
    /// Galene leaves apps out of its list for bars when told to. Their windows still count here.
    @Test func windowsLeftOutOfItsBarStillCount() throws {
        func hear(_ kind: String, _ facts: String, _ old: [Workspace]) throws -> [Workspace] {
            try #require(ManagedWorkspaces.read(Data(#"{"result":{"kind":"\#(kind)","payload":\#(facts)}}"#.utf8), after: old))
        }
        let bar = #"{"monitors":[{"workspaces":[{"number":1,"isFocused":true,"windows":[]},{"number":2,"windows":[]}]}]}"#
        var list = try hear(
            "workspaces", #"{"workspaces":[{"number":1,"counts":{"tiled":1,"floating":1,"scratchpad":4}},{"number":2,"counts":{"total":0}}]}"#, [])
        #expect(list.map(\.windows) == [2, 0])
        list = try hear("workspace-bar", bar, list)
        #expect(list.map(\.windows) == [2, 0] && list.map(\.focused) == [true, false])
        list = try hear("windows", #"{"windows":[{"workspace":{"number":2}},{"workspace":{"number":2}},{"workspace":{"number":1},"isScratchpad":true}]}"#, list)
        #expect(list.map(\.windows) == [0, 2] && list.map(\.focused) == [true, false])
        #expect(ManagedWorkspaces.read(Data(#"{"result":{"kind":"subscribed","payload":{}}}"#.utf8), after: list) == nil)
    }
    /// While a launcher, a screenshot or an empty workspace has the keyboard, no workspace is "focused", but one is still in front.
    @Test func theWorkspaceInFrontStaysMarkedWithoutAFocusedWindow() throws {
        let line =
            #"{"result":{"kind":"workspaces","payload":{"workspaces":[{"number":1,"isFocused":false,"isVisible":false},{"number":9,"isFocused":false,"isVisible":true}]}}}"#
        #expect(try #require(ManagedWorkspaces.read(Data(line.utf8))).map(\.focused) == [false, true])
    }
    /// A window that covers a display, in the words of Galene. An older version leaves the word out.
    @Test func whichDisplaysAreCovered() {
        func covered(_ windows: String, kind: String = "windows") -> Set<CGDirectDisplayID>? {
            ManagedWorkspaces.covered(Data(#"{"result":{"kind":"\#(kind)","payload":{"windows":\#(windows)}}}"#.utf8))
        }
        let film = #"{"coversDisplay":true,"display":{"id":"display:7","name":"Desk","isMain":false}}"#
        let other = #"{"coversDisplay":false,"display":{"id":"display:1","name":"Built-in","isMain":true}}"#
        #expect(covered("[\(film),\(other)]") == [7])
        #expect(covered("[\(other)]") == [] && covered("[]") == [])
        #expect(covered(#"[{"isFullscreen":true,"display":{"id":"display:1"}}]"#) == [], "Galene's other full screen leaves room for the bar")
        #expect(covered(#"[{"coversDisplay":true,"display":{"id":"nonsense"}},{"coversDisplay":true}]"#) == [])
        #expect(covered("[]", kind: "workspace-bar") == nil && ManagedWorkspaces.covered(Data("nonsense".utf8)) == nil, "says nothing about it")
    }
    @Test func onlyGaleneIsAskedWhatIsCovered() {
        #expect(WindowManager.isGalene("dev.galene.Galene") && WindowManager.isGalene("dev.galene.Galene.dev"))
        #expect(!WindowManager.isGalene("com.apple.finder") && !WindowManager.isGalene(nil) && !WindowManager.isGalene(""))
        #expect(ManagedWorkspaces(tool: "/opt/homebrew/bin/galenectl").isGalene && !ManagedWorkspaces(tool: "/opt/homebrew/bin/anotherctl").isGalene)
    }
    /// Two screens, each with its own current Space, and a full screen app between two Spaces.
    @Test func spacesAreNumberedLikeMissionControl() {
        func space(_ id: Int, _ type: Int = 0) -> Table { ["id64": id, "type": type] }
        let displays: [Table] = [
            ["Spaces": [space(5), space(40, 4), space(1)], "Current Space": space(1)], ["Spaces": [space(9)], "Current Space": space(9)],
        ]
        let list = Spaces.list(displays, windows: [5: 3, 40: 1])
        #expect(list.map(\.number) == [1, 2, 3] && list.map(\.windows) == [3, 0, 0] && list.map(\.focused) == [false, true, true])
        #expect(Spaces.list([], windows: [:]).isEmpty)
        #expect(!Spaces.fullScreen(displays) && !Spaces.fullScreen([]) && Spaces.fullScreen([["Current Space": space(40, 4)]]))
    }
    /// Every point on the corner of the highlight keeps away from the rounded end of the capsule.
    @Test(arguments: [0.0, 4, 8, 11, 14]) func theHighlightStaysInsideItsCapsule(corner: CGFloat) {
        for (height, outer) in [(28.0, 14.0), (28, 6), (24, 12), (20, 0)] as [(CGFloat, CGFloat)] {
            let nest = Nest(height: height, radius: outer)
            let inner = min(corner, (height - 2 * nest.margin) / 2)
            let end = nest.end(inner)
            #expect(nest.margin > 0 && end >= nest.margin && end <= outer + nest.margin)
            for step in 0...10 where outer > 0 {
                let angle = CGFloat(step) / 10 * .pi / 2
                let x = end + inner - inner * cos(angle)
                let y = nest.margin + inner - inner * sin(angle)
                guard x < outer, y < outer else { continue }
                #expect(outer - hypot(outer - x, outer - y) >= 1.4, "corner \(corner) in \(outer)")
            }
        }
        #expect(Nest.none.margin == 0 && Nest.none.end(corner) == 0)  // on a plain bar nothing changes
    }
    @MainActor @Test func aCellHoldsItsLabel() {
        let config = Config(user: ["widget": ["workspaces": ["width": 16.0]]], dir: Project.store)
        let look = Look(config: config, theme: Theme(config: config), vertical: false, thickness: 34)
        let widget = WorkspacesWidget(Style(name: "workspaces", look: look), WorkspacesKind.self)
        #expect(widget.room(for: "10") >= 20 && widget.room(for: "1") < 16 && widget.room(for: "") == 0)
    }
    @Test func thisMacsOwnSpaces() async {
        let spaces = Spaces()
        var list: [Workspace] = []
        spaces.start { list = $0 }
        spaces.stop()
        #expect(!list.isEmpty && list.map(\.number) == Array(1...max(list.count, 1)))
        #expect(MacShortcut.keys(81) != nil)
    }
}
