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

    @Test("\"Unlimited\" is the kit's one word, the same the swipe bar's buttons read, with one comment to translators")
    func unlimitedIsTheKitsWord() {
        #expect(QuotaMeterLook.countWords(.unlimited) == KitWords.unlimited)
    }

    @Test("The band shows by more than colour: none left takes the warning's tone and words; else the accent")
    func bands() {
        // The band is the allowance's own, the one the swipe bar's buttons log too.
        #expect(Quota.limited(remaining: 3, total: 5).band == .some)
        #expect(Quota.limited(remaining: 0).band == .none)
        #expect(Quota.unlimited.band == .unlimited)
        #expect(QuotaMeterLook.tone(.some, tokens: QuotaMeterTokens()) == .accent)
        #expect(QuotaMeterLook.tone(.none, tokens: QuotaMeterTokens()) == .warning)
        let tokens = QuotaMeterTokens(tone: .success, exhaustedTone: .danger)
        #expect(QuotaMeterLook.tone(.unlimited, tokens: tokens) == .success)
        #expect(QuotaMeterLook.tone(.none, tokens: tokens) == .danger)
        // The count's colour is its text look's: the tone's once none are left, else the secondary text colour.
        #expect(QuotaMeterLook.countLook(.none, tone: .danger)
            == TextLook(.footnote, usesMonospacedDigits: true, coloring: .tone(.danger)))
        #expect(QuotaMeterLook.countLook(.some, tone: .accent).coloring == .secondary)
        #expect(QuotaMeterLook.countLook(.unlimited, tone: .accent).coloring == .secondary)
    }

    @Test("VoiceOver reads one element: the app's noun with what's left; the renewal by \"Renews in\"")
    func spokenWords() {
        let meter = QuotaMeterLook.accessibility(.limited(remaining: 3, total: 5), noun: Text(verbatim: "Highlights"))
        #expect(meter.element == .ignoringParts)
        #expect(meter.spokenGivenLabel == "Highlights")
        #expect(meter.englishValue == "3 of 5 left")
        let clock = QuotaMeterLook.renewalAccessibility(
            .renewsIn(Date.now),
            calendar: Calendar(identifier: .gregorian),
            timeZone: .gmt,
            locale: Self.english
        )
        #expect(clock.englishLabel == "Renews in")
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
        let log = ComponentLog()
        func meter(_ quota: Quota) -> some View {
            QuotaMeter(quota, noun: Text(verbatim: "Highlights")).log(log.log)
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
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Highlights") && !$0.message.contains("5") })
    }

    @Test(
        "What's left takes each language's form for one and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 left", five: "5 left"),
            PluralWordsTests.Reading(language: "hi", one: "1 बाकी", five: "5 बाकी"),
            PluralWordsTests.Reading(language: "ta", one: "1 மீதம்", five: "5 மீதம்"),
            PluralWordsTests.Reading(language: "te", one: "1 మిగిలి ఉంది", five: "5 మిగిలి ఉన్నాయి")
        ]
    )
    func plurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(KitWords.left(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(KitWords.left(5), in: locale) == reading.five)
    }

    /// Telugu read "1 of 5 left" with the verb for several: a word with two numbers was one string for every count.
    @Test(
        "What's left of a total takes each language's form for one left and for several, its numbers in its order",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            ("en", "1 of 5 left", "3 of 5 left"),
            ("hi", "5 में से 1 बाकी", "5 में से 3 बाकी"),
            ("ta", "5-இல் 1 மீதம்", "5-இல் 3 மீதம்"),
            ("te", "5 లో 1 మిగిలి ఉంది", "5 లో 3 మిగిలి ఉన్నాయి")
        ]
    )
    func ofTotal(language: String, one: String, several: String) throws {
        let locale = try #require(BuiltStrings.languages[language])
        #expect(BuiltStrings.string(QuotaMeterLook.leftWords(1, of: 5), in: locale) == one)
        #expect(BuiltStrings.string(QuotaMeterLook.leftWords(3, of: 5), in: locale) == several)
    }

    @Test(
        "The noun, bar and count draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            QuotaMeter(.limited(remaining: 3, total: 5), noun: Text(verbatim: "Highlights")),
            width: 260,
            height: 60,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The noun sits at the leading edge, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingNoun(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: QuotaMeter(.limited(remaining: 12), noun: ComponentDirection.probe(ComponentDirection.red))
                .frame(width: 260),
            family: family,
            direction: direction
        )
    }

    @Test("A noun in each script, and its count in the script's digits, fit a narrow phone at the largest text size",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { noun in
            QuotaMeter(.limited(remaining: 7, total: 10), noun: noun)
        }
        for quota in [Quota.limited(remaining: 7), .limited(remaining: 7, total: 10)] {
            try ComponentScripts.expectNativeDigits(
                QuotaMeter(quota, noun: Text(verbatim: sample.label)),
                sample: sample,
                textSize: .accessibility5,
                width: ComponentScripts.narrowWidth
            )
        }
    }
}
