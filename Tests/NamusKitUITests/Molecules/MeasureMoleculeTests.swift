import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The scale indicator, the threshold note and the completeness card.
@MainActor
struct MeasureMoleculeTests {
    static let english = Locale(identifier: "en_IN")

    // MARK: - Scale indicator

    @Test("A scale reads as one element, the app's spoken value alone, with its line and words left out")
    func scaleWords() {
        let indicator = ScaleIndicator(
            value: 0.62,
            leading: Text(verbatim: "Runs small"),
            trailing: Text(verbatim: "Runs large"),
            accessibilityValue: Text(verbatim: "Fit: slightly large")
        )
        let accessibility = ScaleIndicatorLook.accessibility(Text(verbatim: "Fit: slightly large"))
        #expect(accessibility.element == .ignoringParts)
        #expect(AccessibilityWords(accessibility).label == "Fit: slightly large")
        #expect(accessibility.minimumHitSide == nil, "people read it; they don't act on it")
        #expect(AppliedAccessibilityReading.values(in: indicator.frame(width: 300)).contains(accessibility))
    }

    @Test(
        "The marker stays wholly on the line, from the leading end at 0 to the trailing end at 1",
        arguments: [(0.0, 0.0), (0.5, 45.0), (1.0, 90.0), (-1.0, 0.0), (3.0, 90.0), (Double.nan, 0.0)]
    )
    func markerOffset(value: Double, offset: Double) {
        #expect(ScaleIndicatorLook.markerOffset(value, width: 100, diameter: 10) == CGFloat(offset))
        #expect(ScaleIndicatorLook.markerOffset(value, width: 6, diameter: 10) == 0, "a line narrower than the marker")
    }

    @Test(
        "The leading words come first: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func scaleRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let indicator = ScaleIndicator(
            value: 0.2,
            leading: MoleculeDirection.probe(MoleculeDirection.red),
            trailing: MoleculeDirection.probe(MoleculeDirection.blue),
            accessibilityValue: Text(verbatim: "Mild")
        )
        .frame(width: 300)
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            before: MoleculeDirection.blue,
            in: indicator,
            family: family,
            direction: direction
        )
    }

    @Test("A scale writes nothing: the value and its words are the app's")
    func scaleSilent() {
        let log = MoleculeLog()
        _ = Stage(
            ScaleIndicator(
                value: 0.5,
                leading: Text(verbatim: "Mild"),
                trailing: Text(verbatim: "Hot"),
                accessibilityValue: Text(verbatim: "Medium")
            )
            .log(log.log)
        )
        #expect(log.written.isEmpty)
    }

    @Test("A scale's tokens set its marker, its words' role and its space, over the theme's")
    func scaleTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ScaleIndicatorTokens()
        #expect(standard.resolvedMarkerTone == .accent)
        #expect(standard.resolvedMarkerSize == .large)
        #expect(standard.resolvedLabelTextRole == .secondary)
        #expect(standard.spacing(in: theme) == theme.spacing.xSmall)
        let custom = standard.overridden(by: ScaleIndicatorTokens(markerTone: .warning, markerSize: .regular))
        #expect(custom.resolvedMarkerTone == .warning)
        #expect(custom.resolvedMarkerSize == .regular)
        #expect(custom.resolvedLabelTextRole == .secondary)
        let components = Theme.Components(scaleIndicator: custom)
        #expect(Theme.Components().names(differingFrom: components) == ["scaleIndicator"])
    }

    // MARK: - Threshold note

    @Test("The threshold is reached at 1 or more; a value that isn't a number never reaches it")
    func thresholdReached() {
        #expect(!ThresholdNoteLook.isReached(0.99))
        #expect(ThresholdNoteLook.isReached(1))
        #expect(ThresholdNoteLook.isReached(1.4))
        #expect(!ThresholdNoteLook.isReached(.nan))
    }

    @Test("It reads as the gauge does: its sentence, then how far along, rounded down so 100% means reached")
    func thresholdWords() {
        let note = ThresholdNote(Text(verbatim: "Add ₹149 more for free delivery"), progress: 0.999)
        let applied = AppliedAccessibilityReading.values(in: note.frame(width: 300))
        let gauge = GaugeLook.accessibility(value: 0.999)
        #expect(applied.contains(gauge))
        #expect(gauge.label == .configuration, "the app's sentence")
        #expect(gauge.englishValue == "99%")
    }

    @Test("Reaching the threshold while it shows announces the app's sentence, or Reached for a key or a Text, once")
    func thresholdAnnounces() {
        let heard = HeardAnnouncements()
        func note(_ progress: Double, sentence: String?) -> some View {
            Group {
                if let sentence {
                    ThresholdNote(sentence, progress: progress)
                } else {
                    ThresholdNote(Text(verbatim: "You've got free delivery"), progress: progress)
                }
            }
            .environment(\.announcer, Announcer { heard.announce($0) })
            .environment(\.locale, Self.english)
        }
        func keyed(_ progress: Double) -> some View {
            ThresholdNote(LocalizedStringKey("Free delivery unlocked"), progress: progress)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
        }
        let given = Stage(note(0.5, sentence: "Free delivery unlocked"))
        given.show(note(1, sentence: "Free delivery unlocked"))
        given.show(note(0.4, sentence: "Free delivery unlocked"))
        let text = Stage(note(0.8, sentence: nil))
        text.show(note(1.2, sentence: nil))
        // A key's words are looked up where the app's strings are, which the kit can't read back.
        let key = Stage(keyed(0.8))
        key.show(keyed(1))
        #expect(heard.words == ["Free delivery unlocked", "Reached", "Reached"])
        #expect(String(localized: ThresholdNoteLook.reached) == "Reached")
    }

    @Test("Reaching the threshold and dropping below are written at debug, never the sentence or the progress")
    func thresholdLogs() {
        let log = MoleculeLog()
        let events = ThresholdNoteEvents(log: log.log)
        ThresholdNoteLook.reachedChanged(
            to: true,
            spoken: .plain("Add more"),
            locale: Self.english,
            announcer: Announcer { _ in },
            events: events
        )
        ThresholdNoteLook.reachedChanged(
            to: false,
            spoken: nil,
            locale: Self.english,
            announcer: Announcer { _ in },
            events: events
        )
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "reached"),
            LogCoverageTests.Written(.debug, "belowAgain")
        ])
    }

    @Test(
        "The sentence leads over its bar: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func thresholdRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let note = ThresholdNote(MoleculeDirection.probe(MoleculeDirection.red), progress: 0.4).frame(width: 300)
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            isLeading: true,
            in: note,
            family: family,
            direction: direction
        )
    }

    @Test("Its tokens set the tone below and at the threshold, over the theme's")
    func thresholdTokens() {
        #expect(ThresholdNoteTokens().resolvedTone(isReached: false) == .accent)
        #expect(ThresholdNoteTokens().resolvedTone(isReached: true) == .success)
        let custom = ThresholdNoteTokens().overridden(by: ThresholdNoteTokens(tone: .warning))
        #expect(custom.resolvedTone(isReached: false) == .warning)
        #expect(custom.resolvedTone(isReached: true) == .success)
        #expect(Theme.Components().names(differingFrom: Theme.Components(thresholdNote: custom)) == ["thresholdNote"])
    }

    // MARK: - Completeness card

    @Test(
        "The log's quarter: 0 to 3 below complete, 4 once complete; a value that isn't a number is 0",
        arguments: [(0.0, 0), (0.24, 0), (0.25, 1), (0.6, 2), (0.99, 3), (1.0, 4), (2.0, 4), (-1.0, 0), (Double.nan, 0)]
    )
    func completenessQuarter(value: Double, quarter: Int) {
        #expect(CompletenessCardLook.quarter(value) == quarter)
    }

    @Test("A card is a group: the ring a gauge, 60%; the next step a button with the focus ring; done, no button")
    func completenessWords() {
        #expect(String(localized: CompletenessCardLook.complete) == "Complete")
        #expect(String(localized: CompletenessCardLook.allDone) == "All done")
        let card = CompletenessCard(value: 0.6, nextStep: Text(verbatim: "Add photos")) {}.frame(width: 320)
        let applied = AppliedAccessibilityReading.values(in: card)
        #expect(applied.contains(CompletenessCardLook.accessibility))
        #expect(CompletenessCardLook.accessibility.element == .container)
        #expect(CompletenessCardLook.accessibility.englishLabel == "Complete", "a labelled group, as a molecule is")
        #expect(applied.contains(GaugeLook.accessibility(value: 0.6)))
        #expect(GaugeLook.accessibility(value: 0.6).englishValue == "60%")
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "the next step takes the focus ring")
        let done = AppliedAccessibilityReading.values(
            in: CompletenessCard(value: 1, nextStep: Text(verbatim: "Add photos")) {}.frame(width: 320)
        )
        #expect(!done.contains(ButtonChromeLook.labelAccessibility), "nothing left to do")
    }

    @Test("Becoming complete while it shows announces All done, once")
    func completenessAnnounces() {
        let heard = HeardAnnouncements()
        func card(_ value: Double) -> some View {
            CompletenessCard(value: value, nextStep: Text(verbatim: "Add photos")) {}
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
        }
        let stage = Stage(card(0.6))
        stage.show(card(0.9))
        stage.show(card(1))
        stage.show(card(1))
        #expect(heard.words == ["All done"])
    }

    @Test("A tap on the next step is written at info, never its words, then runs the app's action")
    func completenessTap() {
        let log = MoleculeLog()
        var tapped = 0
        CompletenessCardLook.tapNextStep(events: CompletenessCardEvents(log: log.log)) { tapped += 1 }
        #expect(tapped == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "nextStepTapped")])
    }

    @Test(
        "The next step starts after the ring, in the card's leading half, mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func completenessRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let card = CompletenessCard(value: 0.6, nextStep: MoleculeDirection.probe(MoleculeDirection.red)) {}
            .frame(width: 320)
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
    }

    @Test("Its tokens set its tones, the ring's size and its space, over the theme's")
    func completenessTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = CompletenessCardTokens()
        #expect(standard.resolvedTone(isComplete: false) == .accent)
        #expect(standard.resolvedTone(isComplete: true) == .success)
        #expect(standard.resolvedGaugeControlSize == .regular)
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        let custom = standard.overridden(by: CompletenessCardTokens(completeTone: .accent, gaugeControlSize: .large))
        #expect(custom.resolvedTone(isComplete: true) == .accent)
        #expect(custom.resolvedGaugeControlSize == .large)
        let components = Theme.Components(completenessCard: custom)
        #expect(Theme.Components().names(differingFrom: components) == ["completenessCard"])
    }
}
