/// The one name under which every app shows the theme, said here and nowhere else.
enum ThemeName {
    /// Where people read it: "Kalon Light".
    static let title = "Kalon"
    /// In the names of files and folders.
    static let file = "kalon"
    /// The lists of apps write {Name} and {name}.
    static func fill(_ text: String) -> String { text.replacingOccurrences(of: "{Name}", with: title).replacingOccurrences(of: "{name}", with: file) }
}
