import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct QuotaMeterTests {
    static let english = Locale(identifier: "en")

    @Test("What's left reads in the kit's words, with the total where the app gives one", arguments: [
        (Quota.limited(remaining: 3, total: 5), "3 of 5 left"),
        (.limited(remaining: 12), "12 left"),
        (.limited(remaining: 1), "1 left"),
        (.limited(remaining: 0, total: 30), "None left"),
        (.limited(remaining: -2), "None left"),
        (.limited(remaining: 9, total: 5), "5 of 5 left"),
        (.unlimited, "Unlimited")
    ])
    func countWords(quota: Quota, words: String) {
        #expect(BuiltStrings.string(QuotaMeterLook.countWords(quota), in: Self.english) == words)
    }

    @Test("The band shows by more than colour: none left takes the warning's tone and words; else the accent")
    func bands() {
        #expect(QuotaMeterBand(.limited(remaining: 3, total: 5)) == .some)
        #expect(QuotaMeterBand(.limited(remaining: 0)) == .none)
        #expect(QuotaMeterBand(.unlimited) == .unlimited)
        #expect(QuotaMeterLook.tone(.some, tokens: QuotaMeterTokens()) == .accent)
        #expect(QuotaMeterLook.tone(.none, tokens: QuotaMeterTokens()) == .warning)
        let tokens = QuotaMeterTokens(tone: .success, exhaustedTone: .danger)
        #expect(QuotaMeterLook.tone(.unlimited, tokens: tokens) == .success)
        #expect(QuotaMeterLook.tone(.none, tokens: tokens) == .danger)
    }

    @Test("VoiceOver reads one element: the app's noun with what's left; the renewal by \"Renews in\"")
    func spokenWords() {
        let meter = QuotaMeterLook.accessibility(.limited(remaining: 3, total: 5), noun: Text(verbatim: "Super Likes"))
        #expect(meter.element == .ignoringParts)
        #expect(meter.spokenGivenLabel == "Super Likes")
        #expect(meter.englishValue == "3 of 5 left")
        #expect(QuotaMeterLook.renewalAccessibility.englishLabel == "Renews in")
    }

    @Test("As drawn with a renewal, the meter applies its reading and relabels the countdown")
    func drawn() {
        let meter = QuotaMeter(
            .limited(remaining: 0, total: 5, renewalDate: Date.now.addingTimeInterval(3_600)),
            noun: Text(verbatim: "Boosts")
        )
        let words = AppliedAccessibilityReading.values(in: meter).map(AccessibilityWords.init)
        let expected = QuotaMeterLook.accessibility(.limited(remaining: 0, total: 5), noun: Text(verbatim: "Boosts"))
        #expect(words.contains(AccessibilityWords(expected)))
        #expect(words.contains { $0.label == "Renews in" })
    }

    @Test("It writes the band it shows as it appears and changes, and warns at none left; never the noun or counts")
    func logs() {
        let log = MoleculeLog()
        func meter(_ quota: Quota) -> some View {
            QuotaMeter(quota, noun: Text(verbatim: "Super Likes")).log(log.log)
        }
        let stage = Stage(meter(.limited(remaining: 3, total: 5)))
        stage.show(meter(.limited(remaining: 1, total: 5)))
        stage.show(meter(.limited(remaining: 0, total: 5)))
        let written = log.sink.entries.filter { $0.category == QuotaMeterEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.debug, "shown band=some"),
            LogCoverageTests.Written(.debug, "shown band=none"),
            LogCoverageTests.Written(.warning, "exhaustedShown")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Likes") && !$0.message.contains("5") })
    }

    @Test(
        "What's left takes each language's form for one and for several, and reads a total in its order",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            ("en", "1 left", "5 left", "3 of 5 left"),
            ("hi", "1 बाकी", "5 बाकी", "5 में से 3 बाकी"),
            ("ta", "1 மீதம்", "5 மீதம்", "5-இல் 3 மீதம்"),
            ("te", "1 మిగిలి ఉంది", "5 మిగిలి ఉన్నాయి", "5 లో 3 మిగిలి ఉన్నాయి")
        ]
    )
    func plurals(language: String, one: String, five: String, ofTotal: String) throws {
        let locale = try #require(BuiltStrings.languages[language])
        #expect(BuiltStrings.string(KitWords.left(1), in: locale) == one)
        #expect(BuiltStrings.string(KitWords.left(5), in: locale) == five)
        #expect(BuiltStrings.string(KitWords.left(3, of: 5), in: locale) == ofTotal)
    }

    @Test(
        "The noun, bar and count draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try MoleculeDirection.expectDraws(
            QuotaMeter(.limited(remaining: 3, total: 5), noun: Text(verbatim: "Super Likes")),
            width: 260,
            height: 60,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The noun sits at the leading edge, in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func leadingNoun(family: Theme.Family, direction: LayoutDirection) throws {
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            isLeading: true,
            in: QuotaMeter(.limited(remaining: 12), noun: MoleculeDirection.probe(MoleculeDirection.red))
                .frame(width: 260),
            family: family,
            direction: direction
        )
    }

    @Test("A noun in each script, and its count in the script's digits, fit a narrow phone at the largest text size",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try MoleculeScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { noun in
            QuotaMeter(.limited(remaining: 7, total: 10), noun: noun)
        }
        for quota in [Quota.limited(remaining: 7), .limited(remaining: 7, total: 10)] {
            try MoleculeScripts.expectNativeDigits(
                QuotaMeter(quota, noun: Text(verbatim: sample.label)),
                sample: sample,
                textSize: .accessibility5,
                width: MoleculeScripts.narrowWidth
            )
        }
    }
}
