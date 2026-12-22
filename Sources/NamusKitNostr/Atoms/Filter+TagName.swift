extension Filter {
    /// A tag name a filter can match on: one letter, a–z or A–Z, the only tag names a `REQ` can carry (NIP-01), such
    /// as `"p"` for the keys an event tags.
    ///
    /// Write it as a literal letter, as in `Filter(tags: ["p": [key]])`; any other literal stops the app, as a mistake
    /// in its code. A name that comes from elsewhere goes through ``init(_:)``, which returns `nil` for any other
    /// character.
    public struct TagName: Sendable, Hashable, ExpressibleByUnicodeScalarLiteral {
        /// The letter.
        public let letter: Character

        /// A tag name from `letter`, or `nil` when it isn't a letter from a to z or A to Z.
        public init?(_ letter: Character) {
            guard letter.isASCII, letter.isLetter else { return nil }
            self.letter = letter
        }

        /// A tag name from a literal letter, a–z or A–Z; any other literal stops the app.
        public init(unicodeScalarLiteral letter: Unicode.Scalar) {
            guard let name = Self(Character(letter)) else {
                preconditionFailure("A filter's tag name is one letter, a to z or A to Z, not \"\(letter)\".")
            }
            self = name
        }
    }
}
