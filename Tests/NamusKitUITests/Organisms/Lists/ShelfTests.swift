import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A titled row of cards that scrolls sideways: what each phase draws or hides, how many cards show and how wide, what
/// VoiceOver hears and is told, what its buttons run and what it writes, and its parts either way round, at large
/// sizes and in other scripts.
@MainActor
struct ShelfTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = ShelfLook

    /// One of the app's things, which a test card draws in a colour of its own.
    struct Item: Identifiable {
        let id: String
        var colour = SRGBColor(red: 0, green: 160, blue: 0)
    }

    static let title = Text(verbatim: "Picks for you")
    static let items = (0..<12).map { Item(id: "item-\($0)") }
    /// Two cards, the first in the first probe's colour and the second in the second's.
    static let probed = [
        Item(id: "first", colour: ComponentDirection.red),
        Item(id: "second", colour: ComponentDirection.blue)
    ]
    static let emptyLine = Text(verbatim: "Nothing here yet")
    static let failureLine = Text(verbatim: "These picks didn't load")
    /// A phone's width, in points.
    static let phone: CGFloat = 390

    /// A shelf of `items` titled ``title``, each card a block of its item's colour.
    static func shelf(
        _ phase: ContentPhase = .loaded,
        items: [Item] = Self.items,
        count: Int? = nil,
        empty: Text? = nil,
        failure: Text? = nil,
        onRetry: (() -> Void)? = nil,
        onSeeAll: (() -> Void)? = nil
    ) -> some View {
        Shelf(
            title,
            count: count,
            items: items,
            phase: phase,
            empty: empty,
            failure: failure,
            card: { item in
                Color(item.colour)
                    .frame(height: 40)
            },
            onRetry: onRetry,
            onSeeAll: onSeeAll
        )
        .frame(width: phone)
    }

    /// The kit's layout, as the solid theme resolves it at the standard settings.
    static let layout = ResolvedTheme(theme: .solid, settings: .standard).layout

    // MARK: - What each phase shows

    @Test("Each phase shows its part: placeholders, the cards, the app's empty or failure line, or nothing")
    func shownByPhase() {
        func shown(_ phase: ContentPhase, items: Int = 3, empty: Bool = true, failure: Bool = true) -> Look.Shown? {
            Look.shown(phase, itemCount: items, hasEmptyLine: empty, hasFailureLine: failure)
        }
        #expect(shown(.loading) == .loading)
        #expect(shown(.loading, items: 0, empty: false, failure: false) == .loading)
        #expect(shown(.loaded) == .cards)
        #expect(shown(.loaded, items: 1) == .cards, "one item is a shelf of one card")
        #expect(shown(.offline(lastUpdated: nil)) == .cards, "offline, it keeps the cards the app last had")
        // Loaded or offline with nothing to show is empty: the app's line, or nothing.
        #expect(shown(.loaded, items: 0) == .empty)
        #expect(shown(.offline(lastUpdated: .now), items: 0) == .empty)
        #expect(shown(.empty) == .empty)
        #expect(shown(.empty, empty: false) == nil)
        #expect(shown(.loaded, items: 0, empty: false) == nil)
        #expect(shown(.failed) == .failed)
        #expect(shown(.failed, failure: false) == nil)
    }

    @Test("Hidden, it draws nothing, VoiceOver finds nothing, and it writes nothing")
    func hidden() {
        let log = ComponentLog()
        let hidden = Self.shelf(.failed, items: []).log(log.log)
        _ = Stage(hidden)
        #expect(log.written.isEmpty)
        #expect(OffscreenDrawing.image(of: Self.shelf(.empty, items: [])) == nil)
        #expect(AppliedAccessibilityReading.values(in: Self.shelf(.failed, items: [])).isEmpty)
    }

    @Test("The heading counts only where the app gives a count, never fewer than the cards; See all only over cards")
    func heading() {
        #expect(Look.heading(over: .cards, count: 24, itemCount: 10, hasSeeAll: true)
            == ShelfHeading(count: 24, showsSeeAll: true))
        #expect(Look.heading(over: .cards, count: 3, itemCount: 10, hasSeeAll: true)
            == ShelfHeading(count: 10, showsSeeAll: true))
        #expect(Look.heading(over: .cards, count: nil, itemCount: 10, hasSeeAll: false)
            == ShelfHeading(count: nil, showsSeeAll: false))
        for shown in [Look.Shown.loading, .empty, .failed] {
            #expect(Look.heading(over: shown, count: 24, itemCount: 10, hasSeeAll: true)
                == ShelfHeading(count: nil, showsSeeAll: false), "\(shown)")
        }
    }

    // MARK: - How many cards show, and how wide

    @Test(
        "As many whole cards show as the theme's columns fit, and a quarter of the next",
        arguments: [
            (CGFloat(390), UserInterfaceSizeClass?.some(.compact), 2),
            (358, .compact, 2),
            (343, .compact, 2),
            (288, .compact, 1),
            (976, .regular, 5),
            (976, nil, 5),
            (976, .compact, 6)
        ]
    )
    func columns(width: CGFloat, sizeClass: UserInterfaceSizeClass?, whole: Int) {
        let columns = Self.columns(in: width, sizeClass: sizeClass)
        let metrics = Self.layout[Self.layout.widthClass(forWidth: width, sizeClass: sizeClass)]
        #expect(columns.whole == whole)
        #expect(columns.spacing == metrics.gutter)
        // The whole cards, a gutter after each, and a quarter of the next fill the width.
        let peek = ShelfTokens.standardPeekShare
        let filled = CGFloat(whole) * (columns.cardWidth + columns.spacing) + peek * columns.cardWidth
        #expect(abs(filled - width) < 0.001, "\(filled) in \(width)")
        #expect(peek == 0.25)
    }

    /// The columns of a shelf `width` points wide, where the system gives `sizeClass`, with the theme's own tokens
    /// unless `tokens` says otherwise.
    static func columns(
        in width: CGFloat,
        sizeClass: UserInterfaceSizeClass?,
        stacksContent: Bool = false,
        tokens: ShelfTokens = ShelfTokens()
    ) -> ShelfColumns {
        Look.columns(in: width, layout: layout, sizeClass: sizeClass, stacksContent: stacksContent, tokens: tokens)
    }

    /// A shelf in a window 600 to 647 points wide asked for the width class with its own width, which leaves out the
    /// screen's margins, so it laid out compact while the template around it laid out regular: its cards came out
    /// narrower and closer together than a grid's beside it.
    @Test(
        "Between a template's margins, it takes the template's width class: its gutter and as many cards as its grid",
        arguments: [
            (CGFloat(390), UserInterfaceSizeClass?.some(.compact)),
            (610, nil),
            (610, .regular),
            (620, .regular),
            (647, nil),
            (976, .regular),
            (1_366, nil)
        ]
    )
    func columnsFollowTheTemplate(window: CGFloat, sizeClass: UserInterfaceSizeClass?) {
        let template = TemplateArrangement(
            width: window,
            sizeClass: sizeClass,
            layout: Self.layout,
            stacksContent: false
        )
        let columns = Self.columns(in: window - 2 * template.margin, sizeClass: sizeClass)
        #expect(columns.spacing == template.gutter, "\(window), \(String(describing: sizeClass))")
        #expect(columns.whole == template.gridColumns, "\(window), \(String(describing: sizeClass))")
    }

    @Test("The theme's peek share sets how much of the next card shows, kept from 0 to 1")
    func peekShare() {
        // A phone: two whole cards and two gutters of 12, then the peek, across 390 points.
        func cardWidth(_ share: CGFloat?) -> CGFloat {
            Self.columns(in: Self.phone, sizeClass: .compact, tokens: ShelfTokens(peekShare: share)).cardWidth
        }
        #expect(abs(cardWidth(nil) - 366 / 2.25) < 0.001, "a quarter")
        #expect(abs(cardWidth(0.5) - 366 / 2.5) < 0.001)
        #expect(abs(cardWidth(0) - 366 / 2) < 0.001, "no peek: the whole cards fill the width")
        #expect(cardWidth(-1) == cardWidth(0))
        #expect(cardWidth(3) == cardWidth(1))
    }

    @Test("At accessibility text sizes one card shows whole, wider, beside a quarter of the next")
    func columnsAtAccessibilitySizes() {
        let columns = Self.columns(in: Self.phone, sizeClass: .compact, stacksContent: true)
        let standard = Self.columns(in: Self.phone, sizeClass: .compact)
        let peek = ShelfTokens.standardPeekShare
        #expect(columns.whole == 1)
        #expect(columns.cardWidth > standard.cardWidth)
        #expect(abs(columns.cardWidth + columns.spacing + peek * columns.cardWidth - Self.phone) < 0.001)
    }

    @Test("Before its width is known, a card is a column's narrowest width")
    func columnsWithoutWidth() {
        for width in [CGFloat(0), -10, .nan, .infinity] {
            let columns = Self.columns(in: width, sizeClass: .compact)
            #expect(columns.whole == 1, "\(width)")
            #expect(columns.cardWidth == Self.layout.compact.minimumColumnWidth, "\(width)")
        }
    }

    // MARK: - VoiceOver

    @Test("VoiceOver hears the cards as a group named by the title, with how many items it holds")
    func cardsGroup() {
        let group = Look.cardsAccessibility(title: Self.title, count: 12)
        #expect(group == ViewAccessibility(element: .container, label: .words(.given(Self.title)),
                                           value: .kit(KitWords.items(12))))
        #expect(group.englishValue == "12 items")
        #expect(Look.cardsAccessibility(title: Self.title, count: 1).englishValue == "1 item")
        let applied = AppliedAccessibilityReading.values(in: Self.shelf())
        #expect(applied.contains(group))
        #expect(applied.contains(SectionHeaderLook.titleAccessibility), "the title is a heading")
        // Where the app counts more than it passes, the group says that count, as the heading does.
        let counted = AppliedAccessibilityReading.values(in: Self.shelf(count: 30))
        #expect(counted.contains(Look.cardsAccessibility(title: Self.title, count: 30)))
    }

    @Test("While loading, its placeholders read as one Loading element, and there's no group of cards yet")
    func loadingReading() throws {
        let applied = AppliedAccessibilityReading.values(in: Self.shelf(.loading, items: []))
        let loading = try #require(SkeletonAccessibility(isLoading: true).loading)
        #expect(applied.contains(loading))
        #expect(!applied.contains { $0.element == .container })
    }

    @Test("A failure shown after something else is announced, Couldn't load; one shown from the start isn't")
    func failureAnnounced() {
        #expect(Look.announcesFailure(from: .loading, to: .failed))
        #expect(Look.announcesFailure(from: .cards, to: .failed))
        #expect(!Look.announcesFailure(from: .failed, to: .failed))
        #expect(!Look.announcesFailure(from: .loading, to: .cards))
        #expect(!Look.announcesFailure(from: .failed, to: .loading))

        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let stage = Stage(Self.shelf(.loading, failure: Self.failureLine).environment(\.announcer, announcer))
        #expect(heard.words.isEmpty)
        stage.show(Self.shelf(.failed, failure: Self.failureLine).environment(\.announcer, announcer))
        #expect(heard.words == ["Couldn't load"])

        let fresh = HeardAnnouncements()
        let shownFailed = Self.shelf(.failed, failure: Self.failureLine)
            .environment(\.announcer, Announcer { fresh.announce($0) })
        _ = Stage(shownFailed)
        #expect(fresh.words.isEmpty)
    }

    // MARK: - Actions and the log

    @Test("See all and Try Again run the app's actions and are written at info; never the title")
    func actions() {
        let log = ComponentLog()
        let events = ShelfEvents(log: log.log)
        var seen = 0
        var retried = 0
        Look.seeAll(events: events) { seen += 1 }
        Look.retry(events: events) { retried += 1 }
        #expect(seen == 1 && retried == 1)
        #expect(log.written == [Written(.info, "seeAllTapped"), Written(.info, "retryTapped")])
    }

    @Test("It writes what it shows at debug, with a band of how many cards, and a failure shown at warning")
    func logs() {
        let log = ComponentLog()
        let stage = Stage(Self.shelf(.loading, failure: Self.failureLine).log(log.log))
        stage.show(Self.shelf(.loaded, failure: Self.failureLine).log(log.log))
        stage.show(Self.shelf(.loaded, items: [Self.items[0]], failure: Self.failureLine).log(log.log))
        stage.show(Self.shelf(.failed, failure: Self.failureLine).log(log.log))
        stage.show(Self.shelf(.failed).log(log.log))
        #expect(log.written == [
            Written(.debug, "appeared shown=loading count=none"),
            Written(.debug, "changed shown=cards count=many"),
            Written(.debug, "changed shown=cards count=one"),
            Written(.debug, "changed shown=failed count=none"),
            Written(.warning, "failedShown"),
            Written(.debug, "disappeared")
        ])
        #expect(!log.written.contains { $0.message.contains("item") || $0.message.contains("Picks") })
    }

    @Test("A scroll that brings the last card into view writes it; the last card shown without a scroll doesn't")
    func scrolledToEnd() {
        // Each step: the phase the scroll moves to, if it moves, then whether the last card shows.
        let steps: [(phase: ScrollPhase?, isShown: Bool)] = [
            (nil, false),
            (.interacting, true),
            // Still in view: once, as it comes into view.
            (nil, true),
            (.idle, false),
            // Shown again without a scroll, as when the app adds or removes items.
            (nil, true),
            (.decelerating, false),
            // Brought into view by a swipe's momentum.
            (nil, true)
        ]
        var scroll = ShelfScroll()
        var reached: [Bool] = []
        for step in steps {
            if let phase = step.phase {
                scroll.step(phase)
            }
            reached.append(scroll.lastCard(isShown: step.isShown))
        }
        #expect(reached == [false, true, false, false, false, false, true])

        var fits = ShelfScroll()
        let fitsReached = fits.lastCard(isShown: true)
        #expect(!fitsReached, "every card fits from the start")

        let log = ComponentLog()
        ShelfEvents(log: log.log).scrolledToEnd()
        #expect(log.written == [Written(.debug, "scrolledToEnd")])
    }
}
