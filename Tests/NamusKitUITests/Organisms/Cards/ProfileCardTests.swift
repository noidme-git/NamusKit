import NamusKitCore
import NamusKitUITesting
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
    /// A person with every detail, whose first highlight and headline draw in the probes' colours: red where the
    /// essentials show, blue where the headline does too. Its headline runs to three lines and its tags to three rows,
    /// so the levels above the essentials are far taller than them at the Mac's text sizes and iOS's alike.
    static let probed = ProfileSummary(
        id: "p4",
        name: "Ravi",
        age: 31,
        headline: Text(verbatim: Array(repeating: "■■■", count: 24).joined(separator: " "))
            .foregroundStyle(Color(ComponentDirection.blue)),
        photos: [.visible(id: "first", image: ImageReference(id: "photo"))],
        verifications: [.photo],
        tags: ["Photography", "Mountaineering", "Architecture", "Classical music", "Long walks", "Street food"].map {
            Text(verbatim: $0)
        },
        facts: [
            Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "5′ 10″"))),
            Fact(id: "work", label: Text(verbatim: "Work"), value: .shown(Text(verbatim: "Teacher")))
        ],
        highlights: [Highlight(ComponentDirection.probe(ComponentDirection.red))],
        distance: Measurement(value: 4, unit: .kilometers),
        presence: .online
    )
    private typealias Look = ProfileCardLook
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

    @Test("A tap on View Profile writes it with the profile redacted, then runs the app's action")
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

    @Test("VoiceOver reads the card as one element, with View Profile as its action where the app gives one")
    func accessibility() {
        let card = Look.accessibility(canExpand: true)
        #expect(card.element == .combined)
        #expect(card.actions.map(\.name.english) == ["View Profile"])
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

    @Test("Its photos' share, its padding and the space between its details come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ProfileCardMetrics(ProfileCardTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.photoShare == 0.6, "three fifths")
        let custom = ProfileCardMetrics(ProfileCardTokens(padding: 20, spacing: 4, photoShare: 0.5), in: theme)
        #expect(custom.padding == TokenSafety.spacing(20, in: theme, standard: theme.spacing.medium))
        #expect(custom.spacing == TokenSafety.spacing(4, in: theme, standard: theme.spacing.small))
        #expect(custom.photoShare == 0.5)
        #expect(ProfileCardMetrics(ProfileCardTokens(photoShare: 2), in: theme).photoShare == 1, "never past the card")
        #expect(ProfileCardMetrics(ProfileCardTokens(photoShare: -1), in: theme).photoShare == 0)
        let overridden = ProfileCardTokens(padding: 20).overridden(by: ProfileCardTokens(photoShare: 0.5))
        #expect(overridden == ProfileCardTokens(padding: 20, photoShare: 0.5))
    }

    /// The details had the layout's priority: the fullest level fit any ordinary card, and the photo shrank to what
    /// was left, about a third of a short card.
    @Test(
        "A short card keeps three fifths for its photos and shows a shorter level of detail under them",
        arguments: Theme.Family.allCases
    )
    func photosKeepTheirShare(family: Theme.Family) throws {
        let short = try ComponentDirection.draw(
            ProfileCard(Self.probed) {}.frame(width: 300, height: 420),
            in: family,
            direction: .leftToRight
        )
        let highlight = try #require(short.rows(showing: ComponentDirection.red).first, "the essentials show")
        // Drawn at two pixels a point, eight points in: the details start under the photos' three fifths.
        #expect(highlight >= (8 + 252) * 2, "\(family): the details start at row \(highlight)")
        #expect(short.rows(showing: ComponentDirection.blue).isEmpty, "\(family): the headline gave way")
        // Tall on iOS too, whose text is larger than the Mac's: there the roomier families' headline and tags need the
        // two fifths of a card about 960 points tall.
        let tall = try ComponentDirection.draw(
            ProfileCard(Self.probed) {}.frame(width: 300, height: 1_000),
            in: family,
            direction: .leftToRight
        )
        #expect(!tall.rows(showing: ComponentDirection.blue).isEmpty, "\(family): a tall card has room for it")
    }

    @Test(
        "At the largest text size a card shows a shorter level of detail than at the default size",
        .enabled("Only where text grows with the text size, as on iOS") {
            await OffscreenDrawing.textGrowsWithTextSize
        }
    )
    func largestTextSize() throws {
        func drawn(_ textSize: DynamicTypeSize) throws -> Pixels {
            try ComponentDirection.draw(
                ProfileCard(Self.probed) {}
                    .frame(width: 300, height: 900)
                    .environment(\.dynamicTypeSize, textSize),
                in: .glass,
                direction: .leftToRight
            )
        }
        let standard = try drawn(.large)
        let largest = try drawn(.accessibility5)
        #expect(!standard.rows(showing: ComponentDirection.blue).isEmpty, "the headline shows")
        #expect(largest.rows(showing: ComponentDirection.blue).isEmpty, "and gives way")
    }

    @Test("The photos take what the details leave, at least their share; only a name too tall for the rest takes more")
    func layout() throws {
        func heights(_ details: some View) throws -> (photos: Int, details: Int) {
            let card = ProfileCardLayout(photoShare: 0.6) {
                Color(ComponentDirection.red)
                details
            }
            .frame(width: 100, height: 400)
            let pixels = try #require(OffscreenDrawing.image(of: card, scale: 1).flatMap { Pixels($0) })
            return (
                pixels.rows(showing: ComponentDirection.red).count,
                pixels.rows(showing: ComponentDirection.blue).count
            )
        }
        let levels = ViewThatFits(in: .vertical) {
            Color(ComponentDirection.blue).frame(height: 300)
            Color(ComponentDirection.blue).frame(height: 100)
        }
        let fitting = try heights(levels)
        #expect(fitting.photos == 300 && fitting.details == 100, "the level that fits 160 points: \(fitting)")
        let name = try heights(Color(ComponentDirection.blue).frame(height: 200))
        #expect(name.photos == 200 && name.details == 200, "the name whole, past its room: \(name)")
        #expect(ProfileCardLayout.room(in: 400, photoShare: 0.6) == 160)
        #expect(ProfileCardLayout.photosHeight(in: 400, details: 500) == 0, "never below zero")
        #expect(ProfileCardLayout.room(in: .infinity, photoShare: 0.6) == 0)
    }
}
