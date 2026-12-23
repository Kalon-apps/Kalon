import Combine
import Foundation

/// One thing Kalon can know about, such as the battery or the current song.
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

/// Keeps sources running for as long as it exists. Several may keep the same source; it stops soon after the last lets go.
final class Keep {
    private static var users: [ObjectIdentifier: Int] = [:]
    private let sources: [Source]
    init(_ sources: [Source]) {
        self.sources = sources
        for source in sources {
            Self.users[ObjectIdentifier(source), default: 0] += 1
            source.turn(on: true)
        }
    }
    /// A closing panel lets go while SwiftUI is still taking its views apart. A source that stops may have news,
    /// and news for half a view ends the program. So it stops once that is over.
    deinit { DispatchQueue.main.async { [sources] in Self.letGo(sources) } }
    private static func letGo(_ sources: [Source]) {
        for source in sources {
            let left = users[ObjectIdentifier(source), default: 1] - 1
            users[ObjectIdentifier(source)] = left > 0 ? left : nil
            if left == 0 { source.turn(on: false) }
        }
    }
}
