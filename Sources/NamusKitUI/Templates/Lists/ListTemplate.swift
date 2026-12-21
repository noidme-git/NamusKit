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
/// - `filters`: a pinned bar above the rows, such as segments, chips or a sort menu; at accessibility text sizes, at
///   the top of the rows, scrolling with them, so large words never fill the screen. While there are no rows to show,
///   loading, empty or failed, it leads what shows in their place at those sizes, the placeholder rows or the app's
///   empty or failure content, scrolling with it, so people can always reach what they filter by.
/// - `header`: a strip that scrolls with the rows, such as new matches above conversations.
/// - `summary`: a side column beside the rows on a wide screen, and above the rows on a narrow one or at accessibility
///   text sizes, such as a cart's totals or a ratings summary.
/// - `bar`: a pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does: checkout, or while
///   editing, what to do with the rows chosen.
/// - `empty` and `failure`: the app's content for nothing to show and for a failure, usually an ``EmptyState``.
/// - `end`: a row after the last one once there's no more, such as a line that says so.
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
/// own bar for the rows chosen. Given `refresh`, people pull to refresh; give it, or nil, for the screen's life. Given
/// `loadMore`, the template asks for more as the end of the rows comes into view, and again while the end is still in
/// view once the list holds more rows than it did as the request began, whatever added them, as a short page leaves
/// it; where it holds no more, it waits until the end comes into view again. Where a request throws, Try Again takes
/// the progress indicator's place after the last row and the list asks nothing more until people tap it, pull to
/// refresh, however many rows the refresh brings, or the list holds more rows than it did as the request began or
/// failed. Pass nil once there's no more, and the `end` row shows. A section's header and footer line up with its
/// rows. Swipe actions and context menus are the rows' own, as in any `List`.
///
/// VoiceOver reads the template as a container: the filters, the rows in order, Try Again or the end row, then the
/// bar; on a wide screen the rows' column, then the summary's. At accessibility text sizes the filters and the summary
/// move into the top of the rows. As a request for more fails, it hears "Couldn't load", once. The template writes to
/// the log under "ui.list-template": at notice when it appears and goes and as its phase changes, at warning when it
/// shows the failure content and when a request for more fails, with the request's number and what identifies the
/// error, at info for a pull to refresh and Try Again, and at debug for each request for more, the end row coming
/// into view, and the number of rows it shows. It never writes the rows' words.
///
/// - Made of: the template frame, a `List` of the app's sections and rows, ``SkeletonBlock`` rows while loading, a
///   ``Banner`` in the bar style while offline, a ``TextButtonStyle`` Try Again after a request for more that failed,
///   and the theme's background and bar surfaces.
/// - Used by: an app's inboxes and lists of conversations, calls, notifications, requests, orders and reviews, and its
///   cart.
public struct ListTemplate<
    SelectionValue: Hashable, Rows: View, PinnedRows: View, Filters: View, Header: View, Summary: View, Bar: View,
    Empty: View, Failure: View, End: View
>: View {
    private let phase: ContentPhase
    private let selection: Binding<Set<SelectionValue>>?
    private let isEditing: Bool
    private let refresh: (@MainActor () async -> Void)?
    private let loadMore: (@MainActor () async throws -> Void)?
    private let rows: Rows
    private let pinnedRows: PinnedRows
    private let filters: Filters
    private let header: Header
    private let summary: Summary
    private let bar: Bar
    private let empty: Empty
    private let failure: Failure
    private let end: End

    @State private var pager = TemplatePager()
    @EnvironmentLog private var log

    /// Creates a list whose rows people don't choose.
    ///
    /// - Parameters:
    ///   - phase: What the rows are doing: loaded by default.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh. Give it, or nil, for the screen's life:
    ///     to pause it, wait inside it.
    ///   - loadMore: What asks for more rows when the end comes into view; nil when there's no more. Where it throws,
    ///     Try Again shows after the last row.
    ///   - rows: The rows, in `Section`s where they're grouped.
    ///   - pinnedRows: Rows above the rest that editing never selects. None by default.
    ///   - filters: A pinned bar above the rows; at accessibility text sizes, at the top of the rows or of what shows
    ///     in their place, scrolling. None by default.
    ///   - header: A strip that scrolls with the rows, above them. None by default.
    ///   - summary: A side column on a wide screen, above the rows otherwise. None by default.
    ///   - bar: A pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    ///   - empty: What shows when there are no rows. Nothing by default.
    ///   - failure: What shows when the rows failed to load. Nothing by default.
    ///   - end: A row after the last one once there's no more, while `loadMore` is nil. None by default.
    public init(
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        loadMore: (@MainActor () async throws -> Void)? = nil,
        @ViewBuilder rows: () -> Rows,
        @ViewBuilder pinnedRows: () -> PinnedRows = { EmptyView() },
        @ViewBuilder filters: () -> Filters = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder summary: () -> Summary = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() },
        @ViewBuilder end: () -> End = { EmptyView() }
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
            failure: failure(),
            end: end()
        )
    }

    /// Creates a list whose rows people choose while it's editing.
    ///
    /// - Parameters:
    ///   - phase: What the rows are doing: loaded by default.
    ///   - selection: The identifiers of the rows chosen.
    ///   - isEditing: Whether people are choosing rows: the app's flag, such as one its Edit button turns on.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh. Give it, or nil, for the screen's life:
    ///     to pause it, wait inside it.
    ///   - loadMore: What asks for more rows when the end comes into view; nil when there's no more. Where it throws,
    ///     Try Again shows after the last row.
    ///   - rows: The rows, in `Section`s where they're grouped.
    ///   - pinnedRows: Rows above the rest that editing never selects. None by default.
    ///   - filters: A pinned bar above the rows; at accessibility text sizes, at the top of the rows or of what shows
    ///     in their place, scrolling. None by default.
    ///   - header: A strip that scrolls with the rows, above them. None by default.
    ///   - summary: A side column on a wide screen, above the rows otherwise. None by default.
    ///   - bar: A pinned bar at the bottom, such as what to do with the rows chosen while editing, which draws its
    ///     own surface, as an ``ActionBar`` does. None by default.
    ///   - empty: What shows when there are no rows. Nothing by default.
    ///   - failure: What shows when the rows failed to load. Nothing by default.
    ///   - end: A row after the last one once there's no more, while `loadMore` is nil. None by default.
    public init(
        phase: ContentPhase = .loaded,
        selection: Binding<Set<SelectionValue>>,
        isEditing: Bool,
        refresh: (@MainActor () async -> Void)? = nil,
        loadMore: (@MainActor () async throws -> Void)? = nil,
        @ViewBuilder rows: () -> Rows,
        @ViewBuilder pinnedRows: () -> PinnedRows = { EmptyView() },
        @ViewBuilder filters: () -> Filters = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder summary: () -> Summary = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() },
        @ViewBuilder end: () -> End = { EmptyView() }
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
            failure: failure(),
            end: end()
        )
    }

    private init(
        phase: ContentPhase,
        selection: Binding<Set<SelectionValue>>?,
        isEditing: Bool,
        refresh: (@MainActor () async -> Void)?,
        loadMore: (@MainActor () async throws -> Void)?,
        rows: Rows,
        pinnedRows: PinnedRows,
        filters: Filters,
        header: Header,
        summary: Summary,
        bar: Bar,
        empty: Empty,
        failure: Failure,
        end: End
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
        self.end = end
    }

    /// The list.
    public var body: some View {
        TemplateFrame(
            ListTemplateEvents.self,
            phase: phase,
            refresh: pager.refreshAction(running: refresh, loadMore: loadMore, events: ListTemplateEvents(log: log))
        ) { arrangement in
            TemplateColumns(arrangement, sideEdge: .trailing) { column in
                ListTemplateRows(
                    column: column,
                    showsFilters: !arrangement.pinsTopBar,
                    selection: ListTemplateLook.selection(selection, isEditing: isEditing),
                    isEditing: isEditing,
                    loadMore: loadMore,
                    pager: pager,
                    rows: rows,
                    pinnedRows: pinnedRows,
                    filters: filters,
                    header: header,
                    summary: summary,
                    end: end
                )
            } side: {
                summary
            }
        } placeholder: { arrangement in
            ListTemplatePlaceholder(inset: arrangement.readableInset(in: arrangement.width))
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

/// The list itself: the filters where they don't pin, the summary where it isn't beside the rows, the header, the
/// pinned rows, the app's sections, and the request for more, or the app's end row once there's no more; with the rows
/// counted as they appear and change.
private struct ListTemplateRows<
    SelectionValue: Hashable, Rows: View, PinnedRows: View, Filters: View, Header: View, Summary: View, End: View
>: View {
    let column: TemplateMainColumn
    let showsFilters: Bool
    let selection: Binding<Set<SelectionValue>>?
    let isEditing: Bool
    let loadMore: (@MainActor () async throws -> Void)?
    let pager: TemplatePager
    let rows: Rows
    let pinnedRows: PinnedRows
    let filters: Filters
    let header: Header
    let summary: Summary
    let end: End

    @EnvironmentLog private var log

    var body: some View {
        Group(sections: rows) { sections in
            let count = ListTemplateLook.rowCount(sections.map(\.content.count))
            List(selection: selection) {
                if showsFilters {
                    filters
                        .templateRow(column)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                }
                if !column.isBesideSideColumn {
                    summary
                        .templateRow(column)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                }
                if Header.self != EmptyView.self {
                    header
                        .templateRow(column)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                }
                if PinnedRows.self != EmptyView.self {
                    pinnedRows
                        .templateRow(column)
                        .selectionDisabled()
                }
                ForEach(sections) { section in
                    if section.header.isEmpty, section.footer.isEmpty {
                        Section {
                            section.content
                                .templateRow(column)
                        }
                    } else {
                        Section {
                            section.content
                                .templateRow(column)
                        } header: {
                            section.header
                                .templateSectionEdge(column)
                        } footer: {
                            section.footer
                                .templateSectionEdge(column)
                        }
                    }
                }
                if let loadMore {
                    TemplateLoadMore<ListTemplateEvents>(pager: pager, count: count, loadMore: loadMore)
                        .templateRow(column)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                } else if End.self != EmptyView.self {
                    TemplateEnd<ListTemplateEvents, End>(content: end)
                        .templateRow(column)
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
    /// Lays this view out as a template's list row: at the main column's insets from the list's edges, on the
    /// screen's background.
    fileprivate func templateRow(_ column: TemplateMainColumn) -> some View {
        templateInsets(column)
            .listRowBackground(Color.clear)
    }

    /// Insets this row at the main column's insets from the list's edges. The vertical insets stay the system's.
    fileprivate func templateInsets(_ column: TemplateMainColumn) -> some View {
        listRowInsets(.leading, column.leadingInset)
            .listRowInsets(.trailing, column.trailingInset)
    }

    /// Lays this section's header or footer out in line with the rows: its own insets dropped, and its content at the
    /// main column's insets. A row's insets add to the list's own edge where the system keeps one, as the Mac's does,
    /// which keeps it round a header too whatever the header's insets say; padding the header's content lines it up
    /// with the rows there as everywhere else.
    fileprivate func templateSectionEdge(_ column: TemplateMainColumn) -> some View {
        padding(column.insets)
            .listRowInsets(.horizontal, 0)
    }
}

#Preview("List template") {
    ThemesPreview {
        ForEach([390, 1_180], id: \.self) { width in
            ListTemplate {
                Section {
                    ForEach(1..<4, id: \.self) { order in
                        Text(verbatim: "Order \(order)")
                    }
                } header: {
                    Text(verbatim: "Today")
                }
            } summary: {
                Text(verbatim: "3 orders")
            }
            .frame(width: CGFloat(width), height: 640)
        }
    }
}
