import SwiftUI

/// Another app's own menu, drawn in the bar's colours.
enum AppMenuPanel: PanelKind {
    static let name = "menu", width: CGFloat? = 250
    static func view(_ request: PanelRequest) -> some View { Details(menu: request.menu, request: request) }

    struct Details: View {
        let menu: PanelRequest.AppMenu?, request: PanelRequest
        @State private var entries: [MenuEntry]?
        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(menu?.name ?? "").font(face(11, .semibold)).foregroundStyle(ink("on_surface_variant")).padding(.horizontal, 10).padding(.bottom, 4)
                    if let entries { Entries(entries: entries) }
                }
            }.scrollIndicators(.never).frame(maxHeight: 620).fixedSize(horizontal: false, vertical: true).padding(-6).onAppear(perform: read)
        }
        /// The other app answers when it can, so never while this one waits.
        private func read() {
            guard let menu else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let app = AXUIElementCreateApplication(menu.pid)
                AXUIElementSetMessagingTimeout(app, 1)
                let items = app.child("AXExtrasMenuBar")?.icons ?? []
                guard items.indices.contains(menu.index) else {
                    DispatchQueue.main.async(execute: Self.dismiss)
                    return
                }
                let found = items[menu.index].menu
                DispatchQueue.main.async { if found.isEmpty { Self.dismiss() } else { entries = found } }
                if found.isEmpty { AppWindow.open(items[menu.index], of: app, below: request) }
            }
        }
        static func dismiss() { (NSApp.delegate as? PanelApp)?.close() }
    }

    /// Some apps have no menu but a small window or a bubble of their own. macOS would open it below its hidden menu bar, so it is moved below the bar's icon.
    private enum AppWindow {
        /// Everything of the app that may just have opened. A bubble is not among its windows but hangs on its menu bar.
        private static func places(_ app: AXUIElement) -> [AXUIElement] {
            app.list("AXWindows").filter { $0.text("AXSubrole") != "AXStandardWindow" }
                + (app.child("AXExtrasMenuBar")?.children.filter { $0.text("AXRole") == "AXPopover" } ?? [])
        }
        static func open(_ item: AXUIElement, of app: AXUIElement, below request: PanelRequest) {
            guard !Rehearsal.quiet, request.edge == "top" else {
                item.press()
                return
            }
            let before = places(app).map(\.position)
            item.press()
            for _ in 0..<25 {
                usleep(30_000)
                guard let new = places(app).first(where: { $0.position.y < 80 && !before.contains($0.position) }) else { continue }
                place(new, below: request)
                usleep(300_000)  // it may have grown while it appeared
                place(new, below: request)
                return
            }
        }
        private static func place(_ window: AXUIElement, below request: PanelRequest) {
            // Screen height is measured from the top here and from the bottom in the request.
            let bottom = (NSScreen.screens.first?.frame.maxY ?? 0) - request.bar.minY
            let screen = NSScreen.screens.first { $0.frame.intersects(request.bar) }?.frame ?? .infinite
            let width = window.size.width
            let spot = CGPoint(x: min(max(request.anchor.midX - width / 2, screen.minX + 8), screen.maxX - width - 8), y: bottom + 4)
            if window.position != spot { window.move(to: spot) }
        }
    }

    private struct Entries: View {
        let entries: [MenuEntry]
        @State private var open: [UUID: [MenuEntry]] = [:]
        /// Without lines at the ends or two in a row.
        private var shown: [MenuEntry] {
            entries.enumerated().filter { index, entry in !entry.separator || (index > 0 && index < entries.count - 1 && !entries[index - 1].separator) }.map(
                \.element)
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { entry in
                    if entry.separator {
                        Rectangle().fill(ink("outline_variant")).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 10)
                    } else if entry.enabled {
                        Row {
                            choose(entry)
                        } label: {
                            HStack {
                                Text(entry.title).lineLimit(1)
                                Spacer()
                                if entry.checked { Symbol(name: "checkmark", size: 11) }
                                if entry.opens { Symbol(name: open[entry.id] == nil ? "chevron.right" : "chevron.down", size: 10) }
                            }
                        }
                        if let inner = open[entry.id] { AnyView(Entries(entries: inner)).padding(.leading, 14) }
                    } else {
                        Text(entry.title).foregroundStyle(ink("on_surface_variant").opacity(0.8)).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 5)
                    }
                }
            }
        }
        private func choose(_ entry: MenuEntry) {
            guard entry.opens else {
                Details.dismiss()
                entry.element.press()
                return
            }
            if open[entry.id] != nil {
                open[entry.id] = nil
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let inner = entry.element.menu
                DispatchQueue.main.async { open[entry.id] = inner }
            }
        }
    }
}
