import NamusKitCore
import SwiftUI

/// The frame every template is drawn in: the one owner of what templates share, so each template only arranges its
/// own slots.
///
/// It reads the width it's given and the system's size class, and hands the template a ``TemplateArrangement`` from
/// the theme's ``Theme/Layout``. It draws the phase: the template's placeholders while loading, shown as one
/// "Loading" element; the template's content when loaded; the app's empty and failure content, in the middle of a
/// scroll view, so a pull to refresh still reaches them; and while offline, the content kept under a bar that says
/// so. It pins the template's top bar, under the offline bar and any banners the app gives, drawn as bars as the
/// offline bar is, and the app's bottom bar in the safe areas, so content scrolls under them with the system's scroll
/// edge effect, and draws the screen on the theme's background surface, or on the template's backdrop in its place,
/// such as a conversation's wallpaper, in every phase. The content is given the room the bars leave, so a bar on top
/// never pushes its foot off the screen. A top bar or banners the template leaves empty, or fills with an `if` that's
/// false, pin nothing. Given the app's refresh, it offers pull to refresh: the refresh must stay given, or stay nil,
/// for the screen's life, as the pull is part of the screen's structure.
///
/// It writes the shared entries through `Events`, under the template's category: the phase as it appears, changes and
/// goes, a failure shown, a pull to refresh. The phase it writes is the one it draws, unless the template gives
/// another: one that draws phases of its own making, such as a search's steps, writes the screen's phase at notice and
/// those steps itself, at debug. VoiceOver reads it as a container of the template's parts.
struct TemplateFrame<
    Events: TemplateEvents, Content: View, Placeholder: View, Empty: View, Failure: View, Top: View, Bottom: View,
    Banners: View, Backdrop: View
>: View {
    private let phase: ContentPhase
    private let loggedPhase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let content: (TemplateArrangement) -> Content
    private let placeholder: (TemplateArrangement) -> Placeholder
    private let empty: Empty
    private let failure: Failure
    private let top: (TemplateArrangement) -> Top
    private let bottom: Bottom
    private let banners: Banners
    private let backdrop: Backdrop

    /// A frame drawing `phase`, writing through `events`.
    ///
    /// - Parameters:
    ///   - events: The template's events, which give its category.
    ///   - phase: What the content is doing: the phase drawn.
    ///   - loggedPhase: The phase written to the log; nil, the default, for `phase`.
    ///   - refresh: The app's refresh, which a pull to refresh runs; nil for none. Given or nil for the screen's life.
    ///   - content: The template's content, laid out in the arrangement given.
    ///   - placeholder: What stands for the content while it loads, as blocks.
    ///   - empty: The app's content for nothing to show.
    ///   - failure: The app's content for a failure.
    ///   - top: The template's pinned top bar; none where it's empty.
    ///   - bottom: The app's pinned bottom bar, which draws its own surface, as an action bar does.
    ///   - banners: The app's banners, drawn as bars under the offline bar; none by default.
    ///   - backdrop: What the screen is drawn on in place of the theme's background surface, such as a wallpaper;
    ///     none by default, for the surface.
    init(
        _ events: Events.Type,
        phase: ContentPhase,
        loggedPhase: ContentPhase? = nil,
        refresh: (@MainActor () async -> Void)?,
        @ViewBuilder content: @escaping (TemplateArrangement) -> Content,
        @ViewBuilder placeholder: @escaping (TemplateArrangement) -> Placeholder,
        @ViewBuilder empty: () -> Empty,
        @ViewBuilder failure: () -> Failure,
        @ViewBuilder top: @escaping (TemplateArrangement) -> Top,
        @ViewBuilder bottom: () -> Bottom,
        @ViewBuilder banners: () -> Banners = { EmptyView() },
        @ViewBuilder backdrop: () -> Backdrop = { EmptyView() }
    ) {
        self.phase = phase
        self.loggedPhase = loggedPhase ?? phase
        self.refresh = refresh
        self.content = content
        self.placeholder = placeholder
        self.empty = empty()
        self.failure = failure()
        self.top = top
        self.bottom = bottom()
        self.banners = banners()
        self.backdrop = backdrop()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        GeometryReader { proxy in
            let arrangement = TemplateArrangement(
                width: proxy.size.width,
                sizeClass: sizeClass,
                layout: theme.layout,
                stacksContent: theme.stacksContent
            )
            phaseContent(arrangement)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .safeAreaBar(edge: .top, spacing: 0) {
                    TemplateTopBar(phase: phase, margin: arrangement.margin, banners: banners) {
                        top(arrangement)
                    }
                }
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    // Never a bare `EmptyView`: a bar of one leaves the content nothing to draw in.
                    VStack(spacing: 0) {
                        bottom
                    }
                }
        }
        .background {
            TemplateBackground(backdrop: backdrop)
        }
        .modifier(TemplateRefresh<Events>(refresh: refresh))
        .viewAccessibility(TemplateFrameLook.frame)
        .logsShowing(loggedPhase.kind, as: Events.self)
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
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                empty
            }
        case .failed:
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                failure
            }
        }
    }
}

/// The frame's pinned top bar: the offline bar while offline; the app's banners, as bars across the screen, each on
/// its own surface, as the offline bar is; then the template's own bar, such as its filters, at the margins on the
/// theme's bar surface, where the template put something in it.
private struct TemplateTopBar<Banners: View, Top: View>: View {
    let phase: ContentPhase
    let margin: CGFloat
    let banners: Banners
    @ViewBuilder let top: Top

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            if case .offline(let lastUpdated) = phase {
                TemplateOfflineBar(lastUpdated: lastUpdated)
            }
            if Banners.self != EmptyView.self {
                // Styled before the slot reads them: SwiftUI gives nothing set on the parts it read to the views in
                // them, so a style set there would leave each banner a card.
                TemplateSlot(banners.bannerStyle(.bar)) { parts in
                    VStack(spacing: 0) {
                        parts
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            TemplateSlot(top) { parts in
                VStack(spacing: 0) {
                    parts
                }
                .safeAreaPadding(.horizontal, margin)
                .padding(.vertical, theme.spacing.small)
                .frame(maxWidth: .infinity)
                .surface(.bar)
            }
        }
    }
}

/// What the frame draws the screen on: the template's backdrop, such as a conversation's wallpaper, where it gives one,
/// in place of the theme's background surface, as a screen has one background; else the surface. Either reaches under
/// the safe areas.
private struct TemplateBackground<Backdrop: View>: View {
    let backdrop: Backdrop

    var body: some View {
        // A backdrop left out is an `EmptyView`: nothing to look into.
        if Backdrop.self == EmptyView.self {
            surface
        } else {
            Group(subviews: backdrop) { parts in
                if parts.isEmpty {
                    surface
                } else {
                    ZStack {
                        parts
                    }
                    .ignoresSafeArea()
                }
            }
        }
    }

    private var surface: some View {
        Color.clear
            .surface(.background, extendingInto: .all)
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

/// A template's slot drawn only where the app put something in it: `content`, given the slot's parts, or nothing
/// where the slot is empty, as a slot the app left out or filled with an `if` that's false.
///
/// The one owner of how a template tells an empty slot: by what the slot holds, not by its type.
struct TemplateSlot<Slot: View, Content: View>: View {
    private let slot: Slot
    private let content: (SubviewsCollection) -> Content

    /// `slot`, drawn by `content` where it holds something.
    init(_ slot: Slot, @ViewBuilder content: @escaping (SubviewsCollection) -> Content) {
        self.slot = slot
        self.content = content
    }

    var body: some View {
        // A slot left out is an `EmptyView`: nothing to look into.
        if Slot.self != EmptyView.self {
            Group(subviews: slot) { parts in
                if !parts.isEmpty {
                    content(parts)
                }
            }
        }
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
