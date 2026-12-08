import Testing
@testable import NamusKitUI

struct ReadableLuminancesTests {
    @Test("On white, everything dark enough reads: up to (1.05 / 4.5) − 0.05")
    func belowOneBackground() {
        let ranges = ReadableLuminances(reaching: 4.5, against: [.white]).ranges
        #expect(ranges.count == 1)
        #expect(ranges.first?.lowerBound == 0)
        #expect(abs((ranges.first?.upperBound ?? 0) - (1.05 / 4.5 - 0.05)) < 1e-12)
    }

    @Test("Between black and white, only a narrow band reads on both at 4.5:1")
    func gapBetweenBackgrounds() throws {
        let ranges = ReadableLuminances(reaching: 4.5, against: [.white, .black]).ranges
        let band = try #require(ranges.first)
        #expect(ranges.count == 1)
        #expect(abs(band.lowerBound - 0.175) < 1e-12)
        #expect(abs(band.upperBound - (1.05 / 4.5 - 0.05)) < 1e-12)
    }

    @Test("A mid-grey background leaves room on both sides")
    func bothSidesOfABackground() {
        let ranges = ReadableLuminances(reaching: 3, against: [0x808080]).ranges
        #expect(ranges.count == 2)
        #expect(ranges.first?.lowerBound == 0)
        #expect(ranges.last?.upperBound == 1)
    }

    @Test("A ratio nothing reaches leaves no range, and no backgrounds leave every luminance")
    func edges() {
        #expect(ReadableLuminances(reaching: 7, against: [.black, .white]).ranges.isEmpty)
        #expect(ReadableLuminances(reaching: .nan, against: [.white]).ranges.isEmpty)
        #expect(ReadableLuminances(reaching: 4.5, against: []).ranges == [0...1])
    }

    @Test("The nearest range on each side of a luminance")
    func nearestRanges() {
        let readable = ReadableLuminances(reaching: 3, against: [0x808080])
        #expect(readable.nearest(below: 0.5) == readable.ranges.first)
        #expect(readable.nearest(above: 0.5) == readable.ranges.last)
        #expect(readable.nearest(below: 0) == nil)
        #expect(readable.nearest(above: 1) == nil)
    }

    /// The best a colour can do against black and white is √21, about 4.58:1, at the luminance √(0.05 × 1.05) − 0.05.
    @Test("The most contrasting luminance between black and white is as far, by contrast, from both")
    func mostContrasting() {
        let luminance = ReadableLuminances.mostContrasting(against: [.black, .white])
        #expect(abs(luminance - ((0.05 * 1.05).squareRoot() - 0.05)) < 1e-12)
        #expect(ReadableLuminances.mostContrasting(against: [.white]) == 0)
        #expect(ReadableLuminances.mostContrasting(against: [.black]) == 1)
    }
}
