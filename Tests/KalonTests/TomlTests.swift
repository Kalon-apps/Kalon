import Testing

@testable import Kalon

@MainActor @Suite struct TomlReading {
    @Test func readsEveryKindOfText() throws {
        let table = try Toml.parse(
            #"""
            a = "tab\t quote\" slash\\ icon\uf0e7 \U0001F600"
            b = 'no \escapes'
            c = """
            two
            lines"""
            d = '''raw \n'''
            """# + "\n")
        #expect(table["a"] as? String == "tab\t quote\" slash\\ icon\u{f0e7} 😀")
        #expect(table["b"] as? String == #"no \escapes"#)
        #expect(table["c"] as? String == "two\nlines")
        #expect(table["d"] as? String == #"raw \n"#)
    }
    @Test func readsNumbersAndDates() throws {
        let table = try Toml.parse("a = 1_000\nb = -2.5e3\nc = 0xff\nd = 2026-12-22T10:00:00Z\ne = +7\n")
        #expect(table["a"] as? Double == 1000 && table["b"] as? Double == -2500 && table["c"] as? Double == 255 && table["e"] as? Double == 7)
        #expect(table["d"] as? String == "2026-12-22T10:00:00Z")
    }
    @Test func readsTablesOfEveryShape() throws {
        let table = try Toml.parse("a.b = 1\n[x.y]\nz = { p = 1, q.r = [1, [2]] }\n[[many]]\nn = 1\n[[many]]\nn = 2\n")
        #expect(table.get(["a", "b"]) as? Double == 1 && table.get(["x", "y", "z", "q", "r"]) is [Any])
        #expect((table["many"] as? [Table])?.count == 2)
    }
    @Test(arguments: [
        "a = 1\na = 2", "[a]\n[a]", "a = nan", "a = inf", "a = \"x", "a = yes", "a =", "[a", "a = [1, 2", "a = \"\\q\"", "a = 1 b = 2", "a = 1\n[a]\nb = 1",
        "= 1", "a.b = 1\n[a]\nc = 2",
    ])
    func refusesMistakes(_ text: String) { #expect(throws: TomlError.self) { try Toml.parse(text) } }
    @Test func partsOfARepeatedSection() throws {
        let all = try Toml.parse("[[a]]\nn = 1\n[a.b]\nx = 2\n[a.b.c]\ny = 3\n[[a]]\nn = 4\n[a.b]\nx = 5\n[z]\nn = 6\n")
        let items = try #require(all["a"] as? [Table])
        #expect(items.count == 2 && items[0].get(["b", "x"]) as? Double == 2 && items[0].get(["b", "c", "y"]) as? Double == 3)
        #expect(items[1]["n"] as? Double == 4 && items[1].get(["b", "x"]) as? Double == 5 && all.get(["z", "n"]) as? Double == 6)
        #expect(throws: TomlError.self) { try Toml.parse("[[a]]\nb = 1\n[a.b]\nx = 2\n") }
        #expect(throws: TomlError.self) { try Toml.parse("a = [1]\n[a.b]\nx = 2\n") }
        #expect(throws: TomlError.self) { try Toml.parse("a = 1\n[[a]]\nx = 2\n") }
    }
    /// As Codex writes its hooks: a repeated section inside a repeated one.
    @Test func repeatedSectionsInside() throws {
        let text =
            "[[h.pre]]\nn = 1\n[[h.pre.hooks]]\nc = 2\n[h.pre.hooks.env]\ne = 3\n[[h.pre.hooks]]\nc = 4\n[h.pre.hooks.env]\ne = 5\n"
            + "[[h.pre]]\n[[h.pre.hooks]]\nc = 6\n[tui]\ntheme = \"old\"\n"
        let pre = try #require(try Toml.parse(text).get(["h", "pre"]) as? [Table])
        let hooks = try #require(pre.first?["hooks"] as? [Table])
        #expect(pre.count == 2 && hooks.map { $0["c"] as? Double } == [2, 4] && hooks.map { $0.get(["env", "e"]) as? Double } == [3, 5])
        #expect((pre.last?["hooks"] as? [Table])?.map { $0["c"] as? Double } == [6])
        #expect(try Toml.parse(TomlEdit.set(text, ["tui"], "theme", "kalon")).get(["tui", "theme"]) as? String == "kalon")
        #expect(throws: TomlError.self) { try Toml.parse("[[a]]\nb = [1]\n[[a.b]]\n") }
        #expect(throws: TomlError.self) { try Toml.parse("[[a]]\n[a.b]\n[[a.b]]\n") }
        #expect(throws: TomlError.self) { try Toml.parse("[[a]]\n[[a.b]]\n[a.b]\n") }
    }
    /// Where the words of an error are shown as they come, they say the line and the reason.
    @Test func aMistakeSaysItself() {
        #expect(throws: TomlError.self) {
            do { _ = try Toml.parse("a = 1\nb = oops\n") } catch {
                #expect(error.localizedDescription == "line 2: “oops” needs quotes")
                throw error
            }
        }
    }
    @Test func linesFromWindows() throws {
        #expect(try Toml.parse("a = \"\"\"\r\nhi\"\"\"\r\nb = 2\r\n")["a"] as? String == "hi")
    }
    @Test func namesTheLineOfAMistake() {
        do {
            _ = try Toml.parse("a = 1\n\n# note\nb = oops\n")
            Issue.record("accepted")
        } catch { #expect((error as? TomlError)?.line == 4) }
    }
}

@MainActor @Suite struct TomlEditing {
    let text =
        "# top note\n[bar]\nposition = \"top\"   # which edge # really\nleft = [\n  \"clock\", # first\n  # about music\n  \"music\"\n]\n\n[widget.tray.icons]\n\"CC Switch\" = \"a.b\"\n\n# about style\n[style]\nsize = 13\n"
    private func value(_ text: String, _ path: String...) -> Any? { (try? Toml.parse(text))?.get(path) }

    @Test func aChangeTouchesOnlyItsOwnValue() {
        #expect(TomlEdit.set(text, ["bar"], "position", "left") == text.replacingOccurrences(of: "\"top\"", with: "\"left\""))
    }
    @Test func aListKeepsTheNotesOfItsLines() {
        let new = TomlEdit.set(text, ["bar"], "left", ["music", "wifi", "clock"] as [Any])
        #expect(value(new, "bar", "left") as? [String] == ["music", "wifi", "clock"])
        #expect(new.contains("\"clock\", # first") && new.contains("# about music\n  \"music\""))
    }
    @Test func newSettingsLandInTheirSection() {
        let new = TomlEdit.set(text, ["bar"], "gap", 2.5)
        #expect(value(new, "bar", "gap") as? Double == 2.5 && value(new, "widget", "tray", "icons", "gap") == nil)
        let deeper = TomlEdit.set(text, ["widget", "workspaces", "focused"], "width", 34.0)
        #expect(value(deeper, "widget", "workspaces", "focused", "width") as? Double == 34)
        #expect(value(TomlEdit.set("", ["bar"], "gap", 1.0), "bar", "gap") as? Double == 1)
        #expect(value(TomlEdit.set("[a]\nb = 1", ["a"], "c", 2.0), "a", "c") as? Double == 2)
        #expect(value(TomlEdit.set(text, [], "hotkey", "alt"), "hotkey") as? String == "alt")
    }
    @Test func removingASectionLeavesItsNeighbour() {
        let new = TomlEdit.remove(text, ["widget", "tray"])
        #expect(value(new, "widget", "tray", "icons") == nil && new.contains("# about style\n[style]\nsize = 13"))
    }
    @Test func editsInsideInlineTables() {
        let inline = "[widget]\nclock = { size = 12, color = \"primary\" } # mine\nwifi = {}\n"
        #expect(TomlEdit.set(inline, ["widget", "clock"], "size", 15.0) == inline.replacingOccurrences(of: "12", with: "15"))
        #expect(value(TomlEdit.set(inline, ["widget", "clock"], "weight", "bold"), "widget", "clock", "weight") as? String == "bold")
        #expect(value(TomlEdit.set(inline, ["widget", "wifi"], "size", 9.0), "widget", "wifi", "size") as? Double == 9)
        for key in ["size", "color"] {
            let without = TomlEdit.set(inline, ["widget", "clock"], key, nil)
            #expect(value(without, "widget", "clock", key) == nil && (value(without, "widget", "clock") as? Table)?.count == 1 && without.contains("# mine"))
        }
    }
    @Test func editsDottedNames() {
        let dotted = "bar.gap = 3\n[widget]\nclock.size = 12\n"
        #expect(TomlEdit.set(dotted, ["bar"], "gap", 4.0) == dotted.replacingOccurrences(of: "gap = 3", with: "gap = 4"))
        #expect(value(TomlEdit.set(dotted, ["bar"], "padding", 4.0), "bar", "padding") as? Double == 4)
        #expect(value(TomlEdit.set(dotted, ["widget", "clock"], "weight", "bold"), "widget", "clock", "weight") as? String == "bold")
        #expect(value(TomlEdit.remove(dotted, ["widget", "clock"]), "widget", "clock") == nil)
    }
    @Test func neverMixesUpRepeatedSections() {
        let many = "[bar]\ngap = 1\n[[rule]]\nname = \"a\"\n[[rule]]\nname = \"b\"\n"
        #expect(value(TomlEdit.set(many, ["bar"], "gap", 2.0), "bar", "gap") as? Double == 2)
        #expect((value(TomlEdit.set(many, ["bar"], "gap", 2.0), "rule") as? [Any])?.count == 2)
    }
    /// Every one of these once gave a file that could no longer be read, or lost something.
    @Test(arguments: [
        ("[a]\nx = 5\n", ["a", "x"], "b"), ("a = {\n  x = 1,\n}\n", ["a"], "b"), ("a = {\tx = 1\t}\n", ["a"], "b"), ("a = { x = 1 # note\n}\n", ["a"], "b"),
        ("a = { x = 1, # note\n}\n", ["a"], "b"), ("a = {\n}\n", ["a"], "b"),
    ]) func aChangeNeverBreaksTheFile(_ text: String, _ table: [String], _ key: String) throws {
        let new = try Toml.parse(TomlEdit.set(text, table, key, 2.0))
        #expect(new.get(table + [key]) as? Double == 2)
        let gone = try Toml.parse(TomlEdit.set(TomlEdit.set(text, table, key, 2.0), table, key, nil))
        #expect(gone.get(table + [key]) == nil && (table == ["a", "x"] || text.contains("{\n}") || gone.get(["a", "x"]) as? Double == 1))
    }
    @Test func aBrokenFileIsLeftAlone() { #expect(TomlEdit.set("[bar\ngap = 1", ["bar"], "gap", 2.0) == "[bar\ngap = 1") }
    @Test(arguments: ["a\"b\\c\nd", "\u{1b}[31m", "\u{f0e7}", "tab\tend", "#not a note", ""])
    func textSurvives(_ words: String) { #expect(value(TomlEdit.set(text, ["style"], "font", words), "style", "font") as? String == words) }

    /// Random edits on every shape of file: always readable, always what was asked for, and nothing else changes.
    @Test func thousandsOfRandomEdits() throws {
        var random = Repeatable(seed: 7)
        let starts = [text, "[widget]\nclock = { size = 12, color = \"primary\" }\n", "bar.gap = 3\n[widget]\nclock.size = 12\n", ""]
        let tables = [["bar"], ["style"], ["widget", "clock"], ["widget", "tray", "icons"], ["widget", "clock", "focused"]]
        let keys = ["gap", "size", "color", "CC Switch"]
        for start in starts {
            var now = start
            for step in 0..<800 {
                let table = tables.randomElement(using: &random)!
                let key = keys.randomElement(using: &random)!
                let value: Any? = [1.5, "text # \"x\"", true, ["a", "b"] as [Any], nil, nil][Int.random(in: 0..<6, using: &random)]
                var want = try Toml.parse(now)
                let new = TomlEdit.set(now, table, key, value)
                if let value { want.set(table + [key], value) } else { want = want.without(table + [key]) }
                let got = try Toml.parse(new)
                #expect(
                    TomlEdit.literal(got.withoutEmpties) == TomlEdit.literal(want.withoutEmpties),
                    "step \(step): \(table).\(key) = \(String(describing: value))\n\(now)")
                now = new
            }
        }
    }
}

struct Repeatable: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
extension Table {
    func without(_ path: [String]) -> Table {
        var copy = self
        if path.count == 1 { copy[path[0]] = nil } else if let inner = self[path[0]] as? Table { copy[path[0]] = inner.without(Array(path.dropFirst())) }
        return copy
    }
    var withoutEmpties: Table {
        var copy = Table()
        for (key, value) in self {
            guard let inner = value as? Table else {
                copy[key] = value
                continue
            }
            let small = inner.withoutEmpties
            if !small.isEmpty { copy[key] = small }
        }
        return copy
    }
}
