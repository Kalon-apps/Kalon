import SwiftUI

/// Everything of Kalon that scrolls. It stops where its content ends.
/// The bounce that macOS adds there is drawn at half the speed of the screen or less, and most of our pages are so short that every push ends in it.
struct Scroller<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { ScrollView { content.background(StopsAtEnds()) } }
}

/// SwiftUI has no word for this on the Mac, so it is said to the scroll view it stands in.
private struct StopsAtEnds: NSViewRepresentable {
    final class Mark: NSView {
        override func hitTest(_: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            NotificationCenter.default.removeObserver(self)
            guard window != nil, let scroll = enclosingScrollView else { return }
            // This holds it under the fingers, but not in the glide after them.
            scroll.verticalScrollElasticity = .none
            scroll.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        }
        /// Before anything is drawn, so what lies past the end is never seen.
        @objc private func moved() {
            guard let scroll = enclosingScrollView, let page = scroll.documentView else { return }
            let clip = scroll.contentView
            let y = min(max(clip.bounds.minY, 0), max(0, page.frame.height - clip.bounds.height))
            guard abs(y - clip.bounds.minY) > 0.01 else { return }
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
            scroll.reflectScrolledClipView(clip)
        }
    }
    func makeNSView(context _: Context) -> Mark { Mark() }
    func updateNSView(_: Mark, context _: Context) {}
}
