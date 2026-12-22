import Foundation

/// What other programs may ask of a running bar: `dbar do ACTION` and `dbar push WIDGET TEXT`.
enum Command {
    case act(String), push(widget: String, text: String)
    private static let channel = Notification.Name("dbar.command")

    init?(_ words: [String]) {
        switch (words.first, words.count) {
        case ("do", 2): self = .act(words[1])
        case ("push", 3): self = .push(widget: words[1], text: words[2])
        default: return nil
        }
    }
    static func send(_ words: [String]) {
        guard Command(words) != nil, let data = try? JSONEncoder().encode(words) else { print("Use: dbar do ACTION, or dbar push WIDGET TEXT"); exit(2) }
        DistributedNotificationCenter.default().postNotificationName(channel, object: String(decoding: data, as: UTF8.self), userInfo: nil, deliverImmediately: true)
    }
    static func listen(_ heard: @escaping (Command) -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: channel, object: nil, queue: .main) { note in
            guard let text = note.object as? String, text.utf8.count < 65_536, let words = try? JSONDecoder().decode([String].self, from: Data(text.utf8)), let command = Command(words) else { return }
            heard(command)
        }
    }
}
