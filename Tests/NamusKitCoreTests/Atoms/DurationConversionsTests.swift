import Testing
@testable import NamusKitCore

/// A duration as the plain numbers system APIs and binary formats count time in.
struct DurationConversionsTests {
    @Test func aDurationIsItsSecondsWithTheirFraction() {
        #expect(Duration.seconds(90).timeInterval == 90)
        #expect(Duration.milliseconds(1_500).timeInterval == 1.5)
        #expect(Duration.seconds(-2).timeInterval == -2)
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
}
