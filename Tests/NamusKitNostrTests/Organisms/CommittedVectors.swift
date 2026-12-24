import Foundation

/// The cases of an area of the relay vectors as they're committed, at `relay-vectors/<area>.json`, read as the relay's
/// own tests read them: so a test can hold a stand-in to the facts the vectors record, as a relay's tests hold the
/// relay to them.
enum CommittedVectors {
    /// One line of an area's file: its name, what goes in, and what's expected.
    struct Case<Input: Decodable & Sendable, Expect: Decodable & Sendable>: Decodable, Sendable {
        let name: String
        let input: Input
        let expect: Expect
    }

    /// Every case of `area`, in the order of the file's lines.
    static func cases<Input, Expect>(
        of area: String,
        as _: Case<Input, Expect>.Type = Case<Input, Expect>.self
    ) throws -> [Case<Input, Expect>] {
        let file = PublicTypes.root.appending(path: "relay-vectors").appending(path: "\(area).json")
        let decoder = JSONDecoder()
        return try Data(contentsOf: file).split(separator: UInt8(ascii: "\n")).map { line in
            try decoder.decode(Case<Input, Expect>.self, from: Data(line))
        }
    }
}
