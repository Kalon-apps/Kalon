import SwiftUI
import Testing

@testable import Kalon

/// `KALON_PICTURES=FOLDER` saves a panel with tabs, a choice behind words and a picture there, light and dark. No window is shown.
@MainActor @Suite(.serialized) struct ScreenshotInTheBarPictures {
    @Test func theNewRows() throws {
        guard let out = ProcessInfo.processInfo.environment["KALON_PICTURES"].map(URL.init(fileURLWithPath:)) else { return }
        _ = Project.ready
        let before = Skin.config
        defer { if let before { Skin.use(before) } }
        let data = Extension.data(of: "test-rows")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: data) }
        func save(_ view: NSView, on ground: NSColor, to file: URL) throws {
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            view.layoutSubtreeIfNeeded()
            let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            ground.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: map)
            try map.representation(using: .png, properties: [:])!.write(to: file)
        }
        // A made-up page, with nothing on it at the edges, as many screenshots are.
        let page = VStack(alignment: .leading, spacing: 9) {
            RoundedRectangle(cornerRadius: 4).fill(.orange).frame(width: 120, height: 14)
            ForEach([250.0, 230, 240, 160], id: \.self) { RoundedRectangle(cornerRadius: 2).fill(.gray.opacity(0.4)).frame(width: $0, height: 6) }
        }.padding(20).frame(width: 280, height: 175, alignment: .topLeading)
        try save(NSHostingView(rootView: page), on: .white, to: data.appendingPathComponent("last-shot.png"))
        func tabs(_ value: String) -> [String: Any] {
            [
                "type": "choice", "value": value, "action": "send.tab",
                "items": [
                    ["text": "Screenshot", "icon": "camera.viewfinder", "choice": "shot"], ["text": "Record", "icon": "record.circle", "choice": "film"],
                ],
            ]
        }
        let switches: [[String: Any]] = [
            ["type": "switch", "text": "Copy to Clipboard", "icon": "doc.on.clipboard", "value": 1, "action": "setting.after"],
            ["type": "switch", "text": "Save to Folder", "icon": "folder", "note": "~/Desktop", "value": 1, "action": "setting.after"],
        ]
        let delay = ["None", "5 s", "10 s"].map { ["text": $0, "choice": $0] }
        let shot: [[String: Any]] =
            [tabs("shot")] + switches + [
                ["type": "choice", "text": "Delay", "icon": "timer", "items": delay, "value": "5 s", "action": "setting.delay"],
                ["type": "text", "text": "Last screenshot", "strong": true, "icon": "photo"],
                ["type": "picture", "name": "last-shot.png", "action": "shot.open", "text": "Last screenshot"],
            ]
        let five = (1...5).map { ["text": "Tab \($0)", "choice": "\($0)"] }
        let film: [[String: Any]] = [tabs("film"), ["type": "choice", "items": five, "value": "3", "action": "send.five"]]
        for mode in ["light", "dark"] {
            let config = try Home().config("[theme]\nmode = \"\(mode)\"\n")
            Skin.use(config)
            let ground = try #require(Theme(config: config, dark: mode == "dark").roles["surface"])
            for (name, rows) in [("screenshot", shot), ("record", film)] {
                FeedModel.shared.load(try #require(JSON.data(rows)), trusted: false)
                let view = NSHostingView(
                    rootView: FeedPanel.Details(widget: "test-rows").frame(width: 300).padding(14).font(face(13)).foregroundStyle(ink("on_surface")))
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                try save(view, on: ground, to: out.appendingPathComponent("rows-\(name)-\(mode).png"))
            }
        }
    }
}
