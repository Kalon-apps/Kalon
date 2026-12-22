import Foundation

typealias Table = [String: Any]

struct TomlError: Error { let line: Int; let message: String }

/// Small TOML reader: tables, dotted headers, strings, numbers, booleans, nested arrays, inline tables.
struct Toml {
    private var s: [Character], i = 0, line = 1
    private init(_ text: String) { s = Array(text.replacingOccurrences(of: "\r\n", with: "\n")) }

    static func parse(_ text: String) throws -> Table {
        var p = Toml(text); var root = Table(); var path: [String] = [], item: Table?
        func close() { if let i = item { root.set(path, (root.get(path) as? [Any] ?? []) + [i]) }; item = nil }
        while true {
            p.skip(newlines: true)
            guard let c = p.peek else { close(); return root }
            if c == "[" {
                close(); p.i += 1
                if p.peek == "[" { p.i += 1; path = try p.keyPath(); try p.expect("]"); try p.expect("]"); item = Table() }     // [[one of many]]
                else { path = try p.keyPath(); try p.expect("]")
                root.set(path, root.get(path) as? Table ?? Table()) }
            } else {
                let key = try p.keyPath(); try p.expect("="); p.skip()
                let v = try p.value()
                if item != nil { item!.set(key, v) } else { root.set(path + key, v) }
            }
            p.skip()
            if let c = p.peek, c != "\n" { throw p.fail("unexpected '\(c)'") }
        }
    }

    private var peek: Character? { i < s.count ? s[i] : nil }
    private func fail(_ m: String) -> TomlError { TomlError(line: line, message: m) }
    private mutating func expect(_ c: Character) throws {
        skip(); guard peek == c else { throw fail("expected '\(c)'") }; i += 1
    }
    private mutating func skip(newlines: Bool = false) {
        while let c = peek {
            if c == "#" { while let d = peek, d != "\n" { i += 1 } }
            else if c == "\n" { guard newlines else { return }; line += 1; i += 1 }
            else if c == " " || c == "\t" { i += 1 } else { return }
        }
    }
    private mutating func keyPath() throws -> [String] {
        var out: [String] = []
        while true {
            skip()
            if peek == "\"" || peek == "'" { out.append(try string()) } else {
                var k = ""
                while let c = peek, c.isLetter || c.isNumber || c == "_" || c == "-" { k.append(c); i += 1 }
                guard !k.isEmpty else { throw fail("expected a name") }
                out.append(k)
            }
            skip(); if peek == "." { i += 1 } else { return out }
        }
    }
    private mutating func string() throws -> String {
        let q = s[i]; i += 1; var out = ""
        while let c = peek, c != q {
            if c == "\n" { throw fail("text is missing its closing quote") }
            i += 1
            if c == "\\", q == "\"", let e = peek {
                i += 1; out.append(e == "n" ? "\n" : e == "t" ? "\t" : e)
            } else { out.append(c) }
        }
        guard peek == q else { throw fail("text is missing its closing quote") }
        i += 1; return out
    }
    private mutating func value() throws -> Any {
        guard let c = peek else { throw fail("missing value") }
        if c == "\"" || c == "'" { return try string() }
        if c == "[" {
            i += 1; var out: [Any] = []
            while true {
                skip(newlines: true)
                if peek == "]" { i += 1; return out }
                out.append(try value()); skip(newlines: true)
                if peek == "," { i += 1 } else if peek != "]" { throw fail("expected ',' or ']'") }
            }
        }
        if c == "{" {
            i += 1; var out = Table()
            while true {
                skip(newlines: true)
                if peek == "}" { i += 1; return out }
                let k = try keyPath(); try expect("="); skip(); out.set(k, try value()); skip(newlines: true)
                if peek == "," { i += 1 } else if peek != "}" { throw fail("expected ',' or '}'") }
            }
        }
        var w = ""
        while let c = peek, !" \t\n,]}#".contains(c) { w.append(c); i += 1 }
        if w == "true" { return true }
        if w == "false" { return false }
        if let d = Double(w.replacingOccurrences(of: "_", with: "")) { return d }
        throw fail("'\(w)' needs quotes")
    }
}

extension Dictionary where Key == String, Value == Any {
    func get(_ path: [String]) -> Any? {
        guard let f = path.first else { return self }
        return path.count == 1 ? self[f] : (self[f] as? Table)?.get(Array(path.dropFirst()))
    }
    mutating func set(_ path: [String], _ v: Any) {
        guard let f = path.first else { return }
        if path.count == 1 { self[f] = v; return }
        var sub = self[f] as? Table ?? Table(); sub.set(Array(path.dropFirst()), v); self[f] = sub
    }
    func merged(over base: Table) -> Table {
        var out = base
        for (k, v) in self {
            if let a = v as? Table, let b = base[k] as? Table { out[k] = a.merged(over: b) } else { out[k] = v }
        }
        return out
    }
}
