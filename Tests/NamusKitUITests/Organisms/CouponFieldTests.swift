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

    @Test("A refused code is its field's refusal: the app's message or the kit's words, unavailable unless unknown")
    func refusal() throws {
        let expired = try #require(CouponFieldLook.refusal(.rejected(.expired)))
        #expect(expired.text == Text(CouponFieldLook.words(for: .expired)))
        #expect(expired.spoken != nil, "the kit's words: announced")
        #expect(expired.reason == .unavailable)
        let own = try #require(CouponFieldLook.refusal(.rejected(.notEligible, message: Text(verbatim: "Add more"))))
        #expect(own.text == Text(verbatim: "Add more"))
        #expect(own.spoken == nil, "the app's message: VoiceOver moves to it")
        #expect(CouponFieldLook.refusal(.rejected(.invalid))?.reason == .other, "no such code")
        #expect(CouponField.Rejection.allCases.filter { CouponFieldLook.reason(for: $0) == .unavailable }.count == 3)
        #expect(CouponFieldLook.refusal(.unapplied) == nil)
        #expect(CouponFieldLook.refusal(.applied(message: Text(verbatim: "₹100 off"))) == nil)
    }

    @Test("A code applied is written and announced, or VoiceOver moves to the app's message; a refusal is written")
    func statusChanges() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        func tell(_ status: CouponField.Status) -> Bool {
            CouponFieldLook.tell(status, events: events, locale: Self.english, announcer: announcer)
        }
        #expect(!tell(.applied()))
        #expect(!tell(.rejected(.alreadyUsed)), "its field tells a refusal")
        #expect(!tell(.unapplied))
        // The app's own message isn't announced: VoiceOver moves to the line that shows it.
        #expect(tell(.applied(message: Text(verbatim: "SAVE10 off"))))
        var removed = 0
        CouponFieldLook.remove(events: events) { removed += 1 }
        #expect(removed == 1)
        #expect(heard.words == ["Code applied"])
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "applied"),
            LogCoverageTests.Written(.warning, "rejected reason=alreadyUsed"),
            LogCoverageTests.Written(.debug, "applied"),
            LogCoverageTests.Written(.info, "removeTapped")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("SAVE10") })
    }

    @Test("VoiceOver reads an applied code as one element, by the label, and the app's message by its words alone")
    func spokenWords() {
        let applied = CouponFieldLook.appliedAccessibility(code: "SAVE10", label: nil)
        #expect(applied.element == .ignoringParts)
        #expect(applied.englishLabel == "Coupon code")
        #expect(applied.value?.spokenEnglish == "SAVE10, Applied")
        let named = CouponFieldLook.appliedAccessibility(code: "SAVE10", label: Text(verbatim: "Promo code"))
        #expect(named.label == .words(.given(Text(verbatim: "Promo code"))))
        let message = Text(verbatim: "₹100 off")
        let shown = AppliedAccessibilityReading.values(
            in: CouponField(code: .constant("SAVE10"), status: .applied(message: message)) { _ in } remove: {}
        )
        #expect(shown.contains(.reading(.given(message))), "a checked field's line")
        #expect(shown.contains(.hidden), "the label above is drawn only")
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
        "The label, the field, its button and the reason draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            CouponField(code: .constant("OLD50"), status: .rejected(.expired)) { _ in } remove: {},
            width: 300,
            height: 130,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Apply trails the field, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func applyTrails(family: Theme.Family, direction: LayoutDirection) throws {
        // Apply is the one part on the accent's quiet surface: the kit's secondary button.
        let apply = family.theme.palette(for: .light)[.accent].surface
        try ComponentDirection.expect(
            apply,
            isLeading: false,
            in: CouponField(code: .constant("SAVE10"), status: .unapplied) { _ in } remove: {}.frame(width: 300),
            family: family,
            direction: direction
        )
    }

    @Test("The app's message in each script, and the button under the field, fit a narrow phone at the largest size",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: .accessibility5) { message in
            CouponField(code: .constant("SAVE10"), status: .applied(message: message)) { _ in } remove: {}
        }
    }
}
