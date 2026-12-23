import AppKit

/// How smoothly a page of the settings app scrolls, without a window on screen: `--scroll WIDTH HEIGHT`.
/// It also says how long the page takes to draw itself again, which every change of a setting asks for.
/// It goes down and up once in small steps, and says how long the main thread worked for each. More than 8 ms is felt.
enum ScrollCheck {
    static func run(_ window: NSWindow, _ size: NSSize, again: @escaping () -> Void) {
        window.setContentSize(size)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let view = window.contentView, let scroll = find(view) else {
                print("nothing scrolls here")
                exit(1)
            }
            var times: [Double] = []
            func pass(_ steps: [CGFloat]) {
                for y in steps {
                    let start = CACurrentMediaTime()
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    RunLoop.main.run(mode: .default, before: Date())
                    view.layoutSubtreeIfNeeded()
                    view.displayIfNeeded()
                    CATransaction.flush()
                    times.append((CACurrentMediaTime() - start) * 1000)
                }
            }
            let end = max(0, (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height)
            let down = Array(stride(from: 0, through: end, by: 24))
            pass(down)
            pass(down.reversed())
            let steps = times
            times = []
            for _ in 0..<(ProcessInfo.processInfo.environment["DBAR_AGAIN"].flatMap(Int.init) ?? 20) {
                again()
                pass([0])
            }
            let redraw = times.sorted()[times.count / 2]
            times = steps
            let sorted = times.sorted()
            print(
                String(
                    format: "%4d steps, usual %.1f ms, slowest tenth %.1f ms, worst %.1f ms, over 8 ms: %d; drawn again in %.1f ms", times.count,
                    sorted[sorted.count / 2],
                    sorted[sorted.count * 9 / 10], sorted.last ?? 0, times.filter { $0 > 8 }.count, redraw))
            exit(0)
        }
    }
    private static func find(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, (scroll.documentView?.frame.height ?? 0) > scroll.frame.height { return scroll }
        return view.subviews.lazy.compactMap(find).first
    }
}
