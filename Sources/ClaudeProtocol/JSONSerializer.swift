extension JSONValue {
    /// One line with no spaces, for socket messages.
    public func compactText() -> String {
        var output = ""
        write(to: &output, indent: nil, level: 0)
        return output
    }

    /// Same layout as JavaScript `JSON.stringify(value, null, 2)`, which is how Claude Code
    /// writes its settings files.
    public func prettyText() -> String {
        var output = ""
        write(to: &output, indent: "  ", level: 0)
        return output
    }

    private func write(to output: inout String, indent: String?, level: Int) {
        switch self {
        case .null: output += "null"
        case .bool(let value): output += value ? "true" : "false"
        case .number(let lexeme): output += lexeme
        case .string(let value): JSONValue.writeString(value, to: &output)
        case .array(let elements):
            writeContainer(
                elements, open: "[", close: "]", indent: indent, level: level, to: &output
            ) { element, output in
                element.write(to: &output, indent: indent, level: level + 1)
            }
        case .object(let members):
            writeContainer(
                members, open: "{", close: "}", indent: indent, level: level, to: &output
            ) { member, output in
                JSONValue.writeString(member.key, to: &output)
                output += indent == nil ? ":" : ": "
                member.value.write(to: &output, indent: indent, level: level + 1)
            }
        }
    }

    private func writeContainer<Element>(
        _ elements: [Element],
        open: String,
        close: String,
        indent: String?,
        level: Int,
        to output: inout String,
        writeElement: (Element, inout String) -> Void
    ) {
        output += open
        guard !elements.isEmpty else {
            output += close
            return
        }
        let innerPrefix = indent.map { "\n" + String(repeating: $0, count: level + 1) } ?? ""
        for (index, element) in elements.enumerated() {
            if index > 0 { output += "," }
            output += innerPrefix
            writeElement(element, &output)
        }
        output += indent.map { "\n" + String(repeating: $0, count: level) } ?? ""
        output += close
    }

    private static func writeString(_ value: String, to output: inout String) {
        output += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\u{08}": output += "\\b"
            case "\u{0C}": output += "\\f"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            case _ where scalar.value < 0x20:
                let hex = String(scalar.value, radix: 16)
                output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: output.unicodeScalars.append(scalar)
            }
        }
        output += "\""
    }
}
