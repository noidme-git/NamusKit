/// Reads a number run (spec 4.11.10): from a digit, or a `.` that a digit follows, the longest run of letters,
/// digits, `_` and `.`, which ends before a `.` that another `.` follows. A run is an integer, a decimal or a duration
/// literal, or else the error the table of 4.11.10 gives.
enum NumberRunReading {
    /// What reading a run gives.
    enum Outcome: Equatable {
        /// A literal that ends just before `end`. `ceiling` says, when the literal is beyond a ceiling of the lexical
        /// limits, which one: a value check (N1021), not a lexical error.
        case literal(Token.Kind, end: Int, ceiling: String?)
        /// A run that is no literal: its code, its span, and the fix.
        case problem(DiagnosticCode, range: Range<Int>, message: String)
    }

    /// The largest integer literal, 2^53: the IR writes integers as JSON numbers, which carry them exactly up to it.
    static let largestInteger: UInt64 = 9_007_199_254_740_992
    /// The most digits of a decimal literal, and the most after its point: the bounds of the IR's `decimal`.
    static let decimalDigits = (total: 18, afterPoint: 8)
    /// The most seconds of a duration literal: 9,999 hours, 59 minutes and 59 seconds.
    static let longestDuration = 35_999_999

    /// Reads the run that starts at `start`, which is a digit, or a `.` that a digit follows.
    static func read(in bytes: [UInt8], at start: Int) -> Outcome {
        var end = start
        while end < bytes.count {
            let byte = bytes[end]
            if ASCII.isWordByte(byte) {
                end += 1
            } else if byte == ASCII.dot, !(end + 1 < bytes.count && bytes[end + 1] == ASCII.dot) {
                end += 1
            } else {
                break
            }
        }
        let run = Array(bytes[start..<end])
        if let kind = literalKind(of: run) {
            return .literal(kind, end: end, ceiling: ceiling(of: run, kind: kind))
        }
        return problem(in: run, at: start)
    }

    /// The literal the whole run is, or nil when it is none.
    private static func literalKind(of run: [UInt8]) -> Token.Kind? {
        let whole = run.prefix(while: ASCII.isDigit).count
        guard whole > 0, run[0] != ASCII.zero || whole == 1 else { return nil }
        if whole == run.count { return .integerLiteral }
        let rest = run[whole...]
        if rest.first == ASCII.dot, rest.count > 1, rest.dropFirst().allSatisfy(ASCII.isDigit) {
            return .decimalLiteral
        }
        if rest.count == 1, let unit = rest.first, Self.secondsPerUnit[unit] != nil { return .durationLiteral }
        return nil
    }

    /// Seconds in one of each unit a duration may end with.
    private static let secondsPerUnit: [UInt8: Int] = [
        UInt8(ascii: "s"): 1, UInt8(ascii: "m"): 60, UInt8(ascii: "h"): 3_600
    ]

    /// Which ceiling of the lexical limits (4.13) the literal is beyond, or nil when it is within them all.
    private static func ceiling(of run: [UInt8], kind: Token.Kind) -> String? {
        switch kind {
        case .integerLiteral:
            guard isAbove(run, largestInteger) else { return nil }
            return "The integer is above 9,007,199,254,740,992 (2^53), the largest the IR carries exactly."
        case .decimalLiteral:
            let point = run.firstIndex(of: ASCII.dot) ?? run.count
            let afterPoint = run.count - point - 1
            guard run.count - 1 > decimalDigits.total || afterPoint > decimalDigits.afterPoint else { return nil }
            return "A decimal literal has at most 18 digits, at most 8 of them after the point."
        case .durationLiteral:
            let count = run.dropLast()
            let unit = UInt64(secondsPerUnit[run[run.count - 1]] ?? 1)
            guard count.count > 8 || (number(Array(count)) ?? .max) * unit > UInt64(longestDuration) else { return nil }
            return "A duration is at most 35,999,999 seconds: 9,999 hours, 59 minutes and 59 seconds."
        default:
            return nil
        }
    }

    /// Whether the decimal digits are a number above `limit`.
    private static func isAbove(_ digits: [UInt8], _ limit: UInt64) -> Bool {
        guard digits.count <= String(limit).count else { return true }
        return (number(digits) ?? .max) > limit
    }

    /// The value of at most 19 decimal digits.
    private static func number(_ digits: [UInt8]) -> UInt64? {
        guard digits.count <= 19 else { return nil }
        return digits.reduce(UInt64(0)) { $0 * 10 + UInt64($1 - ASCII.zero) }
    }

    /// The error of a run that is no literal: the first row of 4.11.10's table that it matches.
    private static func problem(in run: [UInt8], at start: Int) -> Outcome {
        let written = String(decoding: run, as: UTF8.self)
        let range = start..<start + run.count
        if run[0] == ASCII.dot {
            return .problem(.badNumber, range: range, message: "`\(written)` is not a number: a decimal point has "
                + "digits on both sides. Write a 0 before the point, as in `0.5`.")
        }
        if run[0] == ASCII.zero, run.count > 1, ASCII.isDigit(run[1]) {
            return .problem(.badNumber, range: range, message: "`\(written)` is not a number: a number has no "
                + "leading zero.")
        }
        if run.contains(ASCII.underscore) {
            return .problem(.badNumber, range: range, message: "`\(written)` is not a number: a number has no `_`. "
                + "Write the digits together, as in `1000`.")
        }
        let points = run.indices.filter { run[$0] == ASCII.dot }
        if points.count > 1 || points.contains(where: { $0 + 1 >= run.count || !ASCII.isDigit(run[$0 + 1]) }) {
            return .problem(.badNumber, range: range, message: "`\(written)` is not a number: a number has at most "
                + "one decimal point, with digits on both sides, as in `1.0`.")
        }
        guard let letter = run.firstIndex(where: ASCII.isLetter) else {
            return .problem(.badNumber, range: range, message: "`\(written)` is not a number.")
        }
        let unit = String(decoding: run[letter...], as: UTF8.self)
        return .problem(.unknownUnit, range: start + letter..<range.upperBound, message: "`\(unit)` is not a unit "
            + "of time. After a whole number write `s`, `m` or `h`; there are no exponents and no hexadecimal numbers.")
    }
}
