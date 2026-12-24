import SwiftUI
import Testing
@testable import NamusKitUI

/// Whoever provides a thing, such as a seller, a host or a service, on one card: a face, a name, what was checked, a
/// rating and facts, then the app's own actions, which VoiceOver offers by name on the one element the card is.
@MainActor
struct ProviderCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = ProviderCardLook

    /// Records which of the app's actions ran, by identifier.
    final class Runs {
        var ids: [String] = []
    }

    static let rating = RatingSummary(average: 4.6, count: 2_310)
    static let facts = [
        Fact(id: "ships", label: Text(verbatim: "Ships from"), value: .shown(Text(verbatim: "Pune"))),
        Fact(id: "since", label: Text(verbatim: "Selling since"), value: .shown(Text(verbatim: "2019")))
    ]

    static func actions(_ runs: Runs) -> [MenuAction] {
        [
            MenuAction(id: "others", String("Other sellers")) { runs.ids.append("others") },
            MenuAction(id: "contact", String("Contact"), systemImage: "message") { runs.ids.append("contact") }
        ]
    }

    static func card(
        verifications: [VerificationKind] = [.seller],
        rating: RatingSummary? = rating,
        actions: [MenuAction] = []
    ) -> some View {
        ProviderCard(
            "Asha Textiles",
            verifications: verifications,
            rating: rating,
            facts: facts,
            actions: actions
        )
        .frame(width: 340)
    }

    @Test("It's one element that reads its parts together and offers the app's actions by their titles, in order")
    func oneElementWithNamedActions() {
        let actions = Self.actions(Runs())
        let accessibility = Look.accessibility(actions: actions)
        #expect(accessibility.element == .combined)
        #expect(accessibility.actions.map(\.name.spokenEnglish) == ["Other sellers", "Contact"])
        #expect(accessibility.actions.map(\.action) == [
            ViewAccessibility.ActionValue(Look.Action.app("others")),
            ViewAccessibility.ActionValue(Look.Action.app("contact"))
        ])
        #expect(Look.accessibility(actions: []).actions.isEmpty, "no actions where the app gives none")
    }

    @Test("Drawn, the card applies its one element, and its visible buttons are left to the element's actions")
    func drawnElement() {
        let actions = Self.actions(Runs())
        let drawn = AppliedAccessibilityReading.values(in: Self.card(actions: actions))
        #expect(drawn.contains(Look.accessibility(actions: actions)))
        #expect(drawn.contains(Look.buttonsAccessibility), "the buttons are hidden, as the card offers them")
        let buttons = drawn.count { $0 == ButtonChromeLook.labelAccessibility }
        let plain = AppliedAccessibilityReading.values(in: Self.card())
        let none = plain.count { $0 == ButtonChromeLook.labelAccessibility }
        #expect(buttons == none + 2, "a button for each of the app's actions")
    }

    @Test("VoiceOver's action runs the app's own and writes its place, never its words or its identifier")
    func voiceOverRunsTheAction() throws {
        let runs = Runs()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.card(actions: Self.actions(runs)).log(log.log))
        try drawn.performAction(named: "Contact")
        #expect(runs.ids == ["contact"])
        #expect(log.written.filter { $0.message.hasPrefix("actionTapped") } == [Written(.info, "actionTapped index=1")])
    }

    @Test("An action the card no longer holds runs nothing and writes nothing")
    func staleAction() {
        let runs = Runs()
        let log = ComponentLog()
        Look.run(.app("gone"), actions: Self.actions(runs), events: ProviderCardEvents(log: log.log))
        #expect(runs.ids.isEmpty)
        #expect(log.sink.entries.isEmpty)
    }

    @Test("What was checked shows only where the app says, and so does the rating")
    func verifiedAndRated() {
        let full = AppliedAccessibilityReading.values(in: Self.card())
        #expect(full.contains(VerificationKind.seller.badgeAccessibility))
        #expect(full.contains(RatingIndicatorLook.accessibility(Self.rating, style: .compact)))
        let plain = AppliedAccessibilityReading.values(in: Self.card(verifications: [], rating: nil))
        #expect(!plain.contains(VerificationKind.seller.badgeAccessibility))
        #expect(!plain.contains { $0 == RatingIndicatorLook.accessibility(Self.rating, style: .compact) })
        let empty = RatingSummary(average: 0, count: 0)
        let unrated = AppliedAccessibilityReading.values(in: Self.card(rating: empty))
        #expect(unrated.contains(RatingIndicatorLook.accessibility(empty, style: .compact)))
    }

    @Test("The face is left out of what VoiceOver reads, as the name says who it is")
    func faceHidden() {
        #expect(Look.faceAccessibility == .hidden)
        #expect(AppliedAccessibilityReading.values(in: Self.card()).contains(Look.faceAccessibility))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction, with and without its parts",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let cards = VStack(spacing: 8) {
            Self.card(actions: Self.actions(Runs()))
            Self.card(verifications: [], rating: nil)
        }
        .padding(20)
        try ComponentDirection.expectDraws(cards, width: 380, height: 520, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            ProviderCard(
                "Asha Textiles",
                verifications: [.seller],
                rating: Self.rating,
                facts: Self.facts,
                actions: Self.actions(Runs())
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Its name and facts in each script show inside a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let facts = [Fact(id: "s", label: Text(verbatim: sample.label), value: .shown(Text(verbatim: sample.title)))]
        try ComponentScripts.expectInside(
            ProviderCard(sample.title, verifications: [.seller], rating: Self.rating, facts: facts),
            textSize: textSize,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
