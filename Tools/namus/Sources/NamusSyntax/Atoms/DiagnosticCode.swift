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

    package init(_ number: Int, _ name: String) {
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

// MARK: - Syntax (spec 5.12)

extension DiagnosticCode {
    /// N1030: the parser cannot accept this token here.
    public static let unexpectedToken = Self(1030, "unexpectedToken")
    /// N1031: a line starts with a binary operator, `?`, `:` or `.`.
    public static let lineStart = Self(1031, "lineStart")
    /// N1032: `else`, `catch`, `finally` or `{` starts a line.
    public static let keywordOnNewLine = Self(1032, "keywordOnNewLine")
    /// N1033: a comparison chained to another, such as `a < b < c`.
    public static let chainedComparison = Self(1033, "chainedComparison")
    /// N1034: two prefix operators, such as `!!x`.
    public static let doublePrefix = Self(1034, "doublePrefix")
    /// N1035: a comment where the formatter cannot keep it.
    public static let misplacedComment = Self(1035, "misplacedComment")
    /// N1036: two members, statements, fields or cases on one line.
    public static let missingLineBreak = Self(1036, "missingLineBreak")
    /// N1037: a lambda with one parameter, in parentheses.
    public static let parenthesizedLambda = Self(1037, "parenthesizedLambda")
    /// N1038: a modifier that follows no component call.
    public static let strayModifier = Self(1038, "strayModifier")
    /// N1039: an effect call inside an expression, or a token after one.
    public static let effectNotAlone = Self(1039, "effectNotAlone")
    /// N1040: a match arm with no statement.
    public static let emptyArm = Self(1040, "emptyArm")
    /// N1041: `>=` where a type closes its arguments.
    public static let typeClose = Self(1041, "typeClose")
    /// N1042: an assignment to something that is not a name or names joined by `.`.
    public static let assignmentTarget = Self(1042, "assignmentTarget")
    /// N1043: a component call with neither arguments nor a block.
    public static let missingArguments = Self(1043, "missingArguments")
    /// N1044: a statement that is a value and not a call.
    public static let valueStatement = Self(1044, "valueStatement")
    /// N1049: a match arm's statements in braces.
    public static let bracedArm = Self(1049, "bracedArm")
    /// N1051: a root view in a `body { }` block; a root view is written bare.
    public static let bodyBlock = Self(1051, "bodyBlock")
    /// N1052: a built-in effect where a view goes, such as `navigate.back()`; an effect runs from an event.
    public static let effectInView = Self(1052, "effectInView")

    /// The codes of syntax errors the parser finds (5.12, and N1035 of 6.8), in number order. The structure checks
    /// (N1045 to N1048, and N1053) are a compiler's, after parsing.
    public static let syntax: [DiagnosticCode] = [
        .unexpectedToken, .lineStart, .keywordOnNewLine, .chainedComparison, .doublePrefix, .misplacedComment,
        .missingLineBreak, .parenthesizedLambda, .strayModifier, .effectNotAlone, .emptyArm, .typeClose,
        .assignmentTarget, .missingArguments, .valueStatement, .bracedArm, .bodyBlock, .effectInView
    ]
}
