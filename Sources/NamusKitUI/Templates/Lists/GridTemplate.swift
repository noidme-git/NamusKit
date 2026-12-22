import NamusKitCore
import SwiftUI

/// A screen of cards in a grid: search results, a category, a saved list, a grid of people.
///
/// The app passes its cards; the template lays them out in as many columns as fit at the theme's narrowest column
/// width, with its margins and gutters, and in one column at accessibility text sizes, so every card keeps its
/// width. An item the app marks with ``SwiftUI/View/gridFullWidth(_:)`` lays out across the grid instead, as a row of
/// its own between the cards before and after it, such as a shelf among results; the grid stays lazy. It draws the
/// phase the app gives: placeholder cards while loading, the app's empty and failure content, and while offline the
/// cards it last had under a bar that says so. Each other part is a slot the app fills or leaves out:
///
/// - `filters`: a pinned bar above the cards, such as a filter bar; at accessibility text sizes, at the top of the
///   cards, scrolling with them, so large words never fill the screen. While there are no cards to show, loading,
///   empty or failed, it leads what shows in their place at those sizes, the placeholder cards or the app's empty or
///   failure content, scrolling with it, so people can always reach what they filter by.
/// - `modules`: the app's content above the cards, each of its views a module of its own, such as a carousel, shelves
///   and tiles: stacked under the filters, above the header, a group's space apart, scrolling with the cards. They
///   belong to the cards and show with them, loaded or offline; while loading, empty or failed, what shows in the
///   cards' place stands for the modules too, so content the app keeps over its empty or failure content, such as a
///   banner, goes in `empty` or `failure`.
/// - `header`: a line that scrolls with the cards, right above them, such as how many results there are.
/// - `bar`: a pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does.
/// - `empty` and `failure`: the app's content for nothing to show and for a failure, usually an ``EmptyState``.
/// - `end`: a row after the last card once there's no more, such as a line that says so.
///
/// ```swift
/// GridTemplate(phase: results.phase, loadMore: results.hasMore ? { try await results.loadMore() } : nil) {
///     ForEach(results.products) { product in ProductCard(product) }
/// } filters: {
///     ChipGroup("Size", options: results.sizes, selection: $sizes, layout: .scrolling)
/// } header: {
///     CountText(results.total)
/// } empty: {
///     EmptyState("No results", systemImage: "magnifyingglass")
/// } end: {
///     Text("That's every result")
/// }
/// ```
///
/// Given `refresh`, people pull to refresh; give it, or nil, for the screen's life. Given `loadMore`, the template asks
/// for more as the end of the cards comes into view, and again while the end is still in view once the grid holds more
/// cards than it did as the request began, whatever added them, as a short page leaves it; where it holds no more, it
/// waits until the end comes into view again. Where a request throws, Try Again takes the progress indicator's place
/// after the last card and the grid asks nothing more until people tap it, pull to refresh, however many cards the
/// refresh brings, or the grid holds more cards than it did as the request began or failed. Pass nil once there's no
/// more, and the `end` row shows.
///
/// VoiceOver reads the template as a container: the filters, the modules, each a group of its own, the header, the
/// cards in reading order with each full-width row in its place, Try Again or the end row, then the bar. As a request
/// for more fails, it hears "Couldn't load", once. The template writes to the log under "ui.grid-template": at notice
/// when it appears and goes and as its phase changes, at warning when it shows the failure content and when a request
/// for more fails, with the request's number and what identifies the error, at info for a pull to refresh and Try
/// Again, and at debug for each request for more, the end row coming into view, each module the first time it comes
/// into view, by its position, and the number of columns it lays out, as it appears and each time that changes. It
/// never writes the cards' or the modules' words.
///
/// - Made of: the template frame, the app's modules in a lazy stack, a lazy grid of the app's cards between its
///   full-width rows, ``SkeletonBlock`` cards while loading, a ``Banner`` in the bar style while offline, a
///   ``TextButtonStyle`` Try Again after a request for more that failed, and the theme's background and bar
///   surfaces.
/// - Used by: an app's search results, categories, saved lists and grids of people.
public struct GridTemplate<
    Items: View, Filters: View, Modules: View, Header: View, Bar: View, Empty: View, Failure: View, End: View
>: View {
    private let phase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let loadMore: (@MainActor () async throws -> Void)?
    private let items: Items
    private let filters: Filters
    private let modules: Modules
    private let header: Header
    private let bar: Bar
    private let empty: Empty
    private let failure: Failure
    private let end: End

    @State private var pager = TemplatePager()
    @State private var modulesSeen = GridTemplateModulesSeen()
    @EnvironmentLog private var log

    /// Creates a grid.
    ///
    /// - Parameters:
    ///   - phase: What the cards are doing: loaded by default.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh. Give it, or nil, for the screen's life:
    ///     to pause it, wait inside it.
    ///   - loadMore: What asks for more cards when the end comes into view; nil when there's no more. Where it throws,
    ///     Try Again shows after the last card.
    ///   - items: The cards.
    ///   - filters: A pinned bar above the cards; at accessibility text sizes, at the top of the cards or of what shows
    ///     in their place, scrolling. None by default.
    ///   - modules: The app's content above the cards, each of its views a module of its own, a group's space apart,
    ///     shown with the cards, loaded or offline, and never in their place. None by default.
    ///   - header: A line that scrolls with the cards, right above them. None by default.
    ///   - bar: A pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    ///   - empty: What shows when there are no cards. Nothing by default.
    ///   - failure: What shows when the cards failed to load. Nothing by default.
    ///   - end: A row after the last card once there's no more, while `loadMore` is nil. None by default.
    public init(
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        loadMore: (@MainActor () async throws -> Void)? = nil,
        @ViewBuilder items: () -> Items,
        @ViewBuilder filters: () -> Filters = { EmptyView() },
        @ViewBuilder modules: () -> Modules = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() },
        @ViewBuilder end: () -> End = { EmptyView() }
    ) {
        self.phase = phase
        self.refresh = refresh
        self.loadMore = loadMore
        self.items = items()
        self.filters = filters()
        self.modules = modules()
        self.header = header()
        self.bar = bar()
        self.empty = empty()
        self.failure = failure()
        self.end = end()
    }

    /// A grid of `items` whose request for more numbered `failedRequest` already failed, so Try Again shows after the
    /// cards from the start: for a gallery sample of that state, which a drawing can't wait for.
    init(
        failedRequest: Int,
        loadMore: @escaping @MainActor () async throws -> Void,
        @ViewBuilder items: () -> Items
    ) where Filters == EmptyView, Modules == EmptyView, Header == EmptyView, Bar == EmptyView, Empty == EmptyView,
        Failure == EmptyView, End == EmptyView {
        self.init(loadMore: loadMore, items: items)
        _pager = State(initialValue: TemplatePager(failedRequest: failedRequest))
    }

    /// The grid.
    public var body: some View {
        TemplateFrame(
            GridTemplateEvents.self,
            phase: phase,
            refresh: pager.refreshAction(running: refresh, loadMore: loadMore, events: GridTemplateEvents(log: log))
        ) { arrangement in
            GridTemplateCards(
                arrangement: arrangement,
                loadMore: loadMore,
                pager: pager,
                modulesSeen: modulesSeen,
                items: items,
                filters: filters,
                modules: modules,
                header: header,
                end: end
            )
        } placeholder: { arrangement in
            GridTemplatePlaceholder(arrangement: arrangement)
        } empty: {
            empty
        } failure: {
            failure
        } top: {
            filters
        } bottom: {
            bar
        }
    }
}

/// The grid itself: the filters where they don't pin, the modules, the header, the app's cards in the arrangement's
/// columns between the rows it lays across them, and the request for more, or the app's end row once there's no more;
/// with the columns written as they appear and change.
private struct GridTemplateCards<Items: View, Filters: View, Modules: View, Header: View, End: View>: View {
    let arrangement: TemplateArrangement
    let loadMore: (@MainActor () async throws -> Void)?
    let pager: TemplatePager
    let modulesSeen: GridTemplateModulesSeen
    let items: Items
    let filters: Filters
    let modules: Modules
    let header: Header
    let end: End

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        Group(subviews: items) { cards in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: arrangement.gutter) {
                    if !arrangement.pinsTopBar {
                        filters
                    }
                    GridTemplateModules(modules: modules, gutter: arrangement.gutter, seen: modulesSeen)
                    header
                    ForEach(
                        GridTemplateLook.runs(ids: cards.map(\.id), spanning: cards.map(\.containerValues.spansGrid))
                    ) { run in
                        switch run.kind {
                        case .cards(let positions):
                            LazyVGrid(
                                columns: GridTemplateLook.columns(arrangement),
                                alignment: .leading,
                                spacing: arrangement.gutter
                            ) {
                                ForEach(cards[positions]) { card in
                                    card
                                }
                            }
                        case .fullWidth(let position):
                            cards[position]
                        }
                    }
                    if let loadMore {
                        TemplateLoadMore<GridTemplateEvents>(pager: pager, count: cards.count, loadMore: loadMore)
                    } else if End.self != EmptyView.self {
                        TemplateEnd<GridTemplateEvents, End>(content: end)
                    }
                }
                .padding(.vertical, theme.spacing.large)
            }
            .contentMargins(.horizontal, arrangement.margin, for: .scrollContent)
        }
        .onChange(of: arrangement.gridColumns, initial: true) { _, columns in
            GridTemplateEvents(log: log).columns(columns)
        }
    }
}

/// What stands for a grid's cards while they load: in the grid's columns, a ``PlaceholderCard`` for each card, for
/// three rows of cards.
private struct GridTemplatePlaceholder: View {
    let arrangement: TemplateArrangement

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        LazyVGrid(columns: GridTemplateLook.columns(arrangement), alignment: .leading, spacing: arrangement.gutter) {
            ForEach(0..<(arrangement.gridColumns * GridTemplateLook.placeholderRows), id: \.self) { _ in
                PlaceholderCard(side: GridTemplateLook.cardWidth(arrangement))
            }
        }
        .padding(.horizontal, arrangement.margin)
        .padding(.vertical, theme.spacing.large)
    }
}

/// A grid's rules: its columns, the width of a card, and how many rows of placeholder cards stand for it.
enum GridTemplateLook {
    /// How many rows of placeholder cards stand for the cards while they load.
    static let placeholderRows = 3

    /// The grid's columns in `arrangement`: as many as it takes, each as wide as the others, a gutter apart.
    static func columns(_ arrangement: TemplateArrangement) -> [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: arrangement.gutter, alignment: .top),
            count: max(arrangement.gridColumns, 1)
        )
    }

    /// How wide one card is in `arrangement`: the width between the margins, less the gutters, shared by the columns.
    static func cardWidth(_ arrangement: TemplateArrangement) -> CGFloat {
        let columns = CGFloat(max(arrangement.gridColumns, 1))
        let room = arrangement.width - 2 * arrangement.margin - (columns - 1) * arrangement.gutter
        return max(room / columns, 0)
    }
}

/// What a grid template writes to the log, under "ui.grid-template": the entries every template writes, the number of
/// columns it lays out, as it appears and each time that changes, and each module the first time it comes into view.
struct GridTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.grid-template"

    let log: Log

    /// Events written to `log`, under the grid template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The grid lays out `count` columns.
    func columns(_ count: Int) {
        log.debug("columns count=\(count)")
    }

    /// The module at `index`, counting from 0 at the top, came into view for the first time since the grid appeared.
    func moduleVisible(index: Int) {
        log.debug("moduleVisible index=\(index)")
    }
}

#Preview("Grid template with modules") {
    ThemesPreview {
        GridTemplate {
            ForEach(1..<7, id: \.self) { card in
                Text(verbatim: "Card \(card)")
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .surface(.card)
                if card == 2 {
                    Text(verbatim: "A row across the grid")
                        .frame(maxWidth: .infinity, minHeight: 80)
                        .surface(.card)
                        .gridFullWidth()
                }
            }
        } modules: {
            Text(verbatim: "A banner")
                .frame(maxWidth: .infinity, minHeight: 140)
                .surface(.card)
            Text(verbatim: "A row of tiles")
                .frame(maxWidth: .infinity, minHeight: 100)
                .surface(.card)
        } header: {
            Text(verbatim: "Picked for you")
        }
        .frame(width: 390, height: 640)
    }
}

#Preview("Grid template") {
    ThemesPreview {
        ForEach([390, 1_180], id: \.self) { width in
            GridTemplate {
                ForEach(1..<7, id: \.self) { card in
                    Text(verbatim: "Card \(card)")
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .surface(.card)
                }
            } header: {
                Text(verbatim: "6 results")
            }
            .frame(width: CGFloat(width), height: 640)
        }
    }
}
