/// Reads the ISO 8601 durations definitions write: `PnD`, or `PT` with hours, minutes and seconds in that order, each
/// part at most once, such as `PT5M` or `PT1H30M`.
enum DurationText {
    /// The lengths of time content holds: from none to 9,999 days, the longest the text writes (`P9999D`).
    static let lengths = Duration.zero...Duration.seconds(9_999 * 86_400)

    /// The duration `text` writes, or nil when it isn't in the subset.
    static func duration(from text: String) -> Duration? {
        let bytes = Array(text.utf8)
        guard bytes.count >= 3, bytes[0] == UInt8(ascii: "P") else { return nil }
        if bytes[1] != UInt8(ascii: "T") {
            guard bytes.last == UInt8(ascii: "D"), let days = number(bytes[1..<(bytes.count - 1)], maximumDigits: 4)
            else {
                return nil
            }
            return .seconds(days * 86_400)
        }
        var index = 2
        var total = 0
        var lastUnit = 0
        let units: [UInt8: TimeUnit] = [
            UInt8(ascii: "H"): TimeUnit(order: 1, seconds: 3_600, digits: 4),
            UInt8(ascii: "M"): TimeUnit(order: 2, seconds: 60, digits: 4),
            UInt8(ascii: "S"): TimeUnit(order: 3, seconds: 1, digits: 6)
        ]
        while index < bytes.count {
            var end = index
            while end < bytes.count, ASCII.isDigit(bytes[end]) { end += 1 }
            guard end < bytes.count, let unit = units[bytes[end]], unit.order > lastUnit,
                  let count = number(bytes[index..<end], maximumDigits: unit.digits) else { return nil }
            total += count * unit.seconds
            lastUnit = unit.order
            index = end + 1
        }
        return lastUnit == 0 ? nil : .seconds(total)
    }

    /// A unit of a duration's time part: where it comes in the text, how long it is, and how many digits it takes.
    private struct TimeUnit {
        let order: Int
        let seconds: Int
        let digits: Int
    }

    private static func number(_ digits: ArraySlice<UInt8>, maximumDigits: Int) -> Int? {
        guard (1...maximumDigits).contains(digits.count), digits.allSatisfy(ASCII.isDigit) else { return nil }
        return digits.reduce(0) { $0 * 10 + Int($1 - 0x30) }
    }
}
