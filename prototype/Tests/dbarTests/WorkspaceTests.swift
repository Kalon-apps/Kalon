import Foundation
import Testing

@testable import dbar

@Suite struct Workspaces {
    @Test func omniWMsReport() {
        let line = #"{"result":{"payload":{"monitors":[{"workspaces":[{"number":2,"displayName":"web","isFocused":true,"windows":[{},{}]},{"number":1}]}]}}}"#
        #expect(
            OmniWM.read(Data(line.utf8)) == [
                Workspace(number: 1, name: "?", focused: false, windows: 0), Workspace(number: 2, name: "web", focused: true, windows: 2),
            ])
        #expect(OmniWM.read(Data("nonsense".utf8)) == nil)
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
    @Test func thisMacsOwnSpaces() async {
        let spaces = Spaces()
        var list: [Workspace] = []
        spaces.start { list = $0 }
        spaces.stop()
        #expect(!list.isEmpty && list.map(\.number) == Array(1...max(list.count, 1)))
        #expect(MacShortcut.keys(81) != nil)
    }
}
