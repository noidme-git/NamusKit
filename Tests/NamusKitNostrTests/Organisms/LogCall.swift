import Foundation

/// A log call in a kit's sources whose message is written in place, known by the longest piece of literal text in
/// its message, so a test can check that a log coverage test asserts it or that it's listed as undriven.
///
/// The sources are read as text. A call is `log.<level>(` or `log.write(`, on any name that ends in "log" or "Log",
/// or a kit's own `note(` or `reject(`, outside a comment; its message is each string literal among its arguments,
/// split where a value is interpolated and at line ends. A call whose message isn't written in place, such as a
/// helper passing its message on, has no literal and is skipped.
struct LogCall: CustomStringConvertible {
    /// The name of the source file the call is in.
    let file: String
    /// The longest piece of literal text in the call's message, without the spaces and punctuation at its ends.
    let fragment: String

    var description: String {
        "\(file): \(fragment)"
    }

    /// Every call in `kit`'s sources whose message has literal text.
    static func all(inKit kit: String) throws -> [LogCall] {
        let call = /(?:[lL]og\.(?:debug|info|notice|warning|error|write)|\bnote|\breject)\(/
        let folder = PublicTypes.root.appending(path: "Sources").appending(path: kit)
        var calls: [LogCall] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
        where path.hasSuffix(".swift") {
            let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
            let characters = Array(text)
            let file = URL(filePath: path).lastPathComponent
            for match in text.matches(of: call) {
                let lineStart = text[..<match.range.lowerBound].lastIndex(of: "\n").map(text.index(after:))
                let before = text[(lineStart ?? text.startIndex) ..< match.range.lowerBound]
                guard !before.contains("//"), !before.contains("func ") else { continue }
                let start = text.distance(from: text.startIndex, to: match.range.upperBound)
                for pieces in messages(in: characters, from: start) {
                    let fragment = pieces
                        .map { $0.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) }
                        .max { $0.count < $1.count } ?? ""
                    if !fragment.isEmpty {
                        calls.append(LogCall(file: file, fragment: fragment))
                    }
                }
            }
        }
        return calls
    }

    /// The text of `kit`'s `LogCoverageTests` files, at every level, one after another: what they assert.
    static func assertedText(ofKit kit: String) throws -> String {
        let folder = PublicTypes.root.appending(path: "Tests").appending(path: kit + "Tests")
        var text = ""
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
        where URL(filePath: path).lastPathComponent.hasPrefix("LogCoverageTests") && path.hasSuffix(".swift") {
            text += try String(contentsOf: folder.appending(path: path), encoding: .utf8) + "\n"
        }
        return text
    }

    /// The pieces of literal text of each string literal among the arguments of a call, whose opening parenthesis
    /// ends at `start`.
    private static func messages(in characters: [Character], from start: Int) -> [[String]] {
        var messages: [[String]] = []
        var depth = 1
        var index = start
        while depth > 0, index < characters.count {
            switch characters[index] {
            case "\"":
                let literal = literal(in: characters, at: index)
                messages.append(literal.pieces)
                index = literal.end
            case "(":
                depth += 1
                index += 1
            case ")":
                depth -= 1
                index += 1
            default:
                index += 1
            }
        }
        return messages
    }

    /// The pieces of literal text of the string literal that opens at `start`, split where a value is interpolated
    /// and at line ends, and the index just past its end.
    private static func literal(in characters: [Character], at start: Int) -> (pieces: [String], end: Int) {
        let quotes: [Character] = ["\"", "\"", "\""]
        let isMultiline = characters[start...].starts(with: quotes)
        var pieces = [""]
        var index = start + (isMultiline ? 3 : 1)
        while index < characters.count {
            if isMultiline ? characters[index...].starts(with: quotes) : characters[index] == "\"" {
                return (pieces, index + (isMultiline ? 3 : 1))
            }
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            switch (characters[index], next) {
            case ("\\", "("):
                index = interpolationEnd(in: characters, from: index + 2)
                pieces.append("")
            case ("\\", "\n"):
                index += 2
                pieces.append("")
            case ("\\", let escaped?):
                pieces[pieces.count - 1] += "\\\(escaped)"
                index += 2
            case ("\n", _):
                index += 1
                pieces.append("")
            case (let character, _):
                pieces[pieces.count - 1].append(character)
                index += 1
            }
        }
        return (pieces, index)
    }

    /// The index just past the parenthesis that closes an interpolation whose content starts at `start`, stepping
    /// over the string literals inside it.
    private static func interpolationEnd(in characters: [Character], from start: Int) -> Int {
        var depth = 1
        var index = start
        while depth > 0, index < characters.count {
            switch characters[index] {
            case "\"":
                index = literal(in: characters, at: index).end
            case "(":
                depth += 1
                index += 1
            case ")":
                depth -= 1
                index += 1
            default:
                index += 1
            }
        }
        return index
    }
}
