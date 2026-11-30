import Foundation

public enum JSONParseError: Error, Equatable {
    case unexpectedEnd
    case unexpectedByte(offset: Int)
    case invalidEscape(offset: Int)
    case invalidNumber(offset: Int)
    case tooDeep
    case trailingContent(offset: Int)
}

extension JSONValue {
    public static let maximumDepth = 256

    public static func parse(_ bytes: some Collection<UInt8>) throws -> JSONValue {
        var parser = JSONParser(bytes: Array(bytes))
        return try parser.parseDocument()
    }

    public static func parse(_ text: String) throws -> JSONValue {
        try parse(Array(text.utf8))
    }
}

private struct JSONParser {
    let bytes: [UInt8]
    var offset = 0
    var depth = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func parseDocument() throws -> JSONValue {
        let value = try parseValue()
        skipWhitespace()
        guard offset == bytes.count else { throw JSONParseError.trailingContent(offset: offset) }
        return value
    }

    private mutating func parseValue() throws -> JSONValue {
        skipWhitespace()
        guard let byte = peek() else { throw JSONParseError.unexpectedEnd }
        switch byte {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): return try parseLiteral("true", .bool(true))
        case UInt8(ascii: "f"): return try parseLiteral("false", .bool(false))
        case UInt8(ascii: "n"): return try parseLiteral("null", .null)
        default: return .number(try parseNumber())
        }
    }

    private mutating func parseObject() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        offset += 1
        var members: [JSONMember] = []
        skipWhitespace()
        if peek() == UInt8(ascii: "}") {
            offset += 1
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard peek() == UInt8(ascii: "\"") else { throw unexpected() }
            let key = try parseString()
            skipWhitespace()
            try expect(UInt8(ascii: ":"))
            members.append(JSONMember(key, try parseValue()))
            skipWhitespace()
            if try closes(UInt8(ascii: "}")) { return .object(members) }
        }
    }

    private mutating func parseArray() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        offset += 1
        var elements: [JSONValue] = []
        skipWhitespace()
        if peek() == UInt8(ascii: "]") {
            offset += 1
            return .array(elements)
        }
        while true {
            elements.append(try parseValue())
            skipWhitespace()
            if try closes(UInt8(ascii: "]")) { return .array(elements) }
        }
    }

    private mutating func enterContainer() throws {
        depth += 1
        guard depth <= JSONValue.maximumDepth else { throw JSONParseError.tooDeep }
    }

    /// Consumes `,` (returns false) or the closing byte (returns true).
    private mutating func closes(_ closing: UInt8) throws -> Bool {
        guard let byte = peek() else { throw JSONParseError.unexpectedEnd }
        offset += 1
        if byte == closing { return true }
        if byte == UInt8(ascii: ",") { return false }
        offset -= 1
        throw unexpected()
    }

    private mutating func parseLiteral(_ word: String, _ value: JSONValue) throws -> JSONValue {
        let expected = Array(word.utf8)
        guard bytes.count - offset >= expected.count,
            Array(bytes[offset..<offset + expected.count]) == expected
        else { throw unexpected() }
        offset += expected.count
        return value
    }

    private mutating func parseNumber() throws -> String {
        let start = offset
        if peek() == UInt8(ascii: "-") { offset += 1 }
        if peek() == UInt8(ascii: "0") {
            offset += 1
        } else {
            guard consumeDigits() > 0 else { throw JSONParseError.invalidNumber(offset: start) }
        }
        if peek() == UInt8(ascii: ".") {
            offset += 1
            guard consumeDigits() > 0 else { throw JSONParseError.invalidNumber(offset: start) }
        }
        if peek() == UInt8(ascii: "e") || peek() == UInt8(ascii: "E") {
            offset += 1
            if peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-") { offset += 1 }
            guard consumeDigits() > 0 else { throw JSONParseError.invalidNumber(offset: start) }
        }
        return String(decoding: bytes[start..<offset], as: UTF8.self)
    }

    private mutating func consumeDigits() -> Int {
        let start = offset
        while let byte = peek(), byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") {
            offset += 1
        }
        return offset - start
    }

    private mutating func parseString() throws -> String {
        offset += 1
        var scalars = String.UnicodeScalarView()
        var runStart = offset
        while true {
            guard let byte = peek() else { throw JSONParseError.unexpectedEnd }
            if byte == UInt8(ascii: "\"") {
                try appendRun(from: runStart, to: &scalars)
                offset += 1
                return String(scalars)
            }
            guard byte >= 0x20 else { throw unexpected() }
            if byte == UInt8(ascii: "\\") {
                try appendRun(from: runStart, to: &scalars)
                scalars.append(try parseEscape())
                runStart = offset
            } else {
                offset += 1
            }
        }
    }

    private func appendRun(from start: Int, to scalars: inout String.UnicodeScalarView) throws {
        guard start < offset else { return }
        guard let run = String(bytes: bytes[start..<offset], encoding: .utf8) else {
            throw JSONParseError.unexpectedByte(offset: start)
        }
        scalars.append(contentsOf: run.unicodeScalars)
    }

    private mutating func parseEscape() throws -> Unicode.Scalar {
        let escapeOffset = offset
        offset += 1
        guard let byte = peek() else { throw JSONParseError.unexpectedEnd }
        offset += 1
        switch byte {
        case UInt8(ascii: "\""): return "\""
        case UInt8(ascii: "\\"): return "\\"
        case UInt8(ascii: "/"): return "/"
        case UInt8(ascii: "b"): return "\u{08}"
        case UInt8(ascii: "f"): return "\u{0C}"
        case UInt8(ascii: "n"): return "\n"
        case UInt8(ascii: "r"): return "\r"
        case UInt8(ascii: "t"): return "\t"
        case UInt8(ascii: "u"): return try parseUnicodeEscape(escapeOffset: escapeOffset)
        default: throw JSONParseError.invalidEscape(offset: escapeOffset)
        }
    }

    private mutating func parseUnicodeEscape(escapeOffset: Int) throws -> Unicode.Scalar {
        let high = try parseHex4(escapeOffset: escapeOffset)
        if (0xD800...0xDBFF).contains(high) {
            guard peek() == UInt8(ascii: "\\"), peek(at: 1) == UInt8(ascii: "u") else {
                throw JSONParseError.invalidEscape(offset: escapeOffset)
            }
            offset += 2
            let low = try parseHex4(escapeOffset: escapeOffset)
            guard (0xDC00...0xDFFF).contains(low) else {
                throw JSONParseError.invalidEscape(offset: escapeOffset)
            }
            let combined = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
            guard let scalar = Unicode.Scalar(combined) else {
                throw JSONParseError.invalidEscape(offset: escapeOffset)
            }
            return scalar
        }
        guard let scalar = Unicode.Scalar(high) else {
            throw JSONParseError.invalidEscape(offset: escapeOffset)
        }
        return scalar
    }

    private mutating func parseHex4(escapeOffset: Int) throws -> UInt32 {
        guard bytes.count - offset >= 4 else { throw JSONParseError.unexpectedEnd }
        let text = String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
        guard let value = UInt32(text, radix: 16), text.allSatisfy(\.isHexDigit) else {
            throw JSONParseError.invalidEscape(offset: escapeOffset)
        }
        offset += 4
        return value
    }

    private mutating func expect(_ byte: UInt8) throws {
        guard peek() == byte else { throw unexpected() }
        offset += 1
    }

    private mutating func skipWhitespace() {
        while let byte = peek(),
            byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
        {
            offset += 1
        }
    }

    private func peek(at distance: Int = 0) -> UInt8? {
        let index = offset + distance
        return index < bytes.count ? bytes[index] : nil
    }

    private func unexpected() -> JSONParseError {
        offset < bytes.count ? .unexpectedByte(offset: offset) : .unexpectedEnd
    }
}
