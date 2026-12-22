import Foundation

/// Changes single settings in a file's text and leaves everything else, comments included, exactly as it was.
enum TomlEdit {
    static func literal(_ v: Any) -> String {
        switch v {
        case let s as String: return "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t") + "\""
        case let b as Bool where type(of: v) == Bool.self: return b ? "true" : "false"
        case let d as Double: let r = (d * 1000).rounded() / 1000; return r == r.rounded() && abs(r) < 1e12 ? String(Int(r)) : String(r)
        case let i as Int: return String(i)
        case let l as [Any]: return "[" + l.map(literal).joined(separator: ", ") + "]"
        case let t as Table: return "{ " + t.keys.sorted().map { name($0) + " = " + literal(t[$0]!) }.joined(separator: ", ") + " }"
        default: return "\"\""
        }
    }
    static func name(_ k: String) -> String { k.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? k : literal(k) }

    /// Bracket depth added by a line and where its comment starts, ignoring anything inside quotes.
    private static func scan(_ line: String) -> (depth: Int, comment: String.Index?) {
        var depth = 0, quote: Character?, skip = false
        for i in line.indices {
            let c = line[i]
            if skip { skip = false; continue }
            if let q = quote { if c == "\\", q == "\"" { skip = true } else if c == q { quote = nil }; continue }
            switch c { case "\"", "'": quote = c; case "[", "{": depth += 1; case "]", "}": depth -= 1; case "#": return (depth, i); default: break }
        }
        return (depth, nil)
    }
    private static func header(_ line: String) -> [String]? {
        let t = line.trimmingCharacters(in: .whitespaces); guard t.hasPrefix("[") else { return nil }
        let bare = String(scan(t).comment.map { t[..<$0] } ?? t[...])
        guard let p = try? Toml.parse(bare) else { return nil }
        var path: [String] = [], at = p
        while let k = at.keys.first { path.append(k); at = at[k] as? Table ?? [:] }
        return path
    }
    private struct Entry { let table: [String], key: String, lines: Range<Int> }
    private static func entries(_ lines: [String]) -> (entries: [Entry], headers: [(path: [String], line: Int)]) {
        var table: [String] = [], out: [Entry] = [], heads: [([String], Int)] = [], i = 0
        while i < lines.count {
            let l = lines[i], t = l.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { i += 1; continue }
            if let h = header(l) { table = h; heads.append((h, i)); i += 1; continue }
            var depth = scan(l).depth, end = i + 1
            while depth > 0, end < lines.count { depth += scan(lines[end]).depth; end += 1 }
            if let p = try? Toml.parse(lines[i..<end].joined(separator: "\n")) {
                var path: [String] = [], at: Any = p; let dots = keyDepth(l)
                while path.count < dots, let d = at as? Table, let k = d.keys.first { path.append(k); at = d[k]! }
                if let k = path.last { out.append(Entry(table: table + path.dropLast(), key: k, lines: i..<end)) }
            }
            i = end
        }
        return (out, heads)
    }
    private static func keyDepth(_ line: String) -> Int {
        var n = 1, quote: Character?
        for c in line { if let q = quote { if c == q { quote = nil } } else if c == "\"" || c == "'" { quote = c } else if c == "=" { break } else if c == "." { n += 1 } }
        return n
    }

    /// nil removes the setting.
    static func set(_ text: String, _ table: [String], _ key: String, _ value: Any?) -> String {
        var lines = text.components(separatedBy: "\n"); let (all, heads) = entries(lines)
        if let e = all.last(where: { $0.table == table && $0.key == key }) {
            guard let value else { lines.removeSubrange(e.lines); return lines.joined(separator: "\n") }
            let last = lines[e.lines.upperBound - 1], note = scan(last).comment.map { i -> String in
                let start = last[..<i].lastIndex { $0 != " " && $0 != "\t" }.map(last.index(after:)) ?? i; return String(last[start...])
            } ?? ""
            lines.replaceSubrange(e.lines, with: ["\(name(key)) = \(literal(value))\(note)"]); return lines.joined(separator: "\n")
        }
        guard let value else { return text }
        let entry = "\(name(key)) = \(literal(value))"
        if table.isEmpty {                                                       // before the first section
            lines.insert(entry, at: all.last { $0.table.isEmpty }?.lines.upperBound ?? heads.first?.line ?? lines.count)
        } else if let h = heads.last(where: { $0.path == table }) {
            let after = all.last { $0.table == table && $0.lines.lowerBound > h.line }?.lines.upperBound ?? h.line + 1
            lines.insert(entry, at: after)
        } else {
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            lines += ["", "[" + table.map(name).joined(separator: ".") + "]", entry, ""]
        }
        return lines.joined(separator: "\n")
    }
    /// Removes a whole section and the ones below it.
    static func remove(_ text: String, _ table: [String]) -> String {
        var lines = text.components(separatedBy: "\n"); let heads = entries(lines).headers
        for (n, h) in heads.enumerated().reversed() where Array(h.path.prefix(table.count)) == table {
            lines.removeSubrange(h.line..<(n + 1 < heads.count ? heads[n + 1].line : lines.count))
        }
        return lines.joined(separator: "\n")
    }
}
