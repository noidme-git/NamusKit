import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Several checks on a provider's card, each kind once, read as one list, and each explained where the app says how:
/// from its badge, or from the card's VoiceOver action named by the kind's words.
extension ProviderCardTests {
    /// Records which kinds the app was asked to explain.
    final class Explained {
        var kinds: [VerificationKind] = []
    }

    /// A card held one check, so a host checked as a seller and by phone could show only one of them.
    @Test("Several checks show each kind once, in order, read as one list of the kinds' words")
    func severalChecks() {
        let card = ProviderCard("Lakeside Homestay", verifications: [.seller, .phone, .seller]).frame(width: 340)
        let applied = AppliedAccessibilityReading.values(in: card)
        let checks = NameMarksLook.accessibility([.seller, .phone], highlight: nil)
        #expect(applied.contains(checks))
        #expect(AccessibilityWords(checks).label == "Verified seller, Phone verified")
        #expect(applied.count { $0 == VerificationKind.seller.badgeAccessibility } == 1, "the seller's badge once")
    }

    @Test("With the app's explanation, each kind is a named action before the app's own; without it, none")
    func explainActions() {
        let contact = MenuAction(id: "contact", String("Contact")) {}
        let explaining = ProviderCardLook.accessibility(actions: [contact], explaining: [.seller, .phone])
        #expect(AccessibilityWords(explaining).actionNames == ["Verified seller", "Phone verified", "Contact"])
        #expect(explaining.actions.map(\.action) == [
            ViewAccessibility.ActionValue(ProviderCardLook.Action.explain("seller")),
            ViewAccessibility.ActionValue(ProviderCardLook.Action.explain("phone")),
            ViewAccessibility.ActionValue(ProviderCardLook.Action.app("contact"))
        ])
        #expect(AccessibilityWords(ProviderCardLook.accessibility(actions: [contact])).actionNames == ["Contact"])
    }

    @Test("An explain action asks the app about its kind, written as a badge's tap is; a stale one does nothing")
    func runningExplain() {
        let explained = Explained()
        let log = ComponentLog()
        ProviderCardLook.explain("phone", among: [.seller, .phone], log: log.log) { explained.kinds.append($0) }
        #expect(explained.kinds == [.phone])
        #expect(log.sink.entries.map(\.category) == [VerificationBadgeEvents.category])
        #expect(log.written == [Written(.info, "explainTapped kind=phone")])
        ProviderCardLook.explain("identity", among: [.seller, .phone], log: log.log) { explained.kinds.append($0) }
        #expect(explained.kinds == [.phone], "a kind no longer on the card")
        #expect(log.written.count == 1)
    }

    @Test("Drawn with the app's explanation, VoiceOver's action asks the app about that kind")
    func drawnExplain() throws {
        let explained = Explained()
        let log = ComponentLog()
        let card = ProviderCard(
            "Lakeside Homestay",
            verifications: [.seller, .phone],
            onExplainVerification: { explained.kinds.append($0) }
        )
        try DrawnAccessibility(card.frame(width: 340).log(log.log)).performAction(named: "Phone verified")
        #expect(explained.kinds == [.phone])
        #expect(log.written.contains(Written(.info, "explainTapped kind=phone")))
    }

    @Test("The checks read as plain words inside the card: one element, without a badge's button or hint")
    func checksReadAsWords() {
        let card = ProviderCard("Lakeside Homestay", verifications: [.seller, .phone], onExplainVerification: { _ in })
        let applied = AppliedAccessibilityReading.values(in: card.frame(width: 340))
        let checks = NameMarksLook.accessibility([.seller, .phone], highlight: nil)
        #expect(applied.contains(checks))
        #expect(checks.element == .ignoringParts, "the badges' buttons and hints aren't read inside the card")
        #expect(checks.hint == nil && checks.traits.isEmpty)
        #expect(applied.contains(VerificationBadge.explainAccessibility), "each badge still explains on a tap")
    }

    @Test("At the largest text size three checks with their words wrap inside the card")
    func threeChecksWrap() throws {
        try ComponentScripts.expectInside(
            ProviderCard("Lakeside Homestay", verifications: [.seller, .phone, .identity], rating: Self.rating),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
