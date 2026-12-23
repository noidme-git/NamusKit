import NamusKitCore
import SwiftUI

/// Pages a person swipes between, one at a time, with a ``PageIndicator`` under them that shows which one: a product's
/// photos, an app's banners, the photos on a profile.
///
/// The app gives the pages' data, each element with an identity that outlives its place, and a page for each; the
/// carousel lays each page across its whole width and settles on one page at a time. The selection is the current
/// page's index, from 0, and moves both ways: a person's swipe, or a tap on the indicator, changes it, and a change the
/// app makes scrolls to that page in the theme's motion. One outside the pages shows as the nearest end. When the app
/// adds or removes pages, it stays on the page it showed, by its identity, and the selection follows that page to its
/// new index. Where the app also moves the selection in that change, it shows the selection's page and leaves the
/// selection as the app set it. Where the page it showed is gone, it shows the selection's page, without motion.
///
/// It moves on by itself only where the app asks, with `autoAdvance`: after each interval on the view's clock, to the
/// next page, and from the last to the first, in the theme's motion. A Pause button then shows at the indicator's
/// leading end, and Play once the pages stop. They stop for good, until Play, once a person pauses them, swipes them or
/// moves the indicator. They never move under Reduce Motion or while VoiceOver or Switch Control runs, which show no
/// button. They wait while less than half of the carousel shows in its scroll view, while another screen is pushed
/// over it or another tab is chosen, and while its scene isn't the active one, such as with the app in the background;
/// a sheet over part of it doesn't stop them. Drawn outside any scene, as into an image, they stay still.
///
/// ```swift
/// @State private var photo = 0
///
/// Carousel("Photos", product.photos, selection: $photo) { photo in
///     LoadedImage(photo)
/// }
/// .aspectRatio(1, contentMode: .fit)
/// ```
///
/// - States: one page, which shows no indicator, or many; dots, or segments that fill as a page plays; where it moves
///   on by itself, playing, paused, stopped by a person, or held still by a setting; a photo in view zoomed in.
/// - Interactions: a swipe across the pages; a tap, a drag or the arrow keys on the indicator, which mirror in
///   right-to-left languages, where the first page is on the right; Pause and Play, where it moves on by itself. While
///   the page in view holds a ``ZoomableImage`` zoomed in, a swipe doesn't page, so a drag moves the photo, and the
///   indicator still moves on. Once the scroll comes to rest on another page, the photo it left is back at fitting,
///   off screen, so a person who comes back to it finds it whole.
///
/// VoiceOver reads the carousel as a group named by its title: the Pause or Play button first, where there's one, then
/// the current page alone, then the indicator, "Page, 2 of 6", which a swipe up or down moves to the next page or the
/// one before. The space between the pages and the indicator comes from ``CarouselTokens``.
///
/// It writes to the log under "ui.carousel": at debug each page it comes to rest on, and at info each page a person
/// swiped to. Where it moves on by itself, it writes at debug each change in whether it does, with why not, a person's
/// stop or a setting, never which setting; and at info each Pause and Play. It writes page indexes, never what's on
/// them; the indicator and the button write their own taps.
///
/// Don't use it for steps a person must take in order: that's ``StepProgress`` over the steps. Don't use it to hide
/// choices a person needs to compare side by side.
///
/// - Made of: the pages in a horizontal paging `ScrollView`, a ``PageIndicator``, and, where it moves on by itself, an
///   ``IconButton`` to pause and play it.
/// - Used by: ``MediaViewer``, ``ProductGallery``, ``ProfilePhotoGallery``, and an app's photo galleries, banners and
///   profile photos.
public struct Carousel<Data: RandomAccessCollection, Page: View>: View where Data.Element: Identifiable {
    private let title: Text
    private let data: Data
    private let selection: Binding<Int>
    private let style: PageIndicator.Style
    private let autoAdvance: Duration?
    private let page: (Data.Element) -> Page

    /// Creates a carousel titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the pages are, such as "Photos": VoiceOver's name for them.
    ///   - data: The pages' data, in the order they show.
    ///   - selection: The current page's index, from 0.
    ///   - style: How the indicator draws the pages: dots, the default, or segments.
    ///   - autoAdvance: How long each page shows before the next comes by itself; nil, the default, for pages that
    ///     move only as a person moves them.
    ///   - page: The page for an element.
    public init(
        _ titleKey: LocalizedStringKey,
        _ data: Data,
        selection: Binding<Int>,
        style: PageIndicator.Style = .dots,
        autoAdvance: Duration? = nil,
        @ViewBuilder page: @escaping (Data.Element) -> Page
    ) {
        self.init(Text(titleKey), data, selection: selection, style: style, autoAdvance: autoAdvance, page: page)
    }

    /// Creates a carousel titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        _ data: Data,
        selection: Binding<Int>,
        style: PageIndicator.Style = .dots,
        autoAdvance: Duration? = nil,
        @ViewBuilder page: @escaping (Data.Element) -> Page
    ) {
        self.init(Text(titleResource), data, selection: selection, style: style, autoAdvance: autoAdvance, page: page)
    }

    /// Creates a carousel titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        _ data: Data,
        selection: Binding<Int>,
        style: PageIndicator.Style = .dots,
        autoAdvance: Duration? = nil,
        @ViewBuilder page: @escaping (Data.Element) -> Page
    ) {
        self.init(Text(title), data, selection: selection, style: style, autoAdvance: autoAdvance, page: page)
    }

    /// Creates a carousel titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the pages are: VoiceOver's name for them.
    ///   - data: The pages' data, in the order they show.
    ///   - selection: The current page's index, from 0.
    ///   - style: How the indicator draws the pages: dots, the default, or segments.
    ///   - autoAdvance: How long each page shows before the next comes by itself; nil, the default, for pages that
    ///     move only as a person moves them.
    ///   - page: The page for an element.
    public init(
        _ title: Text,
        _ data: Data,
        selection: Binding<Int>,
        style: PageIndicator.Style = .dots,
        autoAdvance: Duration? = nil,
        @ViewBuilder page: @escaping (Data.Element) -> Page
    ) {
        self.title = title
        self.data = data
        self.selection = selection
        self.style = style
        self.autoAdvance = autoAdvance
        self.page = page
        let shown = CarouselLook.shown(selection.wrappedValue, count: data.count)
        _position = State(initialValue: data.dropFirst(shown).first?.id)
        _scroll = State(initialValue: CarouselScroll(settledPage: shown))
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.viewClock) private var clock
    @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentLog private var log
    /// What stopped the pages moving on by themselves, where a person did: kept until they play them again.
    @State private var stop: CarouselStop?
    /// Whether at least half of the carousel shows in the scroll view around it: so until that scroll view says not.
    @State private var isInView = true
    /// The identity of the page the scroll shows. Seeded once, from the selection the carousel is first given: after
    /// that, a change of the selection scrolls to its page, and a change of the pages keeps the page it showed.
    @State private var position: Data.Element.ID?
    /// The page the scroll last came to rest on, and whether a person is moving it. Seeded once, as `position` is.
    @State private var scroll: CarouselScroll
    /// The pages whose photos are zoomed in, by their identity, as they tell: the one in view among them stops the
    /// paging, so a drag moves its photo. Another is the one the scroll is leaving, until it rests off it.
    @State private var zoomedPages: Set<Data.Element.ID> = []

    /// The pages and the indicator.
    public var body: some View {
        let ids = data.map(\.id)
        let shown = CarouselLook.shown(selection.wrappedValue, count: ids.count)
        let advance = CarouselLook.advance(
            interval: autoAdvance,
            count: ids.count,
            stop: stop,
            reducesMotion: theme.settings.reducesMotion,
            isAssistiveTechnologyRunning: isAssistiveTechnologyRunning
        )
        let timer = CarouselLook.timer(
            page: shown,
            count: ids.count,
            interval: autoAdvance,
            advance: advance,
            isShowing: CarouselLook.isShowing(isInView: isInView, scenePhase: scenePhase)
        )
        let stopsPaging = CarouselLook.stopsPaging(shown: shown, in: ids, zoomed: zoomedPages)
        VStack(spacing: theme.components.carousel.spacing(in: theme)) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(data.enumerated()), id: \.element.id) { index, element in
                        page(element)
                            .containerRelativeFrame(.horizontal)
                            .viewAccessibility(CarouselLook.pageAccessibility(isCurrent: index == shown))
                            .modifier(CarouselPageZoom(
                                id: element.id,
                                isInView: CarouselLook.isInView(index, shown: shown, settledPage: scroll.settledPage)
                            ))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $position)
            // Stops only: a view around it that stops the paging too, as a viewer over a turntable does, keeps it so.
            .scrollDisabled(stopsPaging)
            .onPreferenceChange(CarouselZoomedPagesKey<Data.Element.ID>.self) { zoomed in
                zoomedPages = zoomed
            }
            .onScrollPhaseChange { _, phase in
                let resting = CarouselLook.page(atRest: position, in: ids)
                let arrival = scroll.step(phase, restingOn: resting)
                if advance != nil, scroll.isPersonScrolling {
                    CarouselLook.stop(.swiped, $stop)
                }
                if let arrival {
                    CarouselLook.arrive(arrival, selection: selection, events: CarouselEvents(log: log))
                }
            }
            CarouselIndicatorRow(
                count: ids.count,
                selection: advance == nil ? selection : CarouselLook.indicatorSelection(selection, stop: $stop),
                style: style,
                isPlaying: CarouselLook.isPlaying(advance)
            ) {
                CarouselLook.togglePlaying($stop, events: CarouselEvents(log: log))
            }
        }
        .viewAccessibility(CarouselLook.accessibility(title: title))
        // The zoom of its page in view alone, for the views around it.
        .preference(key: ZoomedKey.self, value: stopsPaging)
        .onScrollVisibilityChange { isInView in
            self.isInView = isInView
        }
        .task(id: timer) {
            guard let interval = timer.interval else { return }
            if await CarouselLook.waitToAdvance(interval, stopwatch: clock.stopwatch()) {
                selection.wrappedValue = CarouselLook.next(after: timer.page, count: timer.count)
            }
        }
        .onChange(of: advance, initial: true) { _, advance in
            if let advance {
                CarouselEvents(log: log).autoAdvance(advance)
            }
        }
        .onChange(of: shown) { _, shown in
            guard ids.indices.contains(shown), position != ids[shown] else { return }
            withAnimation(theme.motion.animation(.standard)) {
                position = ids[shown]
            }
        }
        .onChange(of: ids) { _, ids in
            let rest = CarouselLook.rest(
                in: ids,
                position: position,
                settledPage: scroll.settledPage,
                selection: selection.wrappedValue
            )
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                position = rest.position
            }
            scroll.settledPage = rest.page
            if let selected = rest.selection {
                selection.wrappedValue = selected
            }
        }
    }
}

/// A carousel's scroll as it moves: the page it last came to rest on, and whether a person is moving it.
struct CarouselScroll: Equatable {
    /// The page it last came to rest on.
    var settledPage: Int
    /// Whether a person is moving it, with a drag or the fling after one.
    var isPersonScrolling = false

    /// Follows the scroll into `phase`, resting on `page` among the pages, nil where its position names none: a
    /// person's drag or fling marks the scroll theirs, and the app's move doesn't; once it comes to rest, the page it
    /// came to, where that's another than the last, and whether a person moved it there.
    mutating func step(_ phase: ScrollPhase, restingOn page: Int?) -> CarouselArrival? {
        switch phase {
        case .tracking, .interacting, .decelerating:
            isPersonScrolling = true
            return nil
        case .animating:
            isPersonScrolling = false
            return nil
        case .idle:
            guard let page else { return nil }
            let arrival = page == settledPage ? nil : CarouselArrival(page: page, byPerson: isPersonScrolling)
            settledPage = page
            isPersonScrolling = false
            return arrival
        @unknown default:
            return nil
        }
    }
}

/// A page a carousel's scroll came to rest on, after another, and whether a person moved it there.
struct CarouselArrival: Equatable {
    /// The page's index.
    let page: Int
    /// Whether a person's swipe moved it there, rather than the app or the indicator.
    let byPerson: Bool
}

/// Where a carousel rests once the app changes its pages.
struct CarouselRest<ID: Hashable>: Equatable {
    /// The page's index.
    let page: Int
    /// The page's identity, which the scroll shows; nil without pages.
    let position: ID?
    /// The index the app's selection takes, where the page shown moved to another; nil to leave the selection as it
    /// is.
    let selection: Int?
}

/// Which page a carousel shows, what VoiceOver hears of it, and what coming to rest on a page does.
enum CarouselLook {
    /// `selection` kept within `count` pages: the nearest end for one outside them; 0 with none.
    static func shown(_ selection: Int, count: Int) -> Int {
        min(max(selection, 0), max(count - 1, 0))
    }

    /// The index of the page whose identity is `position` among `ids`; nil when the scroll rests on none of them.
    static func page<ID: Hashable>(atRest position: ID?, in ids: [ID]) -> Int? {
        position.flatMap { ids.firstIndex(of: $0) }
    }

    /// What coming to rest on another page does: selects it, and writes it, with a person's swipe at info.
    static func arrive(_ arrival: CarouselArrival, selection: Binding<Int>, events: CarouselEvents) {
        if selection.wrappedValue != arrival.page {
            selection.wrappedValue = arrival.page
        }
        events.settled(page: arrival.page)
        if arrival.byPerson {
            events.swiped(page: arrival.page)
        }
    }

    /// Where a carousel rests once its pages become `ids`, its scroll at `position`, having last come to rest on
    /// `settledPage`, and the app's selection at `selection`. Where the selection still names the page it rested on,
    /// on that page, by its identity, wherever it moved, the selection following it. Where the app moved the selection
    /// too, in the same change, or the page is gone, or none showed, on the selection's page, the nearest end for one
    /// outside the pages, the selection left as it is: so the result never hangs on which change SwiftUI hands over
    /// first.
    static func rest<ID: Hashable>(
        in ids: [ID],
        position: ID?,
        settledPage: Int,
        selection: Int
    ) -> CarouselRest<ID> {
        if selection == settledPage, let position, let page = ids.firstIndex(of: position) {
            return CarouselRest(page: page, position: position, selection: page == selection ? nil : page)
        }
        let page = shown(selection, count: ids.count)
        return CarouselRest(page: page, position: ids.indices.contains(page) ? ids[page] : nil, selection: nil)
    }

    /// What VoiceOver hears of the pages: a group named by `title`.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// What VoiceOver hears of a page: the current one as it's drawn, and none of the others, which the indicator
    /// reaches.
    static func pageAccessibility(isCurrent: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isCurrent)
    }
}

#Preview("Carousel") {
    @Previewable @State var page = 1
    let colours = [PreviewSwatch(id: "first"), PreviewSwatch(id: "second"), PreviewSwatch(id: "third")]
    ThemesPreview {
        Carousel(String("Photos"), colours, selection: $page) { swatch in
            Text(verbatim: swatch.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .surface(.card)
        }
        .frame(height: 160)
    }
}

/// A page of the preview.
private struct PreviewSwatch: Identifiable {
    let id: String
}
