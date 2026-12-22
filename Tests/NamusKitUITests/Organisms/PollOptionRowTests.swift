import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PollOptionRowTests {
    static let tea = PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 4, isChosen: true)

    @Test("The bar takes the chosen tone for the person's choice and the plain one for others, the accent by default")
    func tones() {
        #expect(PollOptionRowLook.tone(isChosen: true, tokens: PollOptionRowTokens()) == .accent)
        #expect(PollOptionRowLook.tone(isChosen: false, tokens: PollOptionRowTokens()) == .accent)
        let tokens = PollOptionRowTokens(tone: .warning, chosenTone: .success)
        #expect(PollOptionRowLook.tone(isChosen: true, tokens: tokens) == .success)
        #expect(PollOptionRowLook.tone(isChosen: false, tokens: tokens) == .warning)
    }

    @Test("VoiceOver reads one button: the words, selected for the person's choice, then votes and share once shown")
    func spokenWords() {
        let shown = PollOptionRowLook.accessibility(option: Self.tea, share: 0.4, isClosed: false)
        #expect(shown.spokenGivenLabel == "Tea")
        #expect(shown.traits.contains(.isSelected))
        #expect(shown.value?.spokenEnglish == "4 votes, 40%")
        #expect(shown.inputLabels.map(\.spokenEnglish) == ["Tea"])
        let coffee = PollOption(id: "c", title: Text(verbatim: "Coffee"))
        let hidden = PollOptionRowLook.accessibility(option: coffee, share: nil, isClosed: false)
        #expect(hidden.value == nil)
        #expect(!hidden.traits.contains(.isSelected))
    }

    @Test("Activating the row votes, as a tap does, until the poll closes")
    func activation() {
        #expect(PollOptionRowLook.accessibility(option: Self.tea, share: 0.4, isClosed: false).activation
            == ViewAccessibility.ActionValue(PollOptionRowLook.Action.vote))
        #expect(PollOptionRowLook.accessibility(option: Self.tea, share: 0.4, isClosed: true).activation == nil)
    }

    /// The haptic played on every change of whether the person chose the option, so a vote the app took back after it
    /// failed, or one it brought from another device, buzzed with no touch.
    @Test("Each tap plays the haptic, as VoiceOver's activation makes it; a change the app makes to the choice, none")
    func hapticFollowsThePerson() async throws {
        func row(isChosen: Bool) -> some View {
            let tea = PollOption(id: "tea", title: Text(verbatim: "Tea"), isChosen: isChosen)
            return PollOptionRow(tea, total: 0, index: 0) {}
        }
        let drawn = DrawnAccessibility(row(isChosen: false))
        #expect(drawn.appliedHaptics == [.selection])
        drawn.show(row(isChosen: true))
        drawn.show(row(isChosen: false))
        #expect(drawn.playedHaptics.isEmpty, "the app took the vote, then took it back: nothing a person did")
        try drawn.activate()
        await settle()
        drawn.draw()
        #expect(drawn.playedHaptics == [.selection], "the person's own vote, whatever the app makes of it")
    }

    @Test("As drawn, the row is a kit button, taking the keyboard's focus ring, read as its reading says")
    func drawn() {
        let row = PollOptionRow(Self.tea, total: 10, index: 0) {}
        let applied = AppliedAccessibilityReading.values(in: row)
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        let expected = PollOptionRowLook.accessibility(option: Self.tea, share: 0.4, isClosed: false)
        #expect(applied.contains { AccessibilityWords($0) == AccessibilityWords(expected) })
    }

    @Test("Results shown before anyone has voted read as none, \"0 votes, 0%\", not as results hidden")
    func noVotesYet() {
        let none = PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 0)
        let reading = PollOptionRowLook.accessibility(option: none, share: none.share(of: 0), isClosed: false)
        #expect(reading.value?.spokenEnglish == "0 votes, 0%")
        let applied = AppliedAccessibilityReading.values(in: PollOptionRow(none, total: 0, index: 0) {})
        #expect(applied.contains { AccessibilityWords($0) == AccessibilityWords(reading) })
    }

    /// The rows of `family`'s drawing of a row whose words are a probe, top first, where the probe shows.
    static func titleRows(_ option: PollOption, total: Int, family: Theme.Family) throws -> ClosedRange<Int> {
        let row = PollOptionRow(option, total: total, index: 0) {}.frame(width: 240)
        let pixels = try ComponentDirection.draw(row, in: family, direction: .leftToRight)
        let rows = (0..<pixels.height).filter { line in
            (0..<pixels.width).contains { pixels.shows(ComponentDirection.red, column: $0, row: line) }
        }
        let first = try #require(rows.first, "the words draw")
        let last = try #require(rows.last, "the words draw")
        return first...last
    }

    @Test("The words are drawn the same size with the results as without, in every theme",
          arguments: Theme.Family.allCases)
    func titleKeepsItsSize(family: Theme.Family) throws {
        let title = ComponentDirection.probe(ComponentDirection.red)
        let hidden = try Self.titleRows(PollOption(id: "tea", title: title), total: 0, family: family)
        let shown = try Self.titleRows(PollOption(id: "tea", title: title, voteCount: 4), total: 10, family: family)
        #expect(hidden.count == shown.count, "\(family): \(hidden) and \(shown)")
    }

    @Test("A tap writes the option's place, never its words or votes, then votes; a change of choice, at debug")
    func logs() {
        let log = ComponentLog()
        var votes = 0
        PollOptionRowLook.tap(index: 3, events: PollOptionRowEvents(log: log.log)) { votes += 1 }
        PollOptionRowEvents(log: log.log).chosen(false, index: 3)
        #expect(votes == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "tapped index=3"),
            LogCoverageTests.Written(.debug, "chosen isOn=false index=3")
        ])
    }

    @Test(
        "An option's votes take each language's form for one vote and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 vote", five: "5 votes"),
            PluralWordsTests.Reading(language: "hi", one: "1 वोट", five: "5 वोट"),
            PluralWordsTests.Reading(language: "ta", one: "1 வாக்கு", five: "5 வாக்குகள்"),
            PluralWordsTests.Reading(language: "te", one: "1 ఓటు", five: "5 ఓట్లు")
        ]
    )
    func votes(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(PollOptionRowLook.votesWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(PollOptionRowLook.votesWords(5), in: locale) == reading.five)
    }

    @Test(
        "The mark leads and the words follow, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingMark(family: Theme.Family, direction: LayoutDirection) throws {
        let option = PollOption(id: "tea", title: ComponentDirection.probe(ComponentDirection.red))
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: false,
            in: PollOptionRow(option, total: 0, index: 0) {}.frame(width: 120),
            family: family,
            direction: direction
        )
    }

    @Test("An option's words in each script, with its result, show whole on a narrow phone at the largest text size",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { title in
            PollOptionRow(PollOption(id: "a", title: title, voteCount: 7, isChosen: true), total: 10, index: 0) {}
        }
    }
}
