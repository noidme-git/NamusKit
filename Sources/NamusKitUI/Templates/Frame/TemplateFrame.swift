import NamusKitCore
import SwiftUI

/// The phase a template whose content loads draws: the one owner of how a phase looks, drawn on a
/// ``TemplateScreen``, so each template only arranges its own slots.
///
/// It draws the template's placeholders while loading, shown as one "Loading" element; the template's content when
/// loaded; the app's empty and failure content, in the middle of a scroll view, so a pull to refresh still reaches
/// them; and while offline, the content kept under a bar that says so. It pins the offline bar over any banners the
/// app gives, drawn as bars as the offline bar is, and over the template's top bar; a top bar or banners the template
/// leaves empty, or fills with an `if` that's false, pin nothing. The template's top bar, such as its filters, pins
/// where the arrangement pins it (``TemplateArrangement/pinsTopBar``). At accessibility text sizes, where a bar of
/// large words would take the screen, it scrolls: the template draws it at the top of its content while that shows,
/// and the frame at the top of its own column while none does, above the placeholders or the app's empty or failure
/// content, so people can always reach the filters that found nothing. A template whose content doesn't scroll, as a
/// deck of cards, keeps the bar pinned while the content shows. The screen it's drawn on lays the template out, pins
/// its bars, draws its background or backdrop in every phase, and offers pull to refresh where the app gives a
/// refresh: given, or nil, for the screen's life.
///
/// It writes the shared entries through `Events`, under the template's category: the phase as it appears, changes and
/// goes, a failure shown, a pull to refresh. The phase it writes is the one it draws, unless the template gives
/// another: one that draws phases of its own making, such as a search's steps, writes the screen's phase at notice and
/// those steps itself, at debug. The offline bar follows the phase it writes, so it stays through those steps: a
/// search that runs, or finds nothing, while offline keeps the bar over its placeholders or its no-results content.
/// VoiceOver reads it as a container of the template's parts.
struct TemplateFrame<
    Events: TemplateEvents, Content: View, Placeholder: View, Empty: View, Failure: View, Top: View, Bottom: View,
    Banners: View, Backdrop: View
>: View {
    private let phase: ContentPhase
    private let loggedPhase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let topBarScrolling: TemplateFrameLook.TopBarScrolling
    private let content: (TemplateArrangement) -> Content
    private let placeholder: (TemplateArrangement) -> Placeholder
    private let empty: Empty
    private let failure: Failure
    private let top: Top
    private let bottom: Bottom
    private let banners: Banners
    private let backdrop: Backdrop

    /// A frame drawing `phase`, writing through `events`.
    ///
    /// - Parameters:
    ///   - events: The template's events, which give its category.
    ///   - phase: What the content is doing: the phase drawn.
    ///   - loggedPhase: The phase written to the log, which the offline bar follows too, so it stays through phases a
    ///     template draws of its own making, such as a search running or finding nothing while offline; nil, the
    ///     default, for `phase`.
    ///   - refresh: The app's refresh, which a pull to refresh runs; nil for none. Given or nil for the screen's life.
    ///   - topBarScrolling: What the top bar does at a text size where the arrangement doesn't pin it: it leads the
    ///     template's content, which draws it at its top while that shows, as a list's filters are its first row, the
    ///     default; it's pinned over content that doesn't scroll, such as a deck of cards; or it's pinned in every
    ///     phase, as a search field the person types in is.
    ///   - content: The template's content, laid out in the arrangement given.
    ///   - placeholder: What stands for the content while it loads, as blocks.
    ///   - empty: The app's content for nothing to show.
    ///   - failure: The app's content for a failure.
    ///   - top: The template's top bar, such as its filters: pinned where the arrangement pins it, and elsewhere at the
    ///     top of the template's content or of the frame's own column; none where it's empty.
    ///   - bottom: The app's pinned bottom bar, which draws its own surface, as an action bar does.
    ///   - banners: The app's banners, drawn as bars under the offline bar; none by default.
    ///   - backdrop: What the screen is drawn on in place of the theme's background surface, such as a wallpaper;
    ///     none by default, for the surface.
    init(
        _ events: Events.Type,
        phase: ContentPhase,
        loggedPhase: ContentPhase? = nil,
        refresh: (@MainActor () async -> Void)?,
        topBarScrolling: TemplateFrameLook.TopBarScrolling = .withContent,
        @ViewBuilder content: @escaping (TemplateArrangement) -> Content,
        @ViewBuilder placeholder: @escaping (TemplateArrangement) -> Placeholder,
        @ViewBuilder empty: () -> Empty,
        @ViewBuilder failure: () -> Failure,
        @ViewBuilder top: () -> Top,
        @ViewBuilder bottom: () -> Bottom,
        @ViewBuilder banners: () -> Banners = { EmptyView() },
        @ViewBuilder backdrop: () -> Backdrop = { EmptyView() }
    ) {
        self.phase = phase
        self.loggedPhase = loggedPhase ?? phase
        self.refresh = refresh
        self.topBarScrolling = topBarScrolling
        self.content = content
        self.placeholder = placeholder
        self.empty = empty()
        self.failure = failure()
        self.top = top()
        self.bottom = bottom()
        self.banners = banners()
        self.backdrop = backdrop()
    }

    var body: some View {
        TemplateScreen(Events.self, loggedPhase: loggedPhase, refresh: refresh) { arrangement in
            phaseContent(arrangement)
        } top: { arrangement in
            if topBarPlace(in: arrangement) == .pinned {
                top
            }
        } bottom: {
            bottom
        } bars: {
            if case .offline(let lastUpdated) = loggedPhase {
                TemplateOfflineBar(lastUpdated: lastUpdated)
            }
            // Styled before the screen's slot reads them: SwiftUI gives nothing set on the parts it read to the views
            // in them, so a style set there would leave each banner a card.
            banners.bannerStyle(.bar)
        } backdrop: {
            backdrop
        }
    }

    @ViewBuilder
    private func phaseContent(_ arrangement: TemplateArrangement) -> some View {
        switch phase {
        case .loading:
            TemplateSlot(columnBar(in: arrangement)) { bar in
                // The bar scrolls away, so large words never take the screen; the placeholders fill it under the bar.
                ScrollView {
                    VStack(spacing: 0) {
                        TemplateColumnBar(parts: bar)
                            .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                        placeholderBlocks(arrangement)
                            .containerRelativeFrame(.vertical, alignment: .top)
                    }
                }
            } otherwise: {
                placeholderBlocks(arrangement)
            }
        case .loaded, .offline:
            content(arrangement)
        case .empty:
            centred(empty, in: arrangement)
        case .failed:
            centred(failure, in: arrangement)
        }
    }

    /// Where the template's top bar goes in `arrangement`, in the phase drawn.
    private func topBarPlace(in arrangement: TemplateArrangement) -> TemplateFrameLook.TopBarPlace {
        TemplateFrameLook.topBarPlace(in: phase, arrangement: arrangement, scrolling: topBarScrolling)
    }

    /// The template's top bar where the frame draws it at the top of its own column in `arrangement`; nothing
    /// elsewhere.
    @ViewBuilder
    private func columnBar(in arrangement: TemplateArrangement) -> some View {
        if topBarPlace(in: arrangement) == .column {
            top
        }
    }

    /// The template's placeholders, as blocks, from the top of the room they're given, cut at its foot.
    private func placeholderBlocks(_ arrangement: TemplateArrangement) -> some View {
        // No less than nothing high, so the frame is the room given: with no least height it'd take the height of
        // placeholders taller than the room, and cut them below the screen's foot.
        placeholder(arrangement)
            .skeleton(true)
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
    }

    /// The app's empty or failure content, `appContent`, in the middle of a scroll view, under the template's top bar
    /// where the frame draws it at the top of its own column.
    private func centred(_ appContent: some View, in arrangement: TemplateArrangement) -> some View {
        TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
            VStack(spacing: 0) {
                TemplateSlot(columnBar(in: arrangement)) { bar in
                    TemplateColumnBar(parts: bar)
                }
                appContent
            }
        }
    }
}

/// The template's top bar at the top of the frame's own column, while none of the template's content shows at a text
/// size where the bar doesn't pin: its parts one under another, with the room a pinned bar keeps above and below them,
/// on the screen's background, scrolling with what follows.
private struct TemplateColumnBar: View {
    let parts: SubviewsCollection

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            parts
        }
        .padding(.vertical, theme.spacing.small)
        .frame(maxWidth: .infinity)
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

/// Offers pull to refresh where the app gives a refresh, writing each pull before the refresh runs.
///
/// Whether there's a refresh is part of the screen's structure: a refresh that comes and goes would make SwiftUI draw
/// the screen anew, losing its scroll position and state, so the templates ask the app to keep it given, or nil, for
/// the screen's life, and to pause it inside its own closure.
struct TemplateRefresh<Events: TemplateEvents>: ViewModifier {
    let refresh: (@MainActor () async -> Void)?

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        if let refresh {
            content.refreshable {
                await Self.pull(refresh, events: Events(log: log))
            }
        } else {
            content
        }
    }

    /// A pull to refresh: writes it to `events`, then runs the app's `refresh`, which the system's indicator waits
    /// on. What the template's pull runs, and what a test pulls through.
    static func pull(_ refresh: @MainActor () async -> Void, events: Events) async {
        events.refreshPulled()
        await refresh()
    }
}

/// The main column and, where it fits and the template has something to put there, a side column at `sideEdge`, each
/// a container VoiceOver reads in turn: the side column holds what a template moves beside its content on a wide
/// screen, such as a summary or a gallery, in a scroll view of its own.
///
/// The one owner of a template's columns. It tells whether the side column shows by what the app put in it, so a slot
/// left empty, or filled with an `if` that's false, takes no room. It draws the margin at the screen's edges and the
/// gutter between the columns, and hands the main column where its content sits, from the arrangement.
struct TemplateColumns<Main: View, Side: View>: View {
    private let arrangement: TemplateArrangement
    private let sideEdge: HorizontalEdge
    private let main: (TemplateMainColumn) -> Main
    private let side: Side

    /// The columns in `arrangement`, with the side column at `sideEdge` where the arrangement fits one and `side`
    /// holds something.
    init(
        _ arrangement: TemplateArrangement,
        sideEdge: HorizontalEdge,
        @ViewBuilder main: @escaping (TemplateMainColumn) -> Main,
        @ViewBuilder side: () -> Side
    ) {
        self.arrangement = arrangement
        self.sideEdge = sideEdge
        self.main = main
        self.side = side()
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Group(subviews: side) { parts in
            let showsSide = arrangement.fitsSideColumn && !parts.isEmpty
            HStack(alignment: .top, spacing: 0) {
                if showsSide, sideEdge == .leading {
                    sideColumn(parts)
                }
                main(arrangement.mainColumn(besideSideColumnAt: showsSide ? sideEdge : nil))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .viewAccessibility(TemplateFrameLook.column)
                if showsSide, sideEdge == .trailing {
                    sideColumn(parts)
                }
            }
        }
    }

    /// The side column: the app's parts one under another in a scroll view, the side column's width, at the margin
    /// from the screen's edge.
    private func sideColumn(_ parts: SubviewsCollection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                parts
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, theme.spacing.large)
        }
        .frame(width: arrangement.sideColumnWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(sideEdge == .leading ? .leading : .trailing, arrangement.margin)
        .viewAccessibility(TemplateFrameLook.column)
    }
}

/// A template's slot drawn by what the app put in it: `content`, given the slot's parts, where it holds something, and
/// where the slot is empty, as a slot the app left out or filled with an `if` that's false, what the template draws
/// in its place, such as the kit's own label: nothing by default.
///
/// The one owner of how a template tells an empty slot: by what the slot holds, not by its type. Where a slot only
/// turns a value, such as a toolbar's item (``TemplateToolbarSlot``) or a stage's scrim over its media
/// (``TemplateStage``), it's read the same way, with no branch, so the views around it keep their state.
struct TemplateSlot<Slot: View, Content: View, Otherwise: View>: View {
    private let slot: Slot
    private let content: (SubviewsCollection) -> Content
    private let otherwise: Otherwise

    /// `slot`, drawn by `content` where it holds something, and `otherwise` where it's empty.
    init(
        _ slot: Slot,
        @ViewBuilder content: @escaping (SubviewsCollection) -> Content,
        @ViewBuilder otherwise: () -> Otherwise
    ) {
        self.slot = slot
        self.content = content
        self.otherwise = otherwise()
    }

    var body: some View {
        // A slot left out is an `EmptyView`: nothing to look into.
        if Slot.self == EmptyView.self {
            otherwise
        } else {
            Group(subviews: slot) { parts in
                if parts.isEmpty {
                    otherwise
                } else {
                    content(parts)
                }
            }
        }
    }
}

extension TemplateSlot where Otherwise == EmptyView {
    /// `slot`, drawn by `content` where it holds something, and nothing where it's empty.
    init(_ slot: Slot, @ViewBuilder content: @escaping (SubviewsCollection) -> Content) {
        self.init(slot, content: content) {
            EmptyView()
        }
    }
}
