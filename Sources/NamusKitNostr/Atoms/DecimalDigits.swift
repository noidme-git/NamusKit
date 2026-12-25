/// The whole numbers tags carry as text, such as an expiration time (NIP-40) or a committed target (NIP-13): decimal
/// digits alone, with no sign, space, point or exponent, as the kit writes them and relays read them.
///
/// Swift's `Int(_:)` also reads a leading `+` or `-`, which would credit or date a tag that a relay reads otherwise.
enum DecimalDigits {
    /// The whole number `text` spells in decimal digits alone, or nil when it's empty, holds anything else, or is too
    /// large for an `Int`.
    static func decode(_ text: some StringProtocol) -> Int? {
        let digits = text.utf8
        guard !digits.isEmpty, digits.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        return Int(text)
    }
}
