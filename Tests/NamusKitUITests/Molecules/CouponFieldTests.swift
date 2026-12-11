import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CouponFieldTests {
    static let english = Locale(identifier: "en")

    @Test("Each reason a code is refused has the kit's own words", arguments: [
        (CouponField.Rejection.invalid, "This code isn't valid"),
        (.expired, "This code has expired"),
        (.notEligible, "This code doesn't apply to this order"),
        (.alreadyUsed, "This code has already been used")
    ])
    func reasons(reason: CouponField.Rejection, words: String) {
        #expect(BuiltStrings.string(CouponFieldLook.words(for: reason), in: Self.english) == words)
    }

    @Test("The line under the field: the app's message, the reason, or a failed check, which a refusal outranks")
    func outcome() {
        let applied = CouponFieldLook.outcome(status: .applied(message: Text(verbatim: "₹100 off")), didFail: false)
        #expect(applied?.isSuccess == true)
        #expect(applied?.words == Text(verbatim: "₹100 off"))
        #expect(CouponFieldLook.outcome(status: .applied(), didFail: false) == nil)
        #expect(CouponFieldLook.outcome(status: .unapplied, didFail: false) == nil)
        let refused = CouponFieldLook.outcome(status: .rejected(.expired), didFail: true)
        #expect(refused?.isSuccess == false)
        #expect(refused?.words == Text(CouponFieldLook.words(for: .expired)))
        let own = CouponFieldLook.outcome(
            status: .rejected(.notEligible, message: Text(verbatim: "Add more")),
            didFail: false
        )
        #expect(own?.words == Text(verbatim: "Add more"))
        let failed = CouponFieldLook.outcome(status: .unapplied, didFail: true)
        #expect(failed?.words == Text(CouponFieldLook.failedWords))
        #expect(failed?.isSuccess == false)
        #expect(CouponFieldLook.isRejected(.rejected(.invalid)))
        #expect(!CouponFieldLook.isRejected(.applied()))
    }

    @Test("Apply writes the tap, never the code, says \"In progress\", starts the check; not twice, nor with no code")
    func apply() {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        #expect(CouponFieldLook.tapApply(code: " SAVE10 ", isChecking: false, events: events, locale: Self.english,
                                         announcer: announcer))
        #expect(!CouponFieldLook.tapApply(code: "SAVE10", isChecking: true, events: events, locale: Self.english,
                                          announcer: announcer))
        #expect(!CouponFieldLook.tapApply(code: " \n", isChecking: false, events: events, locale: Self.english,
                                          announcer: announcer))
        #expect(heard.words == ["In progress"])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "applyTapped"),
            LogCoverageTests.Written(.debug, "status value=checking")
        ])
        #expect(CouponFieldLook.trimmed(" SAVE10 \n") == "SAVE10")
    }

    @Test("The check gets the code; one that throws is written with its error and announced; a cancel is neither")
    func check() async {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        var checked: [String] = []
        let passed = await CouponFieldLook.run(
            { checked.append($0) },
            code: "SAVE10",
            events: events,
            locale: Self.english,
            announcer: announcer
        )
        #expect(!passed)
        #expect(checked == ["SAVE10"])
        let failed = await CouponFieldLook.run(
            { _ in throw CouponCheckFailure.offline },
            code: "SAVE10",
            events: events,
            locale: Self.english,
            announcer: announcer
        )
        #expect(failed)
        let cancelled = await CouponFieldLook.run(
            { _ in throw CancellationError() },
            code: "SAVE10",
            events: events,
            locale: Self.english,
            announcer: announcer
        )
        #expect(!cancelled)
        #expect(heard.words == ["Couldn't apply the code"])
        #expect(log.written == [LogCoverageTests.Written(.error, "applyFailed error=CouponCheckFailure.offline")])
    }

    @Test("A code applied or refused is written, the reason at warning, and announced; never the code or message")
    func statusChanges() {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        CouponFieldLook.statusChanged(to: .applied(message: Text(verbatim: "SAVE10 off")), events: events,
                                      locale: Self.english, announcer: announcer)
        CouponFieldLook.statusChanged(to: .rejected(.alreadyUsed), events: events, locale: Self.english,
                                      announcer: announcer)
        CouponFieldLook.statusChanged(to: .unapplied, events: events, locale: Self.english, announcer: announcer)
        var removed = 0
        CouponFieldLook.remove(events: events) { removed += 1 }
        #expect(removed == 1)
        #expect(heard.words == ["Code applied", "This code has already been used"])
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "status value=applied"),
            LogCoverageTests.Written(.warning, "rejected reason=alreadyUsed"),
            LogCoverageTests.Written(.info, "removeTapped")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("SAVE10") })
    }

    @Test("VoiceOver reads the field by its label, an applied code as one element; Voice Control answers to the label")
    func spokenWords() {
        let field = CouponFieldLook.fieldAccessibility(label: nil)
        #expect(field.inputLabels.map(\.spokenEnglish) == ["Coupon code"])
        let named = CouponFieldLook.fieldAccessibility(label: Text(verbatim: "Promo code"))
        #expect(named.inputLabels.map(\.spokenEnglish) == ["Promo code"])
        let applied = CouponFieldLook.appliedAccessibility(code: "SAVE10", label: nil)
        #expect(applied.element == .ignoringParts)
        #expect(applied.englishLabel == "Coupon code")
        #expect(applied.value?.spokenEnglish == "SAVE10, Applied")
        #expect(CouponFieldLook.applyAccessibility(isChecking: true).englishValue == "In progress")
        #expect(CouponFieldLook.applyAccessibility(isChecking: false).value == nil)
    }

    @Test("Apply and Remove are kit buttons, each taking the keyboard's focus ring and taps over the minimum area")
    func buttons() {
        for status in [CouponField.Status.unapplied, .applied()] {
            let field = CouponField(code: .constant("SAVE10"), status: status) { _ in } remove: {}
            let applied = AppliedAccessibilityReading.values(in: field)
            #expect(applied.contains(ButtonChromeLook.labelAccessibility), "\(status)")
        }
    }

    @Test(
        "The field, its button and the reason draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try MoleculeDirection.expectDraws(
            CouponField(code: .constant("OLD50"), status: .rejected(.expired)) { _ in } remove: {},
            width: 300,
            height: 90,
            family: family,
            direction: direction
        )
    }

    @Test("The app's message in each script, and the button under the field, fit a narrow phone at the largest size",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try MoleculeScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { message in
            CouponField(code: .constant("SAVE10"), status: .applied(message: message)) { _ in } remove: {}
        }
    }
}
