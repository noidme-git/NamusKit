import Foundation
import NamusKitWire

/// Writes JSON for people to read and diff: two-space indents, one member or element a line, keys in the order of
/// their UTF-16 code units as canonical JSON sorts them, and a final line feed. The same value always gives the same
/// bytes, so a generated file changes only when what it says does.
enum JSONText {
    /// The text of `value`.
    static func pretty(_ value: JSONValue) -> Data {
        var output = ""
        write(value, indent: "", to: &output)
        output += "\n"
        return Data(output.utf8)
    }

    private static func write(_ value: JSONValue, indent: String, to output: inout String) {
        switch value {
        case .null: output += "null"
        case .bool(let flag): output += flag ? "true" : "false"
        case .number(let number): output += text(of: number)
        case .string(let string): output += quoted(string)
        case .array(let elements):
            guard !elements.isEmpty else {
                output += "[]"
                return
            }
            if elements.allSatisfy(isScalar), elements.count <= 16 {
                output += "[" + elements.map { element in
                    var line = ""
                    write(element, indent: indent, to: &line)
                    return line
                }.joined(separator: ", ") + "]"
                return
            }
            let inner = indent + "  "
            output += "[\n"
            for (index, element) in elements.enumerated() {
                output += inner
                write(element, indent: inner, to: &output)
                output += index == elements.count - 1 ? "\n" : ",\n"
            }
            output += indent + "]"
        case .object(let members):
            guard !members.isEmpty else {
                output += "{}"
                return
            }
            let inner = indent + "  "
            let keys = members.keys.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            output += "{\n"
            for (index, key) in keys.enumerated() {
                output += inner + quoted(key) + ": "
                write(members[key] ?? .null, indent: inner, to: &output)
                output += index == keys.count - 1 ? "\n" : ",\n"
            }
            output += indent + "}"
        }
    }

    private static func isScalar(_ value: JSONValue) -> Bool {
        switch value {
        case .array, .object: false
        default: true
        }
    }

    /// A number as JSON writes it: a whole number without a fraction, any other as Swift's shortest round trip.
    private static func text(of number: Double) -> String {
        if number.magnitude < 0x1p53, let integer = Int(exactly: number) { return String(integer) }
        return String(describing: number)
    }

    /// A string in quotes, escaping only what JSON requires.
    static func quoted(_ string: String) -> String {
        var output = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            default:
                if scalar.value < 0x20 {
                    output += "\\u" + String(repeating: "0", count: 4 - String(scalar.value, radix: 16).count)
                        + String(scalar.value, radix: 16)
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        return output + "\""
    }
}
