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
/// It writes, through `Events`, under the template's category, the phase it's given as the screen appears, changes
/// and goes: loaded, for a template that always draws its content. VoiceOver reads it as a container of the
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
            // One view, whatever the template draws: content that switches what it draws, as the frame's phases do,
            // would otherwise take the bars with it, so they'd be drawn anew, and a banner shown and announced again.
            ZStack(alignment: .top) {
                content(arrangement)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaBar(edge: .top, spacing: 0) {
                TemplateTopBar(margin: arrangement.margin, bars: bars) {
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
}

/// The screen's pinned top bar: the bars it's given, across the screen, each on its own surface, such as the frame's
/// offline bar and an app's banners; then the template's own bar, such as its filters, at the margins on the theme's
/// bar surface, where the template put something in it.
private struct TemplateTopBar<Bars: View, Top: View>: View {
    let margin: CGFloat
    let bars: Bars
    @ViewBuilder let top: Top

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            TemplateSlot(bars) { parts in
                VStack(spacing: 0) {
                    parts
                }
                .frame(maxWidth: .infinity)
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
