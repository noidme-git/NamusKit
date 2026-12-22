import NamusKitCoreTesting
import Testing

@Suite struct SampleTextTests {
    @Test func theJoinedEmojiIsOneCharacterOfSevenCodePoints() {
        #expect(SampleText.joinedEmoji.count == 1)
        #expect(SampleText.joinedEmoji.unicodeScalars.count == 7)
        #expect(SampleText.joinedEmoji.utf8.count == 25)
    }

    @Test func theFlagIsOneCharacterOfTwoCodePoints() {
        #expect(SampleText.flag.count == 1)
        #expect(SampleText.flag.unicodeScalars.count == 2)
    }

    @Test func theCombiningAccentEqualsThePrecomposedOneOnlyAsAString() {
        let precomposed = "\u{E9}"
        #expect(SampleText.combiningAccent == precomposed)
        #expect(SampleText.combiningAccent.unicodeScalars.count == 2)
        #expect(Array(SampleText.combiningAccent.utf8) != Array(precomposed.utf8))
    }

    @Test func theInvisibleSamplesHoldWhatTheySay() {
        #expect(SampleText.empty.isEmpty)
        #expect(!SampleText.whitespace.isEmpty)
        #expect(SampleText.whitespace.allSatisfy { $0.isWhitespace })
        #expect(SampleText.zeroWidthSpace.unicodeScalars.contains("\u{200B}"))
        #expect(SampleText.controlCharacters.unicodeScalars.contains("\u{0}"))
    }

    @Test func theEdgeCasesHoldEverySampleOnce() {
        let edgeCases = SampleText.edgeCases
        #expect(Set(edgeCases).count == edgeCases.count)
        #expect(edgeCases.count == 11)
        #expect(edgeCases.contains(SampleText.rightToLeft))
        #expect(edgeCases.contains(SampleText.markup))
    }

    @Test func wordsAreTheSameEveryTimeAndWrapAroundTheirSource() {
        #expect(SampleText.words(0) == "")
        #expect(SampleText.words(3) == "lorem ipsum dolor")
        let many = SampleText.words(40).split(separator: " ")
        #expect(many.count == 40)
        #expect(many[19] == "lorem")
        #expect(SampleText.words(40) == SampleText.words(40))
    }
}
