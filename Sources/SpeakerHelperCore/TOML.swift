import Foundation

/// The small TOML subset config.toml uses: [tables], key = value with strings,
/// integers, floats and booleans, and # comments.
public enum TomlValue: Equatable, CustomStringConvertible {
    case string(String), int(Int), double(Double), bool(Bool)

    public var number: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        default: return nil
        }
    }

    public var typeName: String {
        switch self {
        case .string: return "string"
        case .int, .double: return "number"
        case .bool: return "boolean"
        }
    }

    /// TOML spelling of the value, e.g. "\"red\"", 3, 0.35, true.
    public var toml: String {
        switch self {
        case .string(let s):
            var out = "\""
            for ch in s.unicodeScalars {
                switch ch {
                case "\"": out += "\\\""
                case "\\": out += "\\\\"
                case "\n": out += "\\n"
                case "\t": out += "\\t"
                case "\r": out += "\\r"
                default:
                    if ch.value < 0x20 { out += String(format: "\\u%04X", ch.value) } else { out.unicodeScalars.append(ch) }
                }
            }
            return out + "\""
        case .int(let i): return String(i)
        case .double(let d):
            if d == d.rounded() && abs(d) < 1e15 { return String(format: "%.1f", d) }
            var s = String(d)
            if s.hasSuffix(".0") { s.removeLast(2) }
            return s
        case .bool(let b): return b ? "true" : "false"
        }
    }

    public var description: String { toml }
}

public struct TomlError: Error, CustomStringConvertible {
    public let line: Int
    public let message: String
    public var description: String { "line \(line): \(message)" }
}

public typealias TomlTables = [String: [String: TomlValue]]

public enum TOML {
    /// Parse text into tables. Keys before the first [table] go under "".
    public static func parse(_ text: String) throws -> TomlTables {
        var out: TomlTables = [:]
        var section = ""
        for (n, raw) in text.components(separatedBy: "\n").enumerated() {
            let lineNo = n + 1
            var s = Substring(raw.trimmingCharacters(in: .whitespaces))
            if s.isEmpty || s.hasPrefix("#") { continue }
            if s.hasPrefix("[") {
                guard let close = s.firstIndex(of: "]") else { throw TomlError(line: lineNo, message: "missing ]") }
                let name = s[s.index(after: s.startIndex)..<close].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !name.hasPrefix("[") else { throw TomlError(line: lineNo, message: "bad table name") }
                let rest = s[s.index(after: close)...].trimmingCharacters(in: .whitespaces)
                guard rest.isEmpty || rest.hasPrefix("#") else { throw TomlError(line: lineNo, message: "text after ]") }
                section = name
                if out[section] != nil { throw TomlError(line: lineNo, message: "table [\(name)] defined twice") }
                out[section] = [:]
                continue
            }
            let key = try parseKey(&s, lineNo)
            s = s.drop(while: { $0 == " " || $0 == "\t" })
            guard s.first == "=" else { throw TomlError(line: lineNo, message: "expected = after \(key)") }
            s = s.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
            let value = try parseValue(&s, lineNo)
            let rest = s.trimmingCharacters(in: .whitespaces)
            guard rest.isEmpty || rest.hasPrefix("#") else { throw TomlError(line: lineNo, message: "text after the value of \(key)") }
            if out[section]?[key] != nil { throw TomlError(line: lineNo, message: "\(key) defined twice") }
            out[section, default: [:]][key] = value
        }
        return out
    }

    static func parseKey(_ s: inout Substring, _ line: Int) throws -> String {
        if s.first == "\"" || s.first == "'" {
            guard case .string(let k) = try parseValue(&s, line) else { throw TomlError(line: line, message: "bad key") }
            return k
        }
        let key = s.prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
        guard !key.isEmpty else { throw TomlError(line: line, message: "expected a key") }
        s = s.dropFirst(key.count)
        return String(key)
    }

    static func parseValue(_ s: inout Substring, _ line: Int) throws -> TomlValue {
        guard let first = s.first else { throw TomlError(line: line, message: "missing value") }
        if first == "\"" {
            var out = ""
            var i = s.index(after: s.startIndex)
            while i < s.endIndex {
                let ch = s[i]
                if ch == "\"" { s = s[s.index(after: i)...]; return .string(out) }
                if ch == "\\" {
                    i = s.index(after: i)
                    guard i < s.endIndex else { break }
                    switch s[i] {
                    case "n": out += "\n"
                    case "t": out += "\t"
                    case "r": out += "\r"
                    case "\"": out += "\""
                    case "\\": out += "\\"
                    case "u", "U":
                        let len = s[i] == "u" ? 4 : 8
                        let start = s.index(after: i)
                        guard let end = s.index(start, offsetBy: len, limitedBy: s.endIndex),
                              let code = UInt32(s[start..<end], radix: 16), let sc = Unicode.Scalar(code)
                        else { throw TomlError(line: line, message: "bad \\u escape") }
                        out.unicodeScalars.append(sc)
                        i = s.index(before: end)
                    default: throw TomlError(line: line, message: "bad escape \\\(s[i])")
                    }
                } else {
                    out.append(ch)
                }
                i = s.index(after: i)
            }
            throw TomlError(line: line, message: "unclosed string")
        }
        if first == "'" {
            let body = s.dropFirst()
            guard let close = body.firstIndex(of: "'") else { throw TomlError(line: line, message: "unclosed string") }
            s = body[body.index(after: close)...]
            return .string(String(body[..<close]))
        }
        if s.hasPrefix("true") { s = s.dropFirst(4); return .bool(true) }
        if s.hasPrefix("false") { s = s.dropFirst(5); return .bool(false) }
        if first == "[" || first == "{" { throw TomlError(line: line, message: "arrays and inline tables are not used in config.toml") }
        let tok = s.prefix(while: { $0.isNumber || "+-._eE".contains($0) })
        let clean = tok.replacingOccurrences(of: "_", with: "")
        s = s.dropFirst(tok.count)
        if let i = Int(clean) { return .int(i) }
        if let d = Double(clean), !clean.isEmpty { return .double(d) }
        throw TomlError(line: line, message: "cannot read the value")
    }

    // MARK: editing

    /// Change one value in the text and keep everything else as written:
    /// comments, order and spacing. Adds the key or the table when missing.
    public static func setValue(_ text: String, section: String, key: String, value: TomlValue) -> String {
        var lines = text.components(separatedBy: "\n")
        func header(_ l: String) -> String? {
            let t = l.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("["), let close = t.firstIndex(of: "]") else { return nil }
            return t[t.index(after: t.startIndex)..<close].trimmingCharacters(in: .whitespaces)
        }
        var start = -1, end = lines.count
        for (i, l) in lines.enumerated() {
            guard let h = header(l) else { continue }
            if start >= 0 { end = i; break }
            if h == section { start = i }
        }
        let newVal = value.toml
        if start < 0 {
            while lines.last == "" { lines.removeLast() }
            lines += ["", "[\(section)]", "\(key) = \(newVal)", ""]
            return lines.joined(separator: "\n")
        }
        var lastKey = start
        for i in (start + 1)..<end {
            let l = lines[i]
            let indent = l.prefix(while: { $0 == " " || $0 == "\t" })
            var rest = l.dropFirst(indent.count)
            guard rest.first?.isLetter == true || rest.first?.isNumber == true || rest.first == "_" else { continue }
            lastKey = i
            guard rest.hasPrefix(key) else { continue }
            rest = rest.dropFirst(key.count)
            let eqPart = rest.prefix(while: { $0 == " " || $0 == "\t" || $0 == "=" })
            guard eqPart.contains("=") else { continue }
            let valuePart = rest.dropFirst(eqPart.count)
            let (oldVal, comment) = splitComment(String(valuePart))
            var line = "\(indent)\(key)\(eqPart)\(newVal)"
            if !comment.isEmpty {
                let col = indent.count + key.count + eqPart.count + oldVal.count
                line += String(repeating: " ", count: max(1, col - line.count)) + comment
            }
            lines[i] = line
            return lines.joined(separator: "\n")
        }
        lines.insert("\(key) = \(newVal)", at: lastKey + 1)
        return lines.joined(separator: "\n")
    }

    /// "value   # comment" -> ("value   ", "# comment"), never cutting a # inside a string.
    static func splitComment(_ s: String) -> (String, String) {
        var inStr: Character? = nil
        var escape = false
        for (i, ch) in s.enumerated() {
            if let q = inStr {
                if escape { escape = false } else if ch == "\\" && q == "\"" { escape = true } else if ch == q { inStr = nil }
            } else if ch == "\"" || ch == "'" {
                inStr = ch
            } else if ch == "#" {
                let idx = s.index(s.startIndex, offsetBy: i)
                return (String(s[..<idx]), String(s[idx...]))
            }
        }
        return (s, "")
    }
}
