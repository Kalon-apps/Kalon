import AppKit
import Testing

@testable import Kalon

/// Any program that may control the Mac can move a window, also the bar's. It once lay across the lower part of the screen until the next start.
@MainActor @Suite struct TheBarStaysAtItsEdge {
    init() {
        #expect(Project.ready)
        Rehearsal.unseen = true
    }
    @Test(arguments: ["top", "bottom", "left", "right"]) func itGoesBackByItself(_ edge: String) throws {
        let config = Config(user: ["bar": ["position": edge, "left": ["clock"], "center": [], "right": []]], dir: Project.store)
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.panel.orderOut(nil) }
        let home = bar.panel.frame
        for step in [NSPoint(x: 0, y: -300), NSPoint(x: 200, y: 40)] {
            bar.panel.setFrameOrigin(NSPoint(x: home.minX + step.x, y: home.minY + step.y))
            NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: bar.panel)  // comes a moment later by itself
            #expect(bar.panel.frame == home)
        }
        #expect(!bar.panel.isMovable)
    }
    /// One that hides itself moves on purpose.
    @Test func aBarThatHidesMayMove() throws {
        let config = Config(user: ["bar": ["auto_hide": true, "left": ["clock"], "center": [], "right": []]], dir: Project.store)
        let bar = Bar(screen: try #require(NSScreen.screens.first), config: config, theme: Theme(config: config), problem: nil)
        defer { bar.panel.orderOut(nil) }
        let away = bar.panel.frame
        bar.panel.setFrameOrigin(NSPoint(x: away.minX, y: away.minY - 5))
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: bar.panel)
        #expect(bar.panel.frame.minY == away.minY - 5)
    }
}
