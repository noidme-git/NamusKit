import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CollectionCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = CollectionCardLook

    static let covers = (0..<6).map { ImageReference(id: "cover-\($0)") }

    static func card(count: Int = 12, covers: [ImageReference] = covers, isShared: Bool = false) -> some View {
        CollectionCard(String("Birthday ideas"), count: count, covers: covers, isShared: isShared) {} onShare: {}
            .frame(width: 180)
    }

    @Test("Its first four covers show, in order, each known by its picture and which time it comes")
    func shownCovers() {
        #expect(Look.shownCovers([]).isEmpty)
        #expect(Look.shownCovers(Self.covers).map(\.item.id) == ["cover-0", "cover-1", "cover-2", "cover-3"])
        #expect(Look.shownCovers(Array(Self.covers.prefix(3))).map(\.index) == [0, 1, 2], "in the album's order")
        let twice = Look.shownCovers([Self.covers[0], Self.covers[0]]).map(\.id)
        #expect(Set(twice).count == 2, "the same picture twice is two covers")
    }

    @Test("It says how many items it holds, and whether it's shared or private, by words and by its symbol")
    func words() {
        #expect(String(localized: Look.countWords(12)) == "12 items")
        #expect(String(localized: Look.countWords(1)) == "1 item")
        #expect(String(localized: Look.sharingWords(isShared: true)) == "Shared")
        #expect(String(localized: Look.sharingWords(isShared: false)) == "Private")
        #expect(Look.sharingSymbol(isShared: true) != Look.sharingSymbol(isShared: false))
    }

    @Test("Opening and sharing are written at info, then run the app's actions; never the title")
    func actions() {
        let log = ComponentLog()
        let events = CollectionCardEvents(log: log.log)
        var opened = 0
        var shared = 0
        Look.open(events: events) { opened += 1 }
        Look.share(events: events) { shared += 1 }
        #expect(opened == 1 && shared == 1)
        #expect(log.written == [Written(.info, "opened"), Written(.info, "shareTapped")])
    }

    @Test("Share shows only where the app gives it")
    func shareOnlyWithAnAction() {
        func shareButtons(_ view: some View) -> Int {
            AppliedAccessibilityReading.values(in: view).count { $0 == ButtonChromeLook.labelAccessibility }
        }
        let withShare = shareButtons(Self.card())
        let without = shareButtons(CollectionCard(String("Birthday ideas"), count: 12, covers: []) {}.frame(width: 180))
        #expect(withShare == without + 1, "Share only where the app gives it")
    }

    @Test("Its padding and the space between its covers come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = CollectionCardMetrics(CollectionCardTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.coverSpacing == theme.spacing.xxSmall)
        let custom = CollectionCardMetrics(CollectionCardTokens(padding: 4, coverSpacing: 1), in: theme)
        #expect(custom.padding == (4 * theme.density.scale).rounded())
        #expect(custom.coverSpacing == (1 * theme.density.scale).rounded())
        let overridden = CollectionCardTokens(padding: 4).overridden(by: CollectionCardTokens(coverSpacing: 1))
        #expect(overridden == CollectionCardTokens(padding: 4, coverSpacing: 1))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction, empty, private or shared",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let cards = HStack(alignment: .top, spacing: 8) {
            Self.card(isShared: true)
            Self.card(count: 0, covers: [])
        }
        .padding(20)
        try ComponentDirection.expectDraws(cards, width: 408, height: 340, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CollectionCard(String("Birthday ideas"), count: 12, covers: Self.covers, isShared: true) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Its title in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            CollectionCard(title, count: 3, covers: Array(Self.covers.prefix(3))) {}
        }
    }
}
