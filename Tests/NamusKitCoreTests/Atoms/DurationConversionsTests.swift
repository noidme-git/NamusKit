import Testing
@testable import NamusKitCore

/// A duration as the plain numbers system APIs and binary formats count time in.
struct DurationConversionsTests {
    @Test func aDurationIsItsSecondsWithTheirFraction() {
        #expect(Duration.seconds(90).timeInterval == 90)
        #expect(Duration.milliseconds(1_500).timeInterval == 1.5)
        #expect(Duration.seconds(-2).timeInterval == -2)
    }

    /// `TimeInterval` counts whole seconds exactly up to 2^53 of them, so a whole number of seconds converts to just
    /// that: rounding the duration's attoseconds as one number would leave about one in ten a little off, 2,363 among
    /// them.
    @Test(arguments: [2_363, 2_365, 86_400, 2_592_000, 31_536_000, -2_363, 1 << 53] as [Int64])
    func aWholeNumberOfSecondsIsExact(seconds: Int64) {
        #expect(Duration.seconds(seconds).timeInterval == Double(exactly: seconds))
    }

    @Test func aDurationIsItsWholeMillisecondsRoundedToTheNearest() {
        #expect(Duration.seconds(2).wholeMilliseconds == 2_000)
        #expect(Duration.microseconds(1_499).wholeMilliseconds == 1)
        #expect(Duration.microseconds(1_500).wholeMilliseconds == 2)
        #expect(Duration.microseconds(999_600).wholeMilliseconds == 1_000)
    }

    @Test func aNegativeDurationIsNoMilliseconds() {
        #expect(Duration.seconds(-2).wholeMilliseconds == 0)
        #expect(Duration.milliseconds(-1).wholeMilliseconds == 0)
    }

    /// A duration read from a file's header can be as long as the file says, so the count saturates instead of
    /// trapping.
    @Test func aDurationTooLongToCountInMillisecondsIsTheLargestCount() {
        let lastWholeSecond = Duration.seconds(UInt64.max / 1_000)
        #expect(lastWholeSecond.wholeMilliseconds == UInt64.max / 1_000 * 1_000)
        #expect((lastWholeSecond + .milliseconds(UInt64.max % 1_000)).wholeMilliseconds == .max)
        #expect((lastWholeSecond + .milliseconds(UInt64.max % 1_000 + 1)).wholeMilliseconds == .max)
        #expect((lastWholeSecond + .seconds(1)).wholeMilliseconds == .max)
        #expect(Duration.seconds(Int64.max).wholeMilliseconds == .max)
    }

    /// A duration can hold more whole seconds than an `Int64` counts, as one made from a `Double` that a file's header
    /// gave can, so the count saturates there too, instead of stopping the process.
    @Test func aDurationBeyondAnInt64OfSecondsIsTheLargestCount() {
        #expect(Duration.seconds(Double(Int64.max)).wholeMilliseconds == .max)
        #expect(Duration(attoseconds: .max).wholeMilliseconds == .max)
        #expect(Duration(attoseconds: .min).wholeMilliseconds == 0)
    }

    @Test func aDurationBeyondAnInt64OfSecondsIsItsSeconds() {
        // 2^63 seconds, and Int128's largest and smallest counts of attoseconds divided by 10^18.
        #expect(Duration.seconds(Double(Int64.max)).timeInterval == 0x1p63)
        #expect(Duration(attoseconds: .max).timeInterval == 170_141_183_460_469_231_731.687_303_715_884_105_727)
        #expect(Duration(attoseconds: .min).timeInterval == -170_141_183_460_469_231_731.687_303_715_884_105_728)
    }
}
