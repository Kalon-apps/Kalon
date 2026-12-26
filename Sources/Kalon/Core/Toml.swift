import Foundation

typealias Table = [String: Any]

struct TomlError: LocalizedError {
    let line: Int, message: String
    var errorDescription: String? { "line \(line): \(message)" }
}

/// Reads TOML 1.0. Every number becomes a Double, and dates stay text.
/// It also notes where each setting stands in the file, so `TomlEdit` can change one and leave the rest alone.
struct Toml {
    /// One `key = value`. Ranges count bytes.
    struct Entry {
        let path: [String], section: Int
        let value: Range<Int>, statement: Range<Int>
        /// Written inside { } of another entry.
        let inside: Bool
    }
    struct Section { let path: [String], line: Range<Int>, repeats: Bool }

    private(set) var root = Table(), entries: [Entry] = [], sections: [Section] = []
    private let bytes: [UInt8]
    private var at = 0, line = 1
    private var defined: Set<[String]> = [], closed: Set<[String]> = []

    static func parse(_ text: String) throws -> Table { try Toml(text).root }
    /// What stands in a table, in the order of the file.
    func names(in table: String) -> [String] {
        let places = sections.map { (at: $0.line.lowerBound, path: $0.path) } + entries.map { (at: $0.statement.lowerBound, path: $0.path) }
        var seen = Set<String>()
        return places.sorted { $0.at < $1.at }.compactMap { place in
            place.path.count > 1 && place.path[0] == table && seen.insert(place.path[1]).inserted ? place.path[1] : nil
        }
    }

    init(_ text: String) throws {
        bytes = Array(text.utf8)
        var section: [String] = []
        // The [[section]] being read, and where in it: [[a]] and then [a.b] is a part of that one a.
        var item: Table?
        var list: [String] = []
        var part: [String] = []
        var lists: Set<[String]> = []
        var inner: Set<[String]> = []  // [[a.b]] in [[a]]: a list inside the part being read
        var start = 0
        func close() {
            guard let done = item else { return }
            root.set(list, (root.get(list) as? [Any] ?? []) + [done])
            item = nil
            part = []
            inner = []
        }
        while true {
            skip(lines: true)
            start = at
            guard let next = peek else {
                close()
                return
            }
            if next == Self.open {
                at += 1
                let repeats = peek == Self.open
                if repeats { at += 1 }
                section = try keyPath()
                try expect(Self.shut)
                if repeats { try expect(Self.shut) }
                let within = item != nil && section.count > list.count && section.starts(with: list)
                if !within { close() }
                sections.append(Section(path: section, line: start..<at, repeats: repeats || within))
                func named(_ path: [String]) -> String { "“" + path.joined(separator: ".") + "”" }
                for depth in 1..<max(1, section.count) where !within && !(root.get(Array(section.prefix(depth))) is Table?) {
                    throw fail("\(named(Array(section.prefix(depth)))) is already a setting")
                }
                if within {
                    part = Array(section.dropFirst(list.count))
                    let old = item!.get(part, through: inner)
                    guard old == nil || repeats && inner.contains(part) else { throw fail("\(named(section)) is there twice") }
                    for depth in 1..<max(1, part.count) where !inner.contains(Array(part.prefix(depth))) {
                        guard item!.get(Array(part.prefix(depth)), through: inner) is Table? else { throw fail("\(named(section)) is not a section") }
                    }
                    if repeats {
                        inner = inner.filter { !$0.starts(with: part) }
                        inner.insert(part)
                        item!.set(part, (old as? [Any] ?? []) + [Table()], through: inner.subtracting([part]))
                    } else {
                        item!.set(part, Table(), through: inner)
                    }
                } else if repeats {
                    guard root.get(section) == nil || lists.contains(section) else { throw fail("\(named(section)) is already a setting") }
                    lists.insert(section)
                    list = section
                    item = [:]
                } else {
                    guard defined.insert(section).inserted, !closed.contains(section) else { throw fail("[\(section.joined(separator: "."))] is there twice") }
                    guard root.get(section) == nil || root.get(section) is Table else { throw fail("“\(section.joined(separator: "."))” is already a setting") }
                    if root.get(section) == nil { root.set(section, Table()) }
                }
            } else {
                let key = try keyPath()
                try expect(UInt8(ascii: "="))
                skip()
                let mark = entries.count
                let from = at
                let full = section + key
                let value = try value(at: item == nil ? full : nil)
                if item != nil {
                    guard item!.get(part + key, through: inner) == nil else { throw fail("“\(key.joined(separator: "."))” is there twice") }
                    item!.set(part + key, value, through: inner)
                } else {
                    guard root.get(full) == nil else { throw fail("“\(key.joined(separator: "."))” is there twice") }
                    for depth in 1..<max(1, full.count) where !(root.get(Array(full.prefix(depth))) is Table?) {
                        throw fail("“\(full.prefix(depth).joined(separator: "."))” is not a section")
                    }
                    root.set(full, value)
                    for depth in section.count + 1..<max(section.count + 1, full.count) { closed.insert(Array(full.prefix(depth))) }
                    entries.insert(Entry(path: full, section: sections.count - 1, value: from..<at, statement: start..<at, inside: false), at: mark)
                }
            }
            skip()
            if let next = peek, next != Self.newline { throw fail("“\(Character(Unicode.Scalar(next)))” does not belong here") }
        }
    }

    // MARK: characters
    private static let newline = UInt8(ascii: "\n"), open = UInt8(ascii: "["), shut = UInt8(ascii: "]"), quote = UInt8(ascii: "\""), tick = UInt8(ascii: "'"),
        slash = UInt8(ascii: "\\")
    private var peek: UInt8? { at < bytes.count ? bytes[at] : nil }
    private func fail(_ message: String) -> TomlError { TomlError(line: line, message: message) }
    private func starts(_ three: UInt8) -> Bool { at + 2 < bytes.count && bytes[at] == three && bytes[at + 1] == three && bytes[at + 2] == three }
    private mutating func expect(_ byte: UInt8) throws {
        skip()
        guard peek == byte else { throw fail("“\(Character(Unicode.Scalar(byte)))” is missing") }
        at += 1
    }
    private mutating func skip(lines: Bool = false) {
        while let next = peek {
            switch next {
            case UInt8(ascii: "#"): while let c = peek, c != Self.newline { at += 1 }
            case Self.newline:
                guard lines else { return }
                line += 1
                at += 1
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"): at += 1
            default: return
            }
        }
    }

    // MARK: names and values
    private mutating func keyPath() throws -> [String] {
        var path: [String] = []
        while true {
            skip()
            if peek == Self.quote || peek == Self.tick {
                path.append(try string())
            } else {
                let from = at
                while let c = peek,
                    c == UInt8(ascii: "_") || c == UInt8(ascii: "-") || c >= 128 || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(c)
                        || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(c | 32)
                { at += 1 }
                guard at > from else { throw fail("a name is missing") }
                path.append(String(decoding: bytes[from..<at], as: UTF8.self))
            }
            skip()
            guard peek == UInt8(ascii: ".") else { return path }
            at += 1
        }
    }
    /// `path` is where the value will stand, or nil when it cannot be edited on its own.
    private mutating func value(at path: [String]?) throws -> Any {
        switch peek {
        case nil, Self.newline, UInt8(ascii: "#"): throw fail("a value is missing")
        case Self.quote, Self.tick: return try string()
        case Self.open: return try list()
        case UInt8(ascii: "{"): return try inlineTable(path)
        default: return try word()
        }
    }
    private mutating func list() throws -> [Any] {
        at += 1
        var items: [Any] = []
        while true {
            skip(lines: true)
            if peek == Self.shut {
                at += 1
                return items
            }
            items.append(try value(at: nil))
            skip(lines: true)
            if peek == UInt8(ascii: ",") { at += 1 } else if peek != Self.shut { throw fail("“,” or “]” is missing") }
        }
    }
    private mutating func inlineTable(_ path: [String]?) throws -> Table {
        at += 1
        var table = Table()
        while true {
            skip(lines: true)
            if peek == UInt8(ascii: "}") {
                at += 1
                return table
            }
            let start = at
            let key = try keyPath()
            try expect(UInt8(ascii: "="))
            skip()
            let mark = entries.count
            let from = at
            let value = try value(at: path.map { $0 + key })
            guard table.get(key) == nil else { throw fail("“\(key.joined(separator: "."))” is there twice") }
            table.set(key, value)
            if let path {
                entries.insert(Entry(path: path + key, section: sections.count - 1, value: from..<at, statement: start..<at, inside: true), at: mark)
            }
            skip(lines: true)
            if peek == UInt8(ascii: ",") { at += 1 } else if peek != UInt8(ascii: "}") { throw fail("“,” or “}” is missing") }
        }
    }
    private mutating func word() throws -> Any {
        let from = at
        while let c = peek, !" \t\r\n,]}#".utf8.contains(c) { at += 1 }
        let word = String(decoding: bytes[from..<at], as: UTF8.self)
        if word == "true" { return true }
        if word == "false" { return false }
        let plain = word.replacingOccurrences(of: "_", with: "")
        for (mark, base) in [("0x", 16), ("0o", 8), ("0b", 2)] where plain.hasPrefix(mark) {
            if let whole = Int(plain.dropFirst(2), radix: base) { return Double(whole) }
        }
        if let first = plain.utf8.first, "+-.0123456789".utf8.contains(first), let number = Double(plain), number.isFinite, !plain.lowercased().hasPrefix("0x")
        {
            return number
        }
        if word.range(of: #"^\d{4}-\d\d-\d\d|^\d\d:\d\d"#, options: .regularExpression) != nil { return word }
        throw fail(
            ["nan", "inf"].contains(plain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "+-")))
                ? "“\(word)” is not a usable number" : "“\(word)” needs quotes")
    }
    private mutating func string() throws -> String {
        let mark = bytes[at]
        let long = starts(mark)
        at += long ? 3 : 1
        var out: [UInt8] = []
        if long, peek == UInt8(ascii: "\r") { at += 1 }
        if long, peek == Self.newline {
            at += 1
            line += 1
        }
        while let c = peek {
            if long ? starts(mark) : c == mark {
                at += long ? 3 : 1
                while long, peek == mark {
                    out.append(mark)
                    at += 1
                }  // """" ends with one quote of its own
                return String(decoding: out, as: UTF8.self)
            }
            if c == Self.newline {
                guard long else { break }
                line += 1
            }
            at += 1
            if c == Self.slash, mark == Self.quote { try escape(into: &out) } else { out.append(c) }
        }
        throw fail("text is missing its closing quote")
    }
    private mutating func escape(into out: inout [UInt8]) throws {
        guard let c = peek else { throw fail("text is missing its closing quote") }
        at += 1
        switch c {
        case UInt8(ascii: "n"): out.append(10)
        case UInt8(ascii: "t"): out.append(9)
        case UInt8(ascii: "r"): out.append(13)
        case UInt8(ascii: "b"): out.append(8)
        case UInt8(ascii: "f"): out.append(12)
        case UInt8(ascii: "e"): out.append(27)
        case Self.quote, Self.slash: out.append(c)
        case UInt8(ascii: "u"), UInt8(ascii: "U"):
            let length = c == UInt8(ascii: "u") ? 4 : 8
            guard at + length <= bytes.count, let code = UInt32(String(decoding: bytes[at..<at + length], as: UTF8.self), radix: 16),
                let scalar = Unicode.Scalar(code)
            else { throw fail("“\\u” needs four characters of a code after it, such as \\uf0e7") }
            out += Array(String(scalar).utf8)
            at += length
        case UInt8(ascii: " "), UInt8(ascii: "\t"), Self.newline:  // a line that goes on below
            at -= 1
            while let next = peek, " \t\r\n".utf8.contains(next) {
                if next == Self.newline { line += 1 }
                at += 1
            }
        default: throw fail("“\\\(Character(Unicode.Scalar(c)))” means nothing. Write \\\\ for a backslash")
        }
    }
}

extension Dictionary where Key == String, Value == Any {
    /// A name in `lists` holds a list, and the way goes on in the last table of it.
    func get(_ path: [String], through lists: Set<[String]> = []) -> Any? {
        var here: Any = self
        for (depth, name) in path.enumerated() {
            if lists.contains(Array(path.prefix(depth))) { here = (here as? [Any])?.last ?? here }
            guard let next = (here as? Table)?[name] else { return nil }
            here = next
        }
        return here
    }
    mutating func set(_ path: [String], _ value: Any, through lists: Set<[String]> = [], depth: Int = 0) {
        guard depth < path.count else { return }
        let name = path[depth]
        if depth == path.count - 1 {
            self[name] = value
        } else if lists.contains(Array(path.prefix(depth + 1))), var list = self[name] as? [Any], var last = list.last as? Table {
            last.set(path, value, through: lists, depth: depth + 1)
            list[list.count - 1] = last
            self[name] = list
        } else {
            var inner = self[name] as? Table ?? Table()
            inner.set(path, value, through: lists, depth: depth + 1)
            self[name] = inner
        }
    }
    func merged(over base: Table) -> Table {
        base.merging(self) { below, above in
            if let below = below as? Table, let above = above as? Table { return above.merged(over: below) }
            return above
        }
    }
}
