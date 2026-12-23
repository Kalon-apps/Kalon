import Foundation

/// What other programs may ask of a running bar: `kalon do ACTION` `kalon push WIDGET TEXT` and `kalon notify TITLE TEXT`.
enum Command {
    case act(String)
    case push(widget: String, text: String)
    case notify(title: String, text: String)
    private static let channel = Notification.Name("kalon.command")

    init?(_ words: [String]) {
        switch (words.first, words.count) {
        case ("do", 2): self = .act(words[1])
        case ("push", 3): self = .push(widget: words[1], text: words[2])
        case ("notify", 2), ("notify", 3): self = .notify(title: words[1], text: words.count > 2 ? words[2] : "")
        default: return nil
        }
    }
    static func send(_ words: [String]) {
        guard Command(words) != nil, let data = try? JSONEncoder().encode(words) else {
            print("Use: kalon do ACTION, kalon push WIDGET TEXT, or kalon notify TITLE TEXT")
            exit(2)
        }
        DistributedNotificationCenter.default().postNotificationName(
            channel, object: String(decoding: data, as: UTF8.self), userInfo: nil, deliverImmediately: true)
    }
    static func listen(_ heard: @escaping (Command) -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: channel, object: nil, queue: .main) { note in
            guard let text = note.object as? String, text.utf8.count < 65_536, let words = try? JSONDecoder().decode([String].self, from: Data(text.utf8)),
                let command = Command(words)
            else { return }
            heard(command)
        }
    }
}
