import NamusKitCore
import SwiftUI

/// The frame every template is drawn in: the one owner of what templates share, so each template only arranges its
/// own slots.
///
/// It reads the width it's given and the system's size class, and hands the template a ``TemplateArrangement`` from
/// the theme's ``Theme/Layout``. It draws the phase: the template's placeholders while loading, shown as one
/// "Loading" element; the template's content when loaded; the app's empty and failure content, in the middle of a
/// scroll view, so a pull to refresh still reaches them; and while offline, the content kept under a bar that says
/// so. It pins the template's top bar, under the offline bar, and the app's bottom bar in the safe areas, so content
/// scrolls under them with the system's scroll edge effect, and draws the screen on the theme's background surface.
/// Given the app's refresh, it offers pull to refresh.
///
/// It writes the shared entries through `Events`, under the template's category: the phase as it appears, changes and
/// goes, a failure shown, a pull to refresh. VoiceOver reads it as a container of the template's parts.
struct TemplateFrame<
    Events: TemplateEvents, Content: View, Placeholder: View, Empty: View, Failure: View, Top: View, Bottom: View
>: View {
    private let phase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let hasSideColumn: Bool
    private let content: (TemplateArrangement) -> Content
    private let placeholder: (TemplateArrangement) -> Placeholder
    private let empty: Empty
    private let failure: Failure
    private let top: (TemplateArrangement) -> Top
    private let bottom: Bottom

    /// A frame drawing `phase`, writing through `events`.
    ///
    /// - Parameters:
    ///   - events: The template's events, which give its category.
    ///   - phase: What the content is doing.
    ///   - refresh: The app's refresh, which a pull to refresh runs; nil for none.
    ///   - hasSideColumn: Whether the template has something to put in a side column on a wide screen.
    ///   - content: The template's content, laid out in the arrangement given.
    ///   - placeholder: What stands for the content while it loads, as blocks.
    ///   - empty: The app's content for nothing to show.
    ///   - failure: The app's content for a failure.
    ///   - top: The template's pinned top bar; none when it's an `EmptyView`.
    ///   - bottom: The app's pinned bottom bar, which draws its own surface, as an action bar does.
    init(
        _ events: Events.Type,
        phase: ContentPhase,
        refresh: (@MainActor () async -> Void)?,
        hasSideColumn: Bool,
        @ViewBuilder content: @escaping (TemplateArrangement) -> Content,
        @ViewBuilder placeholder: @escaping (TemplateArrangement) -> Placeholder,
        @ViewBuilder empty: () -> Empty,
        @ViewBuilder failure: () -> Failure,
        @ViewBuilder top: @escaping (TemplateArrangement) -> Top,
        @ViewBuilder bottom: () -> Bottom
    ) {
        self.phase = phase
        self.refresh = refresh
        self.hasSideColumn = hasSideColumn
        self.content = content
        self.placeholder = placeholder
        self.empty = empty()
        self.failure = failure()
        self.top = top
        self.bottom = bottom()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        GeometryReader { proxy in
            let arrangement = TemplateArrangement(
                width: proxy.size.width,
                sizeClass: sizeClass,
                layout: theme.layout,
                stacksContent: theme.stacksContent,
                hasSideColumn: hasSideColumn
            )
            phaseContent(arrangement)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .safeAreaBar(edge: .top, spacing: 0) {
                    TemplateTopBar(phase: phase, margin: arrangement.margin) {
                        top(arrangement)
                    }
                }
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    bottom
                }
        }
        .background {
            Color.clear
                .surface(.background, extendingInto: .all)
        }
        .modifier(TemplateRefresh<Events>(refresh: refresh))
        .viewAccessibility(TemplateFrameLook.frame)
        .logsShowing(phase.kind, as: Events.self)
    }

    @ViewBuilder
    private func phaseContent(_ arrangement: TemplateArrangement) -> some View {
        switch phase {
        case .loading:
            placeholder(arrangement)
                .skeleton(true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
        case .loaded, .offline:
            content(arrangement)
        case .empty:
            TemplateMessage(inset: arrangement.readableInset(in: arrangement.width)) {
                empty
            }
        case .failed:
            TemplateMessage(inset: arrangement.readableInset(in: arrangement.width)) {
                failure
            }
        }
    }
}

/// The frame's pinned top bar: the offline bar while offline, then the template's own bar, such as its filters, at
/// the margins on the theme's bar surface.
private struct TemplateTopBar<Top: View>: View {
    let phase: ContentPhase
    let margin: CGFloat
    @ViewBuilder let top: Top

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            if case .offline(let lastUpdated) = phase {
                TemplateOfflineBar(lastUpdated: lastUpdated)
            }
            if Top.self != EmptyView.self {
                top
                    .safeAreaPadding(.horizontal, margin)
                    .padding(.vertical, theme.spacing.small)
                    .frame(maxWidth: .infinity)
                    .surface(.bar)
            }
        }
    }
}

/// The bar that says the app is offline and, given a date, how long ago the content it shows was updated, kept
/// current each minute. A ``Banner`` in the bar style, in the warning tone, which announces itself the first time it
/// shows.
struct TemplateOfflineBar: View {
    let lastUpdated: Date?

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    var body: some View {
        TimelineView(CalendarBoundarySchedule(.minute, calendar: calendar, timeZone: timeZone)) { context in
            Banner(
                TemplateFrameLook.offlineTitle,
                message: lastUpdated.map { date in
                    TemplateFrameLook.updated(
                        at: TimestampMoment(
                            date: date,
                            now: context.date,
                            calendar: calendar,
                            timeZone: timeZone,
                            locale: locale
                        )
                    )
                },
                systemImage: "wifi.slash",
                tone: .warning
            )
        }
        .bannerStyle(.bar)
        .bannerAnnounces(.whenFirstShown)
    }
}

/// The app's empty or failure content, at the readable width in the middle of a scroll view, so a pull to refresh
/// reaches it and it scrolls where it's taller than the screen.
private struct TemplateMessage<Message: View>: View {
    let inset: CGFloat
    @ViewBuilder let message: Message

    var body: some View {
        ScrollView {
            message
                .frame(maxWidth: .infinity)
                .padding(.horizontal, inset)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }
}

/// Offers pull to refresh where the app gives a refresh, writing each pull before the refresh runs.
private struct TemplateRefresh<Events: TemplateEvents>: ViewModifier {
    let refresh: (@MainActor () async -> Void)?

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        if let refresh {
            content.refreshable {
                Events(log: log).refreshPulled()
                await refresh()
            }
        } else {
            content
        }
    }
}

/// The main column and, where it fits, a side column at `sideEdge`, each a container VoiceOver reads in turn: the
/// side column holds what a template moves beside its content on a wide screen, such as a summary or a gallery.
struct TemplateColumns<Main: View, Side: View>: View {
    private let arrangement: TemplateArrangement
    private let sideEdge: HorizontalEdge
    private let main: Main
    private let side: Side

    /// The columns in `arrangement`, with the side column at `sideEdge` where the arrangement shows one.
    init(
        _ arrangement: TemplateArrangement,
        sideEdge: HorizontalEdge,
        @ViewBuilder main: () -> Main,
        @ViewBuilder side: () -> Side
    ) {
        self.arrangement = arrangement
        self.sideEdge = sideEdge
        self.main = main()
        self.side = side()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if arrangement.showsSideColumn, sideEdge == .leading {
                sideColumn
            }
            main
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .viewAccessibility(TemplateFrameLook.column)
            if arrangement.showsSideColumn, sideEdge == .trailing {
                sideColumn
            }
        }
    }

    private var sideColumn: some View {
        side
            .frame(width: arrangement.sideColumnWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(sideEdge == .leading ? .leading : .trailing, arrangement.margin)
            .viewAccessibility(TemplateFrameLook.column)
    }
}

/// Placed after a template's last row or card: shows the system's progress indicator and, as it comes into view at a
/// count of items it hasn't asked at, asks the app for more, writing the request first.
struct TemplateLoadMore<Events: TemplateEvents>: View {
    let itemCount: Int
    @Binding var paging: TemplatePaging
    let loadMore: @MainActor () async -> Void

    @EnvironmentLog private var log

    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .task(id: itemCount) {
                guard let request = paging.request(at: itemCount) else { return }
                Events(log: log).loadMoreRequested(request: request)
                await loadMore()
            }
    }
}

/// A template's requests for more: how many it made since it appeared, and the count of items it last asked at, so
/// the end coming into view again at the same count asks nothing.
struct TemplatePaging: Equatable {
    /// How many requests the template made.
    private(set) var requests = 0
    /// The count of items the last request was made at; nil before the first.
    private(set) var requestedAt: Int?

    /// Records a request at `itemCount` and returns its number, or nil where the last request was at that count.
    mutating func request(at itemCount: Int) -> Int? {
        guard requestedAt != itemCount else { return nil }
        requestedAt = itemCount
        requests += 1
        return requests
    }
}

/// What the frame reads to VoiceOver, and its words.
enum TemplateFrameLook {
    /// The frame: a container of the template's parts, so VoiceOver reads them in order and can skip past them.
    static let frame = ViewAccessibility(element: .container)

    /// A column: a container, so VoiceOver reads one column through before the next.
    static let column = ViewAccessibility(element: .container)

    /// "You're offline": the offline bar's title.
    static var offlineTitle: LocalizedStringResource {
        LocalizedStringResource(
            "template-frame.offline",
            defaultValue: "You're offline",
            bundle: #bundle,
            comment: """
                The title of a bar at the top of a screen while the phone has no connection: the screen still shows \
                what it last loaded.
                """
        )
    }

    /// "Updated 5 min. ago": how long ago the content an offline screen shows was updated, written as a relative
    /// timestamp at `moment`.
    static func updated(at moment: TimestampMoment) -> Text {
        let relative = TimestampFormat.words(.relative, at: moment).text(in: moment.locale)
        return Text(
            "template-frame.updated \(relative)",
            bundle: #bundle,
            comment: """
                Under the title of a bar saying the phone is offline: how long ago the screen's content was last \
                updated, such as Updated 5 min. ago.
                """
        )
    }
}
