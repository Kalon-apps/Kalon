import Foundation

extension SettingsModel {
    /// One command for the launcher for each thing the bar can do, by the name of its file. That name holds what else people call it,
    /// because the launcher looks there too. It also remembers a command by that name: other words lose a shortcut the person gave it.
    /// Left out is what a fixed command in `store` does already, and what the bar refuses to do for another program.
    func actionCommands(program: String, beside store: URL) -> [String: String] {
        let fixed = LauncherCommands.files(store).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        var all: [String: String] = [:]
        func add(_ action: String, _ title: String, _ symbol: String, words: String = "", about: String = "", hint: String? = nil) {
            let parts = (action + " " + words).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            let file = LauncherCommands.file("kalon-do-", parts)
            let asked = hint == nil ? LauncherCommands.quoted(action) : LauncherCommands.quoted(action + ".") + " .. " + LauncherCommands.typed
            all[file] = LauncherCommands.command(
                name: title, about: "\(about.isEmpty ? "Also called " + parts.joined(separator: " ") + "." : about) Done by the Kalon status bar.",
                symbol: symbol, output: "silent", hint: hint, run: LauncherCommands.exec([LauncherCommands.quoted(program), "\"do\"", asked]))
        }
        let on = config.barsOn.map(\.name)  // one that is off has nothing to hide
        for one in Actions.panels + Actions.all where one.launcher && !one.personal && !fixed.contains("\"do\", \"\(one.name)\"") {
            let title = one.name == "bar.toggle" && on.count > 1 ? "Hide or show all bars" : one.title
            add(one.name, title, one.symbol, words: one.words + (one.title.hasSuffix(" on or off") ? " turn" : ""))  // "turn on night light"
        }
        if on.count > 1 {
            for bar in on { add("bar.toggle." + bar, "Hide or show the " + Bars.fullTitle(bar).lowercased(), "menubar.rectangle", words: "one") }
        }
        for one in Actions.typed { add(one.name, one.title, one.symbol, words: one.words, hint: one.hint) }
        for page in Page.all where page.id != "about" { add("settings." + page.id, "Bar settings: " + page.name, page.icon, about: page.about) }
        add("settings.about", "About Kalon", "info.circle", words: "version licence credits", about: "The version, the licence and the credits.")
        for ext in config.inUse.compactMap({ Extension.installed($0, dir) }) { add("panel." + ext.id, "Open " + ext.name, ext.icon, about: ext.about) }
        return all
    }
}
