import Testing
@testable import NamusKitUI

/// A length of time as the log writes it: a band, never the second.
struct DurationBandTests {
    @Test("Each length falls in its band, at each band's edges")
    func bands() {
        #expect(DurationBand(seconds: -1) == .underTenSeconds)
        #expect(DurationBand(seconds: 0) == .underTenSeconds)
        #expect(DurationBand(seconds: 9) == .underTenSeconds)
        #expect(DurationBand(seconds: 10) == .underOneMinute)
        #expect(DurationBand(seconds: 59) == .underOneMinute)
        #expect(DurationBand(seconds: 60) == .underFiveMinutes)
        #expect(DurationBand(seconds: 299) == .underFiveMinutes)
        #expect(DurationBand(seconds: 300) == .longer)
    }
}
