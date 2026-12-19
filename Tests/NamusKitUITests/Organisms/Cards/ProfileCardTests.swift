import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A person's card in a deck or a feed: how much of the profile each level of detail shows, the presence it says,
/// what the expand button and appearing write, what VoiceOver hears, and how it draws.
@MainActor
struct ProfileCardTests {
    static let asha = ProfileSummary(
        id: "p1",
        name: "Asha",
        age: 29,
        headline: Text(verbatim: "Architect who paints on weekends"),
        photos: [.visible(id: "first", image: ImageReference(id: "photo")), .concealed(id: "second", preview: nil)],
        verifications: [.photo],
        tags: ["Painting", "Hiking", "Cooking", "Jazz", "Chess", "Travel", "Yoga"].map { Text(verbatim: $0) },
        facts: (1...5).map {
            Fact(id: "f\($0)", label: Text(verbatim: "Label"), value: .shown(Text(verbatim: "Value")))
        },
        highlights: [
            Highlight(Text(verbatim: "Liked you"), systemImage: "heart"),
            Highlight(Text(verbatim: "New here")),
            Highlight(Text(verbatim: "Premium member"))
        ],
        distance: Measurement(value: 3, unit: .kilometers),
        presence: .online
    )
    private typealias Look = ProfileCardLook
    private typealias Written = LogCoverageTests.Written

    @Test("Presence is said in a conversation's words: online while composing too, nothing where it's hidden")
    func presence() {
        let moment = Date(timeIntervalSince1970: 1_796_000_000)
        #expect(ProfilePresenceLine.line(.online) == .online)
        #expect(ProfilePresenceLine.line(.composing(.text)) == .online, "composing to someone else says only online")
        #expect(ProfilePresenceLine.line(.recentlyActive) == .recentlyActive)
        #expect(ProfilePresenceLine.line(.lastSeen(moment)) == .lastSeen(moment))
        #expect(ProfilePresenceLine.line(.hidden) == nil)
    }

    @Test("The presence line shows where the profile shares its presence or its distance, and nothing where neither")
    func presenceLineShows() {
        #expect(ProfilePresenceLine.shows(Self.asha))
        #expect(ProfilePresenceLine.shows(ProfileSummary(id: "p2", name: "Ravi", presence: .recentlyActive)))
        let far = ProfileSummary(id: "p2", name: "Ravi", distance: Measurement(value: 4, unit: .kilometers))
        #expect(ProfilePresenceLine.shows(far))
        #expect(!ProfilePresenceLine.shows(ProfileSummary(id: "p2", name: "Ravi")))
    }

    @Test("Each level of detail shows less, down to the name alone; the fullest at most 3 facts, 6 tags, 2 highlights")
    func details() {
        #expect(Look.Detail.allCases == [.full, .withoutFacts, .essentials, .name])
        #expect(Look.shown(Self.asha.facts, limit: Look.Detail.full.factLimit).count == 3)
        #expect(Look.shown(Self.asha.tags, limit: Look.Detail.full.tagLimit).count == 6)
        #expect(Look.shown(Self.asha.highlights, limit: Look.Detail.full.highlightLimit).count == 2)
        #expect(Look.Detail.withoutFacts.factLimit == 0)
        #expect(Look.Detail.withoutFacts.tagLimit == 6)
        #expect(Look.Detail.essentials.tagLimit == 0)
        #expect(Look.Detail.essentials.highlightLimit == 1)
        #expect(Look.Detail.essentials.showsPresence)
        #expect(!Look.Detail.essentials.showsHeadline)
        #expect(Look.Detail.name.highlightLimit == 0)
        #expect(!Look.Detail.name.showsPresence)
        #expect(Look.shown(Self.asha.facts, limit: 0).isEmpty)
    }

    @Test("A tap on View profile writes it with the profile redacted, then runs the app's action")
    func expand() {
        let log = ComponentLog()
        var expanded = 0
        Look.expand(Self.asha.id, events: ProfileCardEvents(log: log.log)) { expanded += 1 }
        #expect(expanded == 1)
        #expect(log.written == [Written(.info, "expandTapped id=<redacted>")])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.profile-card" })
    }

    @Test("It writes its appearing at debug, with the profile redacted; never the name")
    func appeared() {
        let log = ComponentLog()
        _ = Stage(ProfileCard(Self.asha).frame(width: 340, height: 600).log(log.log))
        #expect(log.sink.entries.filter { $0.category == "ui.profile-card" }.map(Written.init) == [
            Written(.debug, "appeared id=<redacted>")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("Asha") })
    }

    @Test("VoiceOver reads the card as one element, with View profile as its action where the app gives one")
    func accessibility() {
        let card = Look.accessibility(canExpand: true)
        #expect(card.element == .combined)
        #expect(card.actions.map(\.name.english) == ["View profile"])
        #expect(card.actions.first?.action.value(as: ProfileCardAction.self) == .expand)
        #expect(Look.accessibility(canExpand: false).actions.isEmpty)
        #expect(Look.expandButtonAccessibility == .hidden, "the card's action says it once")
        #expect(Look.photosAccessibility == .hidden, "the name says who")
        let applied = AppliedAccessibilityReading.values(in: ProfileCard(Self.asha) {}.frame(width: 340, height: 600))
        #expect(applied.contains(Look.accessibility(canExpand: true)))
    }

    @Test(
        "It draws inside its frame in every theme and direction, with and without the expand button",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ProfileCard(Self.asha) {},
            width: 340,
            height: 600,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            ProfileCard(ProfileSummary(id: "p2", name: "Ravi")),
            width: 340,
            height: 600,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A name, a highlight and a headline in each script show inside the card on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let profile = ProfileSummary(
            id: "p3",
            name: sample.title,
            age: 31,
            headline: Text(verbatim: sample.label),
            highlights: [Highlight(Text(verbatim: sample.label))],
            presence: .recentlyActive
        )
        try ComponentScripts.expectInside(
            ProfileCard(profile) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding and the space between its details come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ProfileCardMetrics(ProfileCardTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.spacing == theme.spacing.small)
        let custom = ProfileCardMetrics(ProfileCardTokens(padding: 20, spacing: 4), in: theme)
        #expect(custom.padding == TokenSafety.spacing(20, in: theme, standard: theme.spacing.medium))
        #expect(custom.spacing == TokenSafety.spacing(4, in: theme, standard: theme.spacing.small))
    }
}
