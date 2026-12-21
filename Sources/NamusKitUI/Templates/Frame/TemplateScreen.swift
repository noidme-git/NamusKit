import SwiftUI

/// The screen every template is drawn on: the one owner of what a template's screen shares, whatever its content
/// does, so each template only arranges its own slots.
///
/// It reads the width it's given and the system's size class, and hands the template a ``TemplateArrangement`` from
/// the theme's ``Theme/Layout``. It pins the bars it's given across the top, each on its own surface, such as the
/// frame's offline bar and an app's banners, then the template's top bar, at the margins on the theme's bar surface,
/// and the app's bottom bar, in the safe areas, so content scrolls under them with the system's scroll edge effect. It
/// draws the screen on the theme's background surface, or on the template's backdrop in its place, such as a
/// conversation's wallpaper. The content is given the room the bars leave, so a bar on top never pushes its foot off
/// the screen. It draws the content as one view, so the bars keep their identity, and their state, whatever the content
/// does: a template that switches what it draws, as the frame does between phases, never draws them anew, so a banner
/// isn't shown and announced again, and filters keep what people were doing in them. Bars, a top bar or a backdrop the
/// template leaves empty, or fills with an `if` that's false, take no room. Given the app's refresh, it offers pull to
/// refresh: the refresh must stay given, or stay nil, for the screen's life, as the pull is part of the screen's
/// structure.
///
/// Where the app marks parts of the top bar with ``SwiftUI/View/foldsOnScroll()``, the screen reads the scroll of its
/// content and folds them as people scroll down, and brings them back as they scroll up; where it marks a view of the
/// content with ``SwiftUI/View/revealsBarOnceScrolledPast()``, it holds the bottom bar back until that view has
/// scrolled away. Neither moves under Reduce Motion or with VoiceOver: the parts stay and the bar shows.
///
/// It writes, through `Events`, under the template's category, the phase it's given as the screen appears, changes
/// and goes: loaded, for a template that always draws its content; and at debug the fold as it changes and the held
/// bar as it comes in. VoiceOver reads it as a container of the
/// template's parts. A template whose content loads, and so has a phase to draw, is drawn in a ``TemplateFrame``,
/// which draws on one.
struct TemplateScreen<
    Events: TemplateEvents, Content: View, Top: View, Bottom: View, Bars: View, Backdrop: View
>: View {
    private let loggedPhase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let content: (TemplateArrangement) -> Content
    private let top: (TemplateArrangement) -> Top
    private let bottom: Bottom
    private let bars: Bars
    private let backdrop: Backdrop

    /// A screen writing through `events`.
    ///
    /// - Parameters:
    ///   - events: The template's events, which give its category.
    ///   - loggedPhase: The phase written to the log: loaded, the default, for a template that always draws its
    ///     content.
    ///   - refresh: The app's refresh, which a pull to refresh runs; nil, the default, for none. Given or nil for the
    ///     screen's life.
    ///   - content: The template's content, laid out in the arrangement given.
    ///   - top: The template's pinned top bar; none where it's empty, as by default.
    ///   - bottom: The app's pinned bottom bar, which draws its own surface, as an action bar does; none by default.
    ///   - bars: The bars pinned across the top, over the top bar, each drawing its own surface, such as the frame's
    ///     offline bar and an app's banners; none by default.
    ///   - backdrop: What the screen is drawn on in place of the theme's background surface, such as a wallpaper;
    ///     none by default, for the surface.
    init(
        _ events: Events.Type,
        loggedPhase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder content: @escaping (TemplateArrangement) -> Content,
        @ViewBuilder top: @escaping (TemplateArrangement) -> Top = { _ in EmptyView() },
        @ViewBuilder bottom: () -> Bottom = { EmptyView() },
        @ViewBuilder bars: () -> Bars = { EmptyView() },
        @ViewBuilder backdrop: () -> Backdrop = { EmptyView() }
    ) {
        self.loggedPhase = loggedPhase
        self.refresh = refresh
        self.content = content
        self.top = top
        self.bottom = bottom()
        self.bars = bars()
        self.backdrop = backdrop()
    }

    /// Whether the top bar's folding parts are folded, as the content's scroll last left them.
    @State private var isFolded = false
    /// How tall the top bar's folding parts are while they show.
    @State private var foldingHeight: CGFloat = 0
    /// The markers in the content that hold the bottom bar back, which reach it through the environment from any depth.
    @State private var barHolds = TemplateBarHolds()

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @EnvironmentLog private var log

    var body: some View {
        let chromeMoves = TemplateChromeLook.moves(motion: theme.motion, isVoiceOverRunning: isVoiceOverRunning)
        let showsBar = TemplateChromeLook.showsBar(isHeld: barHolds.isHeld, chromeMoves: chromeMoves)
        let showsFolded = isFolded && chromeMoves
        GeometryReader { proxy in
            let arrangement = TemplateArrangement(
                width: proxy.size.width,
                sizeClass: sizeClass,
                layout: theme.layout,
                stacksContent: theme.stacksContent
            )
            // The top bar's parts are read first, so the screen knows whether any folds before it draws the content.
            Group(subviews: top(arrangement)) { topParts in
                // One view, whatever the template draws: content that switches what it draws, as the frame's phases
                // do, would otherwise take the bars with it, so they'd be drawn anew, and a banner shown and announced
                // again.
                ZStack(alignment: .top) {
                    content(arrangement)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.templateBarHolds, barHolds)
                .modifier(TemplateFoldReader(
                    isOn: topParts.contains { $0.containerValues.foldsOnScroll },
                    travel: theme.spacing.xLarge,
                    foldingHeight: foldingHeight,
                    isFolded: $isFolded
                ))
                .safeAreaBar(edge: .top, spacing: 0) {
                    TemplateTopBar(margin: arrangement.margin, bars: bars, parts: topParts, isFolded: showsFolded)
                        .onPreferenceChange(TemplateFoldingHeight.self) { height in
                            foldingHeight = height
                        }
                }
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    // Never a bare `EmptyView`: a bar of one leaves the content nothing to draw in.
                    VStack(spacing: 0) {
                        if showsBar {
                            bottom
                                .motionTransition(.move(edge: .bottom))
                        }
                    }
                    .motion(.standard, value: showsBar)
                }
            }
        }
        .background {
            TemplateBackground(backdrop: backdrop)
        }
        .modifier(TemplateRefresh<Events>(refresh: refresh))
        .viewAccessibility(TemplateFrameLook.frame)
        .logsShowing(loggedPhase.kind, as: Events.self)
        .onChange(of: showsFolded) { _, isFolded in
            Events(log: log).chrome(isFolded: isFolded)
        }
        .onChange(of: showsBar) { _, isShown in
            if isShown {
                Events(log: log).barShown()
            }
        }
    }
}

/// The screen's pinned top bar: the bars it's given, across the screen, each on its own surface, such as the frame's
/// offline bar and an app's banners; then the template's own bar, such as its filters, at the margins on the theme's
/// bar surface, where the template put something in it, its folding parts folded while `isFolded`.
private struct TemplateTopBar<Bars: View>: View {
    let margin: CGFloat
    let bars: Bars
    let parts: SubviewsCollection
    let isFolded: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            TemplateSlot(bars) { parts in
                VStack(spacing: 0) {
                    parts
                }
                .frame(maxWidth: .infinity)
            }
            if !parts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(parts) { part in
                        if part.containerValues.foldsOnScroll {
                            part.modifier(TemplateFoldingPart(isFolded: isFolded))
                        } else {
                            part
                        }
                    }
                }
                .motion(.standard, value: isFolded)
                .safeAreaPadding(.horizontal, margin)
                .padding(.vertical, theme.spacing.small)
                .frame(maxWidth: .infinity)
                .surface(.bar)
            }
        }
    }
}

/// What the screen is drawn on: the template's backdrop, such as a conversation's wallpaper, where it gives one, in
/// place of the theme's background surface, as a screen has one background; else the surface. Either reaches under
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
