import NamusKitCore
import SwiftUI

/// A screen of rows: an inbox, a list of calls, notifications, requests, orders or reviews, or a cart.
///
/// The app passes its rows, in SwiftUI `Section`s where it groups them, such as orders by date; the template lays
/// them out in a plain `List` at the theme's margins, keeps a column of words and rows at the readable width on a
/// wide screen, and draws the phase the app gives: placeholder rows while loading, the app's empty and failure
/// content, and while offline the rows it last had under a bar that says so. Each other part is a slot the app fills
/// or leaves out:
///
/// - `pinnedRows`: rows above the rest that editing never selects, such as Archived or Requests.
/// - `filters`: a pinned bar above the rows, such as segments, chips or a sort menu.
/// - `header`: a strip that scrolls with the rows, such as new matches above conversations.
/// - `summary`: a side column beside the rows on a wide screen, and above the rows on a narrow one or at accessibility
///   text sizes, such as a cart's totals or a ratings summary.
/// - `bar`: a pinned bar at the bottom, such as an action bar: checkout, or while editing, what to do with the rows
///   chosen.
/// - `empty` and `failure`: the app's content for nothing to show and for a failure, usually an ``EmptyState``.
///
/// ```swift
/// ListTemplate(phase: orders.phase, refresh: { await orders.reload() }, loadMore: orders.loadMore) {
///     ForEach(orders.days) { day in
///         Section(day.title) {
///             ForEach(day.orders) { order in ListRow(order.title, subtitle: Text(order.status)) }
///         }
///     }
/// } filters: {
///     ChipGroup("Status", options: statuses, selection: $status)
/// } empty: {
///     EmptyState("No orders yet", systemImage: "shippingbox")
/// } failure: {
///     EmptyState(failure: "Couldn't load your orders") { try await orders.reload() }
/// }
/// ```
///
/// Given `selection` and `isEditing`, people choose rows while the app says the list is editing: each row of a
/// `ForEach` is chosen by its identifier. Editing is the app's flag, as `EditMode` is iOS's alone; the app shows its
/// own bar for the rows chosen. Given `refresh`, people pull to refresh. Given `loadMore`, the template asks for more
/// each time the end of the rows comes into view at a new count of rows; pass nil once there's no more. Swipe actions
/// and context menus are the rows' own, as in any `List`.
///
/// VoiceOver reads the template as a container: the filters, the rows in order, then the bar; on a wide screen the
/// rows' column, then the summary's. At accessibility text sizes the summary moves above the rows. The template writes
/// to the log under "ui.list-template": at notice when it appears and goes and as its phase changes, at warning when
/// it shows the failure content, at info for a pull to refresh, and at debug for each request for more and the number
/// of rows it shows. It never writes the rows' words.
///
/// - Made of: the template frame, a `List` of the app's sections and rows, ``SkeletonBlock`` rows while loading, a
///   ``Banner`` in the bar style while offline, and the theme's background and bar surfaces.
/// - Used by: an app's inboxes and lists of conversations, calls, notifications, requests, orders and reviews, and its
///   cart.
public struct ListTemplate<
    SelectionValue: Hashable, Rows: View, PinnedRows: View, Filters: View, Header: View, Summary: View, Bar: View,
    Empty: View, Failure: View
>: View {
    private let phase: ContentPhase
    private let selection: Binding<Set<SelectionValue>>?
    private let isEditing: Bool
    private let refresh: (@MainActor () async -> Void)?
    private let loadMore: (@MainActor () async -> Void)?
    private let rows: Rows
    private let pinnedRows: PinnedRows
    private let filters: Filters
    private let header: Header
    private let summary: Summary
    private let bar: Bar
    private let empty: Empty
    private let failure: Failure

    @State private var paging = TemplatePaging()

    /// Creates a list whose rows people don't choose.
    ///
    /// - Parameters:
    ///   - phase: What the rows are doing: loaded by default.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh.
    ///   - loadMore: What asks for more rows when the end comes into view; nil when there's no more.
    ///   - rows: The rows, in `Section`s where they're grouped.
    ///   - pinnedRows: Rows above the rest that editing never selects. None by default.
    ///   - filters: A pinned bar above the rows. None by default.
    ///   - header: A strip that scrolls with the rows, above them. None by default.
    ///   - summary: A side column on a wide screen, above the rows otherwise. None by default.
    ///   - bar: A pinned bar at the bottom. None by default.
    ///   - empty: What shows when there are no rows. Nothing by default.
    ///   - failure: What shows when the rows failed to load. Nothing by default.
    public init(
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        loadMore: (@MainActor () async -> Void)? = nil,
        @ViewBuilder rows: () -> Rows,
        @ViewBuilder pinnedRows: () -> PinnedRows = { EmptyView() },
        @ViewBuilder filters: () -> Filters = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder summary: () -> Summary = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) where SelectionValue == Never {
        self.init(
            phase: phase,
            selection: nil,
            isEditing: false,
            refresh: refresh,
            loadMore: loadMore,
            rows: rows(),
            pinnedRows: pinnedRows(),
            filters: filters(),
            header: header(),
            summary: summary(),
            bar: bar(),
            empty: empty(),
            failure: failure()
        )
    }

    /// Creates a list whose rows people choose while it's editing.
    ///
    /// - Parameters:
    ///   - phase: What the rows are doing: loaded by default.
    ///   - selection: The identifiers of the rows chosen.
    ///   - isEditing: Whether people are choosing rows: the app's flag, such as one its Edit button turns on.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh.
    ///   - loadMore: What asks for more rows when the end comes into view; nil when there's no more.
    ///   - rows: The rows, in `Section`s where they're grouped.
    ///   - pinnedRows: Rows above the rest that editing never selects. None by default.
    ///   - filters: A pinned bar above the rows. None by default.
    ///   - header: A strip that scrolls with the rows, above them. None by default.
    ///   - summary: A side column on a wide screen, above the rows otherwise. None by default.
    ///   - bar: A pinned bar at the bottom, such as what to do with the rows chosen while editing. None by default.
    ///   - empty: What shows when there are no rows. Nothing by default.
    ///   - failure: What shows when the rows failed to load. Nothing by default.
    public init(
        phase: ContentPhase = .loaded,
        selection: Binding<Set<SelectionValue>>,
        isEditing: Bool,
        refresh: (@MainActor () async -> Void)? = nil,
        loadMore: (@MainActor () async -> Void)? = nil,
        @ViewBuilder rows: () -> Rows,
        @ViewBuilder pinnedRows: () -> PinnedRows = { EmptyView() },
        @ViewBuilder filters: () -> Filters = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder summary: () -> Summary = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.init(
            phase: phase,
            selection: selection,
            isEditing: isEditing,
            refresh: refresh,
            loadMore: loadMore,
            rows: rows(),
            pinnedRows: pinnedRows(),
            filters: filters(),
            header: header(),
            summary: summary(),
            bar: bar(),
            empty: empty(),
            failure: failure()
        )
    }

    private init(
        phase: ContentPhase,
        selection: Binding<Set<SelectionValue>>?,
        isEditing: Bool,
        refresh: (@MainActor () async -> Void)?,
        loadMore: (@MainActor () async -> Void)?,
        rows: Rows,
        pinnedRows: PinnedRows,
        filters: Filters,
        header: Header,
        summary: Summary,
        bar: Bar,
        empty: Empty,
        failure: Failure
    ) {
        self.phase = phase
        self.selection = selection
        self.isEditing = isEditing
        self.refresh = refresh
        self.loadMore = loadMore
        self.rows = rows
        self.pinnedRows = pinnedRows
        self.filters = filters
        self.header = header
        self.summary = summary
        self.bar = bar
        self.empty = empty
        self.failure = failure
    }

    @Environment(\.resolvedTheme) private var theme

    /// The list.
    public var body: some View {
        TemplateFrame(
            ListTemplateEvents.self,
            phase: phase,
            refresh: refresh,
            hasSideColumn: Summary.self != EmptyView.self
        ) { arrangement in
            TemplateColumns(arrangement, sideEdge: .trailing) {
                ListTemplateRows(
                    arrangement: arrangement,
                    selection: isEditing ? selection : nil,
                    isEditing: isEditing,
                    loadMore: loadMore,
                    paging: $paging,
                    rows: rows,
                    pinnedRows: pinnedRows,
                    header: header,
                    summary: summary
                )
            } side: {
                ScrollView {
                    summary
                        .padding(.vertical, theme.spacing.large)
                }
            }
        } placeholder: { arrangement in
            ListTemplatePlaceholder(inset: arrangement.readableInset(in: arrangement.width))
        } empty: {
            empty
        } failure: {
            failure
        } top: { _ in
            filters
        } bottom: {
            bar
        }
    }
}

/// The list itself: the summary where it isn't beside the rows, the header, the pinned rows, the app's sections, and
/// the request for more; with the rows counted as they appear and change.
private struct ListTemplateRows<
    SelectionValue: Hashable, Rows: View, PinnedRows: View, Header: View, Summary: View
>: View {
    let arrangement: TemplateArrangement
    let selection: Binding<Set<SelectionValue>>?
    let isEditing: Bool
    let loadMore: (@MainActor () async -> Void)?
    @Binding var paging: TemplatePaging
    let rows: Rows
    let pinnedRows: PinnedRows
    let header: Header
    let summary: Summary

    @EnvironmentLog private var log

    var body: some View {
        let inset = arrangement.readableInset(in: arrangement.mainColumnWidth)
        Group(sections: rows) { sections in
            let count = ListTemplateLook.rowCount(sections.map(\.content.count))
            List(selection: selection) {
                if !arrangement.showsSideColumn, Summary.self != EmptyView.self {
                    summary
                        .templateRow(inset: inset)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                }
                if Header.self != EmptyView.self {
                    header
                        .templateRow(inset: inset)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                }
                if PinnedRows.self != EmptyView.self {
                    pinnedRows
                        .templateRow(inset: inset)
                        .selectionDisabled()
                }
                ForEach(sections) { section in
                    if section.header.isEmpty, section.footer.isEmpty {
                        Section {
                            section.content
                                .templateRow(inset: inset)
                        }
                    } else {
                        Section {
                            section.content
                                .templateRow(inset: inset)
                        } header: {
                            section.header
                        } footer: {
                            section.footer
                        }
                    }
                }
                if let loadMore {
                    TemplateLoadMore<ListTemplateEvents>(itemCount: count, paging: $paging, loadMore: loadMore)
                        .templateRow(inset: inset)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            #if os(iOS)
            .environment(\.editMode, .constant(isEditing ? .active : .inactive))
            #endif
            .onChange(of: count, initial: true) { _, count in
                ListTemplateEvents(log: log).rowCount(count)
            }
        }
    }
}

extension View {
    /// Lays this view out as a template's list row: at `inset` from the list's edges, on the screen's background.
    fileprivate func templateRow(inset: CGFloat) -> some View {
        listRowInsets(.horizontal, inset)
            .listRowBackground(Color.clear)
    }
}

/// What stands for a list's rows while they load: rows of two lines of blocks, the second half as long, at the
/// row height of the theme's density, as many as fill the screen.
private struct ListTemplatePlaceholder: View {
    let inset: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<ListTemplateLook.placeholderRows, id: \.self) { _ in
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    SkeletonBlock()
                    HStack(spacing: 0) {
                        SkeletonBlock()
                        Spacer(minLength: 0)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, theme.spacing.medium)
                .frame(minHeight: theme.density.minimumRowHeight)
                .padding(.horizontal, inset)
            }
        }
    }
}

/// A list's rules: how its rows are counted, and how many placeholder rows stand for them.
enum ListTemplateLook {
    /// How many placeholder rows stand for the rows while they load: more than a phone's screen shows.
    static let placeholderRows = 12

    /// How many rows a list shows, from the number in each of its sections: the app's rows, not the pinned rows, the
    /// header or the summary.
    static func rowCount(_ sectionCounts: [Int]) -> Int {
        sectionCounts.reduce(0, +)
    }
}

/// What a list template writes to the log, under "ui.list-template": the entries every template writes, and the
/// number of rows it shows, as it appears and each time it changes.
struct ListTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.list-template"

    let log: Log

    /// Events written to `log`, under the list template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The list shows `count` rows, not counting its pinned rows, header and summary.
    func rowCount(_ count: Int) {
        log.debug("rowCount count=\(count)")
    }
}
