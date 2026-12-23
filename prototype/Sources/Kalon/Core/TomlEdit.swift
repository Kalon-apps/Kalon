import Foundation

/// Changes single settings in a file's text and leaves everything else, comments included, exactly as it was.
/// A file with a mistake in it is not touched.
enum TomlEdit {
    /// nil removes the setting.
    static func set(_ text: String, _ table: [String], _ key: String, _ value: Any?) -> String {
        guard let file = try? Toml(text) else { return text }
        var bytes = Array(text.utf8)
        let full = table + [key]

        if let entry = file.entries.last(where: { $0.path == full }) {
            if let value {
                bytes.replaceSubrange(entry.value, with: Array(replacement(String(decoding: bytes[entry.value], as: UTF8.self), value).utf8))
            } else if entry.inside {
                removeInside(&bytes, entry)
            } else {
                bytes.removeSubrange(lines(around: entry.statement, bytes))
            }
            return String(decoding: bytes, as: UTF8.self)
        }
        if file.sections.contains(where: { $0.path.starts(with: full) }) || file.entries.contains(where: { $0.path.starts(with: full) }) {
            let without = remove(text, full)  // it has a section of its own
            return value == nil ? without : set(without, table, key, value)
        }
        guard let value else { return text }

        // Into a { } that is there already, or where a table's other settings stand.
        if let around = file.entries.last(where: { full.starts(with: $0.path) }) {
            let words = path(full.dropFirst(around.path.count)) + " = " + literal(value)
            guard bytes[around.value.lowerBound] == UInt8(ascii: "{") else {  // a plain value where a table belongs
                bytes.replaceSubrange(around.value, with: Array("{ \(words) }".utf8))
                return String(decoding: bytes, as: UTF8.self)
            }
            // Behind the last one there, or in front when there is none. A comma or a note may follow it.
            let last = file.entries.filter { $0.inside && around.value.contains($0.statement.lowerBound) }.map(\.statement.upperBound).max()
            let new = last == nil ? " \(words)" + (bytes[around.value.lowerBound + 1] == UInt8(ascii: "}") ? " " : "") : ", \(words)"
            let spot = last ?? around.value.lowerBound + 1
            bytes.insert(contentsOf: Array(new.utf8), at: spot)
            return String(decoding: bytes, as: UTF8.self)
        }
        func insert(_ words: String, inSection index: Int) -> String {
            let last = file.entries.last { $0.section == index && !$0.inside }?.statement ?? (index >= 0 ? file.sections[index].line : nil)
            let spot = last.map { lines(around: $0, bytes).upperBound } ?? 0
            let ready = spot == 0 || bytes[spot - 1] == 10
            bytes.insert(contentsOf: Array(((ready ? "" : "\n") + words + "\n").utf8), at: spot)
            return String(decoding: bytes, as: UTF8.self)
        }
        if table.isEmpty {
            if file.entries.contains(where: { $0.section == -1 }) || file.sections.isEmpty { return insert("\(name(key)) = \(literal(value))", inSection: -1) }
            let spot = start(ofSection: 0, file, bytes)
            bytes.insert(contentsOf: Array("\(name(key)) = \(literal(value))\n\n".utf8), at: spot)
            return String(decoding: bytes, as: UTF8.self)
        }
        if let index = file.sections.lastIndex(where: { $0.path == table && !$0.repeats }) {
            return insert("\(name(key)) = \(literal(value))", inSection: index)
        }
        // "clock.size = 13" under [widget]: the new one is written the same way.
        func depth(_ entry: Toml.Entry) -> Int { entry.section < 0 ? 0 : file.sections[entry.section].path.count }
        if let near = file.entries.last(where: { !$0.inside && depth($0) < table.count && $0.path.count > table.count && $0.path.starts(with: table) }) {
            return insert(path(full.dropFirst(depth(near))) + " = " + literal(value), inSection: near.section)
        }
        var end = bytes.count
        while end > 0, " \t\n\r".utf8.contains(bytes[end - 1]) { end -= 1 }
        let head = end == 0 ? "" : String(decoding: bytes[..<end], as: UTF8.self) + "\n\n"
        return head + "[\(path(table[...]))]\n\(name(key)) = \(literal(value))\n"
    }

    /// Removes a whole section and the ones below it. Notes above the next section stay.
    static func remove(_ text: String, _ table: [String]) -> String {
        guard let file = try? Toml(text) else { return text }
        var bytes = Array(text.utf8)
        var gone: [Range<Int>] = []
        for (index, section) in file.sections.enumerated() where section.path.starts(with: table) {
            gone.append(start(ofSection: index, file, bytes)..<(index + 1 < file.sections.count ? start(ofSection: index + 1, file, bytes) : bytes.count))
        }
        var inside: Toml.Entry?
        for entry in file.entries where entry.path.starts(with: table) && !gone.contains(where: { $0.contains(entry.statement.lowerBound) }) {
            if entry.inside { inside = inside ?? entry } else { gone.append(lines(around: entry.statement, bytes)) }
        }
        for range in gone.sorted(by: { $0.lowerBound > $1.lowerBound }) { bytes.removeSubrange(range) }
        if gone.isEmpty, let inside { removeInside(&bytes, inside) }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Gives a section, and the ones below it, another last name. Its place and its notes stay.
    static func rename(_ text: String, _ table: [String], to new: String) -> String {
        guard let file = try? Toml(text), let value = file.root.get(table) as? Table else { return text }
        let other = table.dropLast() + [new]
        func isPart(_ path: [String]) -> Bool { path.starts(with: table) }
        if file.entries.contains(where: { entry in isPart(entry.path) && !entry.inside && !(entry.section >= 0 && isPart(file.sections[entry.section].path)) })
            || file.entries.contains(where: { $0.inside && $0.path == table })
        {
            // Written without a section of its own, so there is no heading to change.
            return value.keys.sorted().reduce(remove(text, table)) { set($0, Array(other), $1, value[$1]) }
        }
        var bytes = Array(text.utf8)
        for section in file.sections.reversed() where isPart(section.path) {
            let words = path((other + section.path.dropFirst(table.count))[...])
            bytes.replaceSubrange(section.line, with: Array((section.repeats ? "[[\(words)]]" : "[\(words)]").utf8))
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: writing values
    static func literal(_ value: Any) -> String {
        switch value {
        case let text as String: return quoted(text)
        case let on as Bool where type(of: value) == Bool.self: return on ? "true" : "false"
        case let number as Double:
            guard number.isFinite else { return "0" }
            let short = (number * 1000).rounded() / 1000
            return short == short.rounded() && abs(short) < 1e12 ? String(Int(short)) : String(short)
        case let number as Int: return String(number)
        case let list as [Any]: return "[" + list.map(literal).joined(separator: ", ") + "]"
        case let table as Table:
            return table.isEmpty ? "{}" : "{ " + table.keys.sorted().map { name($0) + " = " + literal(table[$0]!) }.joined(separator: ", ") + " }"
        default: return "\"\""
        }
    }
    private static func quoted(_ text: String) -> String {
        "\""
            + text.unicodeScalars.map { c in
                switch c {
                case "\\": "\\\\"
                case "\"": "\\\""
                case "\n": "\\n"
                case "\t": "\\t"
                case _ where c.value < 32 || c.value == 127: String(format: "\\u%04x", c.value)
                default: String(c)
                }
            }.joined() + "\""
    }
    static func name(_ key: String) -> String { key.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? key : quoted(key) }
    private static func path(_ keys: ArraySlice<String>) -> String { keys.map(name).joined(separator: ".") }

    /// The new value, written the way the old one was: a list with one item on each line keeps its lines and their notes.
    private static func replacement(_ old: String, _ value: Any) -> String {
        guard let list = value as? [Any], old.hasPrefix("["), old.contains("\n") else { return literal(value) }
        var known: [String: (above: String, after: String)] = [:]
        var above = ""
        var indent = "  "
        for line in old.dropFirst().dropLast().components(separatedBy: "\n") {
            let bare = line.trimmingCharacters(in: .whitespaces)
            if bare.isEmpty { continue }
            if bare.hasPrefix("#") {
                above += line + "\n"
                continue
            }
            guard let items = try? Toml.parse("x = [\(line)\n]")["x"] as? [Any], items.count == 1 else { return literal(value) }
            let own = literal(items[0])
            indent = String(line.prefix { $0 == " " || $0 == "\t" })
            // Whatever follows the item and its comma is a note.
            let rest = bare.dropFirst(own.count).trimmingCharacters(in: CharacterSet(charactersIn: ", \t"))
            known[own] = (above, rest.hasPrefix("#") ? " " + rest : "")
            above = ""
        }
        let lines = list.map { item -> String in
            let own = literal(item)
            let notes = known[own]
            return (notes?.above ?? "") + indent + own + "," + (notes?.after ?? "") + "\n"
        }
        return "[\n" + lines.joined() + above + "]"
    }

    // MARK: places in the text
    /// The whole lines something stands on, with the note behind it.
    private static func lines(around range: Range<Int>, _ bytes: [UInt8]) -> Range<Int> {
        var from = range.lowerBound
        var to = range.upperBound
        while from > 0, bytes[from - 1] != 10 { from -= 1 }
        while to < bytes.count, bytes[to] != 10 { to += 1 }
        return from..<min(bytes.count, to + 1)
    }
    /// A section begins with the notes directly above it.
    private static func start(ofSection index: Int, _ file: Toml, _ bytes: [UInt8]) -> Int {
        var from = lines(around: file.sections[index].line, bytes).lowerBound
        while from > 0 {
            let above = lines(around: from - 1..<from - 1, bytes)
            let first = bytes[above].first { $0 != 32 && $0 != 9 }
            guard first == UInt8(ascii: "#"), above.lowerBound > 0 || index > 0 else { return from }  // a note on the first line is about the file
            from = above.lowerBound
        }
        return from
    }
    private static func removeInside(_ bytes: inout [UInt8], _ entry: Toml.Entry) {
        var from = entry.statement.lowerBound
        var to = entry.statement.upperBound
        func blank(_ place: Int) -> Bool { " \t\r\n".utf8.contains(bytes[place]) }
        while to < bytes.count, blank(to) { to += 1 }
        if to < bytes.count, bytes[to] == UInt8(ascii: ",") {
            to += 1
            while to < bytes.count, bytes[to] == 32 { to += 1 }
        } else {  // the last one takes the comma before it
            to = entry.statement.upperBound
            var back = from
            while back > 0, blank(back - 1) { back -= 1 }
            if back > 0, bytes[back - 1] == UInt8(ascii: ",") {
                from = back - 1
            }
        }
        bytes.removeSubrange(from..<to)
    }
}
