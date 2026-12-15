/// A placeholder of a format string or of a translation (spec 8.7.3): `%`, then a position or nothing, then a kind.
/// A position is a decimal number from 1, with no leading zero, followed by `$`.
struct Placeholder: Hashable, Sendable {
    /// What a placeholder stands for.
    enum Kind: String, Hashable, Sendable {
        /// `lld`: an integer.
        case integer = "lld"
        /// `@`: any other value.
        case object = "@"
    }

    /// Its position, from 1: as written, or its place among the placeholders when written without one.
    let position: Int
    /// Its kind.
    let kind: Kind

    /// The placeholders of `format`, read from its start, where `%%` is a literal `%`; nil when a `%` starts no
    /// placeholder, or when some placeholders have a position and some don't.
    static func read(_ format: String) -> [Placeholder]? {
        var scalars = format.unicodeScalars[...]
        var found: [(position: Int?, kind: Kind)] = []
        while let percent = scalars.firstIndex(of: "%") {
            scalars = scalars[scalars.index(after: percent)...]
            if scalars.first == "%" {
                scalars = scalars.dropFirst()
                continue
            }
            let digits = scalars.prefix { ("0"..."9").contains($0) }
            var position: Int?
            if !digits.isEmpty {
                guard digits.first != "0", scalars.dropFirst(digits.count).first == "$",
                      let number = Int(String(String.UnicodeScalarView(digits))) else { return nil }
                position = number
                scalars = scalars.dropFirst(digits.count + 1)
            }
            if scalars.starts(with: "lld".unicodeScalars) {
                found.append((position, .integer))
                scalars = scalars.dropFirst(3)
            } else if scalars.first == "@" {
                found.append((position, .object))
                scalars = scalars.dropFirst()
            } else {
                return nil
            }
        }
        let positioned = found.filter { $0.position != nil }.count
        guard positioned == 0 || positioned == found.count else { return nil }
        return found.enumerated().map { index, placeholder in
            Placeholder(position: placeholder.position ?? index + 1, kind: placeholder.kind)
        }
    }
}
