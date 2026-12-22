import Combine

/// One thing dbar can know about, such as the battery or the current song.
///
/// A source runs only while something on screen needs it. It waits for macOS to report a change instead of asking
/// again and again. Panels watch its published values; the bar is told through `changed()`.
class Source: ObservableObject {
    private(set) final var running = false

    final func turn(on: Bool) {
        guard on != running else { return }
        running = on
        on ? start() : stop()
    }

    /// Begin listening and read the first value.
    func start() {}
    /// Let go of everything `start` took.
    func stop() {}

    /// Redraws the widgets that show this source.
    final func changed() { Source.heard(self) }
    static var heard: (Source) -> Void = { _ in }
}
