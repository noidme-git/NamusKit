import Foundation
import NamusKitCoreTesting
import Testing

@Suite struct SeededRandomNumberGeneratorTests {
    @Test func itGivesSplitMix64sPublishedSequence() {
        var random = SeededRandomNumberGenerator(seed: 0)
        #expect(random.next() == 0xE220_A839_7B1D_CDAF)
        #expect(random.next() == 0x6E78_9E6A_A1B9_65F4)
        #expect(random.next() == 0x06C4_5D18_8009_454F)
    }

    @Test func aSeedGivesTheSameNumbersEveryTime() {
        var first = SeededRandomNumberGenerator(seed: 42)
        var second = SeededRandomNumberGenerator(seed: 42)
        let firstNumbers = (0..<20).map { _ in Int.random(in: 0..<1_000, using: &first) }
        let secondNumbers = (0..<20).map { _ in Int.random(in: 0..<1_000, using: &second) }
        #expect(firstNumbers == secondNumbers)
    }

    @Test func differentSeedsGiveDifferentNumbers() {
        var first = SeededRandomNumberGenerator(seed: 1)
        var second = SeededRandomNumberGenerator(seed: 2)
        #expect((0..<4).map { _ in first.next() } != (0..<4).map { _ in second.next() })
    }

    @Test func bytesAreTheNumbersInLittleEndianOrder() {
        var random = SeededRandomNumberGenerator(seed: 0)
        #expect(random.nextBytes(count: 8).hex == "afcd1d7b39a820e2")
    }

    @Test(arguments: [0, 1, 7, 8, 13, 1_024])
    func bytesComeInTheCountAskedFor(_ count: Int) {
        var random = SeededRandomNumberGenerator(seed: 7)
        #expect(random.nextBytes(count: count).count == count)
    }

    @Test func aPartialWordStartsWithTheSameBytesAsAWholeOne() {
        var whole = SeededRandomNumberGenerator(seed: 3)
        var partial = SeededRandomNumberGenerator(seed: 3)
        #expect(partial.nextBytes(count: 5) == whole.nextBytes(count: 8).prefix(5))
    }

    @Test func aCopyCarriesOnFromTheSamePlace() {
        var original = SeededRandomNumberGenerator(seed: 9)
        _ = original.next()
        var copy = original
        #expect(original.next() == copy.next())
    }
}
