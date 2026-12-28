import Foundation

/// A small JSON tree that keeps key order and reports exact error positions.
/// Foundation's decoder does neither, and both matter for a file people and AIs edit by hand.
public indirect enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([Member])

    public struct Member: Equatable, Sendable {
        public var key: String
        public var value: JSONValue
        public init(_ key: String, _ value: JSONValue) { self.key = key; self.value = value }
    }

    public subscript(key: String) -> JSONValue? {
        guard case .object(let members) = self else { return nil }
        return members.first { $0.key == key }?.value
    }

    public var typeName: String {
        switch self {
        case .null: "null"
        case .bool: "true or false"
        case .number: "a number"
        case .string: "text"
        case .array: "a list"
        case .object: "an object"
        }
    }

    /// Builds an object, leaving out nil members.
    public static func fields(_ pairs: [(String, JSONValue?)]) -> JSONValue {
        .object(pairs.compactMap { key, value in value.map { Member(key, $0) } })
    }
}

public struct JSONSyntaxError: Error, Equatable, Sendable {
    public var message: String
    public var line: Int
    public var column: Int
}

// MARK: - Writing

extension JSONValue {
    public func serialized() -> String { render(indent: 0) + "\n" }

    private func render(indent: Int) -> String {
        let pad = String(repeating: "  ", count: indent + 1)
        let close = String(repeating: "  ", count: indent)
        switch self {
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .number(let value):
            return value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
        case .string(let value): return Self.quote(value)
        case .array(let items):
            if items.isEmpty { return "[]" }
            let simple = items.allSatisfy { if case .object = $0 { false } else if case .array = $0 { false } else { true } }
            if simple { return "[" + items.map { $0.render(indent: 0) }.joined(separator: ", ") + "]" }
            return "[\n" + items.map { pad + $0.render(indent: indent + 1) }.joined(separator: ",\n") + "\n\(close)]"
        case .object(let members):
            if members.isEmpty { return "{}" }
            return "{\n" + members.map { "\(pad)\(Self.quote($0.key)): \($0.value.render(indent: indent + 1))" }
                .joined(separator: ",\n") + "\n\(close)}"
        }
    }

    static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}

// MARK: - Reading

extension JSONValue {
    public static func parse(_ text: String) throws -> JSONValue {
        var parser = Parser(text)
        return try parser.document()
    }

    private struct Parser {
        let scalars: [Unicode.Scalar]
        var index = 0
        var depth = 0

        init(_ text: String) {
            scalars = Array(text.unicodeScalars)
            if scalars.first == "\u{FEFF}" { index = 1 }
        }

        func fail(_ message: String, at position: Int? = nil) -> JSONSyntaxError {
            let end = min(position ?? index, scalars.count)
            var line = 1, column = 1
            for scalar in scalars[0..<end] {
                if scalar == "\n" { line += 1; column = 1 } else { column += 1 }
            }
            return JSONSyntaxError(message: message, line: line, column: column)
        }

        mutating func skipSpace() {
            while index < scalars.count, " \n\r\t".unicodeScalars.contains(scalars[index]) { index += 1 }
        }

        var peek: Unicode.Scalar? { index < scalars.count ? scalars[index] : nil }

        mutating func document() throws -> JSONValue {
            let result = try value()
            skipSpace()
            guard index == scalars.count else { throw fail("Unexpected text after the end of the document") }
            return result
        }

        mutating func value() throws -> JSONValue {
            skipSpace()
            guard let next = peek else { throw fail("The file ends too early") }
            switch next {
            case "{": return try nested { try $0.object() }
            case "[": return try nested { try $0.array() }
            case "\"": return .string(try string())
            case "t": try word("true"); return .bool(true)
            case "f": try word("false"); return .bool(false)
            case "n": try word("null"); return .null
            case "-", "0"..."9": return try number()
            case "/": throw fail("Comments are not allowed in JSON")
            default: throw fail("Unexpected character “\(next)”")
            }
        }

        mutating func nested(_ body: (inout Parser) throws -> JSONValue) throws -> JSONValue {
            depth += 1
            defer { depth -= 1 }
            guard depth <= 64 else { throw fail("Nested too deeply") }
            return try body(&self)
        }

        mutating func word(_ expected: String) throws {
            let start = index
            for scalar in expected.unicodeScalars {
                guard peek == scalar else { throw fail("Expected \(expected)", at: start) }
                index += 1
            }
        }

        mutating func object() throws -> JSONValue {
            index += 1
            var members: [Member] = [], names: Set<String> = []
            skipSpace()
            if peek == "}" { index += 1; return .object([]) }
            while true {
                skipSpace()
                let start = index
                guard peek == "\"" else {
                    throw fail(peek == "}" ? "Remove the comma before “}”" : "Expected a name in double quotes")
                }
                let key = try string()
                guard names.insert(key).inserted else { throw fail("“\(key)” appears twice here", at: start) }
                skipSpace()
                guard peek == ":" else { throw fail("Expected “:” after “\(key)”") }
                index += 1
                members.append(Member(key, try value()))
                skipSpace()
                if peek == "," { index += 1; continue }
                if peek == "}" { index += 1; return .object(members) }
                throw fail(peek == nil ? "The file ends before “}”" : "Expected “,” or “}”")
            }
        }

        mutating func array() throws -> JSONValue {
            index += 1
            var items: [JSONValue] = []
            skipSpace()
            if peek == "]" { index += 1; return .array([]) }
            while true {
                skipSpace()
                if peek == "]" { throw fail("Remove the comma before “]”") }
                items.append(try value())
                skipSpace()
                if peek == "," { index += 1; continue }
                if peek == "]" { index += 1; return .array(items) }
                throw fail(peek == nil ? "The file ends before “]”" : "Expected “,” or “]”")
            }
        }

        mutating func number() throws -> JSONValue {
            let start = index
            while let next = peek, "+-.eE0123456789".unicodeScalars.contains(next) { index += 1 }
            var text = ""
            text.unicodeScalars.append(contentsOf: scalars[start..<index])
            guard text.wholeMatch(of: /-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/) != nil,
                  let value = Double(text), value.isFinite
            else { throw fail("“\(text)” is not a valid number", at: start) }
            return .number(value)
        }

        mutating func string() throws -> String {
            let start = index
            index += 1
            var out = String.UnicodeScalarView()
            while let next = peek {
                index += 1
                switch next {
                case "\"": return String(out)
                case "\\":
                    guard let escape = peek else { break }
                    index += 1
                    switch escape {
                    case "\"", "\\", "/": out.append(escape)
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    case "b": out.append("\u{08}")
                    case "f": out.append("\u{0C}")
                    case "u":
                        var code = try hex4()
                        if (0xD800..<0xDC00).contains(code) {
                            guard peek == "\\" else { throw fail("Incomplete character code") }
                            index += 1
                            guard peek == "u" else { throw fail("Incomplete character code") }
                            index += 1
                            let low = try hex4()
                            guard (0xDC00..<0xE000).contains(low) else { throw fail("Incomplete character code") }
                            code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
                        }
                        guard let scalar = Unicode.Scalar(code) else { throw fail("Invalid character code") }
                        out.append(scalar)
                    default: throw fail("Unknown escape “\\\(escape)”. Write a backslash as “\\\\”", at: index - 2)
                    }
                case _ where next.value < 0x20:
                    throw fail("Text is missing its closing quote, or contains a line break. Write line breaks as \\n", at: start)
                default: out.append(next)
                }
            }
            throw fail("Text is missing its closing quote", at: start)
        }

        mutating func hex4() throws -> UInt32 {
            guard index + 4 <= scalars.count else { throw fail("Incomplete character code") }
            var text = ""
            text.unicodeScalars.append(contentsOf: scalars[index..<index + 4])
            guard text.allSatisfy(\.isHexDigit), let code = UInt32(text, radix: 16) else { throw fail("Invalid character code") }
            index += 4
            return code
        }
    }
}
