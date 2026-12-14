/// A diagnostic's stable code (spec 7.7): `N`, two digits for its group and two for its place in the group, with the
/// code's name.
///
/// A code always names the same rule: its number never moves and its name never changes. Two groups may give one
/// name to two rules, as `N0104` and `N1002` are both `fileTooLarge`, so the number is what identifies a code.
public struct DiagnosticCode: Hashable, Sendable, CustomStringConvertible {
    /// The group's two digits times 100, plus the place in the group: 1003 for `N1003`.
    public let number: Int
    /// The code's name in lower camel case, such as `forbiddenCharacter`.
    public let name: String

    /// The code as written, such as `N1003`.
    public var description: String {
        let digits = String(number)
        return "N" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }

    init(_ number: Int, _ name: String) {
        self.number = number
        self.name = name
    }
}

// MARK: - Source text, lexical (spec 4.14)

extension DiagnosticCode {
    /// N1001: the file is not UTF-8.
    public static let invalidEncoding = Self(1001, "invalidEncoding")
    /// N1002: the file is over 65,536 bytes.
    public static let fileTooLarge = Self(1002, "fileTooLarge")
    /// N1003: a control, bidi, separator or invisible character, or a carriage return without a line feed.
    public static let forbiddenCharacter = Self(1003, "forbiddenCharacter")
    /// N1004, a value check: a comment or a string that is not in Normalization Form C.
    public static let notNormalized = Self(1004, "notNormalized")
    /// N1005: a character outside ASCII, outside a string and a comment.
    public static let nonASCII = Self(1005, "nonASCII")
    /// N1006, a value check: a string's value breaks the text rule.
    public static let textRule = Self(1006, "textRule")
    /// N1007: no token starts with this character.
    public static let unknownCharacter = Self(1007, "unknownCharacter")
    /// N1008, a value check: a name over 48 characters.
    public static let nameTooLong = Self(1008, "nameTooLong")
    /// N1009: a leading zero, a point without digits on both sides, or `_` in a number.
    public static let badNumber = Self(1009, "badNumber")
    /// N1010: letters after a number that are not a unit of time.
    public static let unknownUnit = Self(1010, "unknownUnit")
    /// N1011: a string that does not close before its line, or the file, ends.
    public static let unterminatedString = Self(1011, "unterminatedString")
    /// N1012: an unknown escape, a bad `\u{…}`, or a raw tab in a string.
    public static let badEscape = Self(1012, "badEscape")
    /// N1013: a `{` in a string that does not start a path.
    public static let badInterpolation = Self(1013, "badInterpolation")
    /// N1014: the layout of a block string.
    public static let badBlockString = Self(1014, "badBlockString")
    /// N1015: a reserved word where a name is expected.
    public static let reservedWord = Self(1015, "reservedWord")
    /// N1016: a hard keyword where a name is expected.
    public static let keywordAsName = Self(1016, "keywordAsName")
    /// N1017: an operator the language does not have, such as `+=`.
    public static let unsupportedOperator = Self(1017, "unsupportedOperator")
    /// N1018: more than 64 brackets open at once.
    public static let nestingTooDeep = Self(1018, "nestingTooDeep")
    /// N1019: a `_` that touches a letter, a digit or another `_` in a name.
    public static let underscoreInName = Self(1019, "underscoreInName")
    /// N1020: an `@` that does not start a generated-code hash.
    public static let badHash = Self(1020, "badHash")
    /// N1021, a value check: a number beyond a ceiling of the lexical limits.
    public static let numberOutOfRange = Self(1021, "numberOutOfRange")
    /// N1022: a bracket still open at the end of the file.
    public static let unclosedBracket = Self(1022, "unclosedBracket")
    /// N1023: a closing bracket that nothing open matches.
    public static let unmatchedBracket = Self(1023, "unmatchedBracket")

    /// The codes of the source text this package defines, in number order.
    public static let sourceText: [DiagnosticCode] = [
        .invalidEncoding, .fileTooLarge, .forbiddenCharacter, .notNormalized, .nonASCII, .textRule, .unknownCharacter,
        .nameTooLong, .badNumber, .unknownUnit, .unterminatedString, .badEscape, .badInterpolation, .badBlockString,
        .reservedWord, .keywordAsName, .unsupportedOperator, .nestingTooDeep, .underscoreInName, .badHash,
        .numberOutOfRange, .unclosedBracket, .unmatchedBracket
    ]
}
