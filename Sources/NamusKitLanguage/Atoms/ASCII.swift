/// Byte tests for the ASCII grammars of names, keys and paths. Every name in the language is ASCII, so checking bytes
/// is exact: no Unicode letter can pass for a Latin one.
enum ASCII {
    static func isLowercase(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte) }
    static func isUppercase(_ byte: UInt8) -> Bool { (0x41...0x5A).contains(byte) }
    static func isLetter(_ byte: UInt8) -> Bool { isLowercase(byte) || isUppercase(byte) }
    static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
    static func isLetterOrDigit(_ byte: UInt8) -> Bool { isLetter(byte) || isDigit(byte) }

    /// Whether `bytes` is lower camel case: a lowercase letter, then letters and digits, `1...maximum` bytes long.
    static func isLowerCamelCase(_ bytes: some Collection<UInt8>, maximum: Int) -> Bool {
        guard let first = bytes.first, bytes.count <= maximum, isLowercase(first) else { return false }
        return bytes.dropFirst().allSatisfy(isLetterOrDigit)
    }

    /// Whether `bytes` is upper camel case: an uppercase letter, then letters and digits, `1...maximum` bytes long.
    static func isUpperCamelCase(_ bytes: some Collection<UInt8>, maximum: Int) -> Bool {
        guard let first = bytes.first, bytes.count <= maximum, isUppercase(first) else { return false }
        return bytes.dropFirst().allSatisfy(isLetterOrDigit)
    }

    /// The parts of `text` between dots, as byte slices, keeping empty parts so `a..b` and `.a` fail their checks.
    static func dotSeparatedParts(_ text: some StringProtocol) -> [ArraySlice<UInt8>] {
        Array(text.utf8).split(separator: 0x2E, omittingEmptySubsequences: false)
    }
}
