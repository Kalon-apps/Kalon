import Foundation

/// Memory that is free again goes back to macOS at once instead of being kept in case it is needed soon. Many of macOS's own helpers run like this.
/// It is a word in the environment, which is read before the first line of a program.
enum SpareMemory {
    private static let word = "MallocSpaceEfficient"
    /// For the programs that stay for a while. One that was started without the word starts once more in its own place, with the same number.
    static func giveBack() {
        if getenv(word) != nil {
            unsetenv(word)  // the person's own commands begin as they always did
        } else if let program = Bundle.main.executablePath {
            setenv(word, "1", 1)
            execv(program, CommandLine.unsafeArgv)
            unsetenv(word)
        }
    }
    /// What Kalon starts of its own has it from the beginning.
    static let environment = helperEnvironment.merging([word: "1"]) { $1 }
}
