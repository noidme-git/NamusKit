import NamusKitCore
import SwiftUI

/// Photos and videos shown full screen, one at a time: a person swipes between them, zooms into a photo, and reads who
/// sent it, when, and the words that came with it, with the app's actions on it under them.
///
/// The app gives the items, as ``MediaViewerItem``s, and the index of the one showing, which moves both ways: a swipe
/// or the page indicator changes it, and the app may set it. A photo is a ``ZoomableImage``; a video is the app's own
/// player, from `video`, or, without one, its frame as a photo; a hidden video, one the person may not see yet, shows
/// with its lock as a hidden photo does, never in the app's player. The background reaches under the status bar and
/// the home indicator. Over them, a bar at the top holds the X button, the item's author and date, and "View once" on
/// a view-once item; a bar at the bottom holds its caption, cut to a few lines with "Read more", and the app's
/// ``MediaViewerAction``s. A protected or a view-once item offers none of the actions that take it out of the app; a
/// view-once item shows alone, with no other a swipe away.
///
/// ```swift
/// .fullScreenCover(item: $viewing) { start in
///     MediaViewer(media, selection: $shown, actions: [forward, delete]) {
///         viewing = nil
///     } video: { item in
///         PlayerView(item.id)
///     }
/// }
/// ```
///
/// - States: the bars shown or hidden; a photo fitting or zoomed, which stops the paging so a drag moves the photo; a
///   video in the app's player; an open, a protected or a view-once item.
/// - Interactions: a swipe across the pages; a tap on the media hides the bars and shows them again; a pinch, a double
///   tap and a pan on a photo; a swipe down on a photo, the X button or VoiceOver's escape closes it; the actions'
///   buttons. The bars come and go in the theme's motion, a fade while Reduce Motion is on.
///
/// VoiceOver reads the top bar first, the X button, then the author and the date as one element and "View once" where
/// it is; then the pages, a group named "Photos and videos" holding the item showing, a photo adjustable to zoom, and
/// the page indicator, adjustable to change items; then the caption and the actions, each a button by its own name.
/// The bars never hide while VoiceOver or Switch Control runs, and VoiceOver's escape closes the viewer from anywhere.
/// The bars wrap their words at every text size and start at the leading edge, so they mirror in right-to-left
/// languages, as the pages do. Their padding and spacing come from ``MediaViewerTokens``.
///
/// It writes to the log under "ui.media-viewer": at notice that it showed, with the index and the count, and how a
/// person closed it, the X button, the picture or VoiceOver's escape; at info each tap that hid or showed the bars and
/// each action tapped, by its kind and index; at debug each page it came to rest on. Its pages, photos and caption
/// write their own. Never an item's words, its identifier or what it shows.
///
/// Don't use it for a photo that stays in its place in a screen: that's a ``ZoomableImage`` on its own, or a
/// ``ProductGallery``'s pages. It plays no video itself: the app's player does, in its slot.
///
/// - Made of: a ``Carousel`` of ``ZoomableImage`` pages or the app's player; bars on the theme's bar surface, with an
///   ``IconButton`` to close, the author in a text role, a ``TimestampText``, an ``Icon`` with "View once", an
///   ``ExpandableText`` caption, and the app's actions as ``IconButton``s.
/// - Used by: ``ProductGallery``'s and ``ReviewRow``'s photos shown full screen, and an app's photo and video viewers.
public struct MediaViewer<Video: View>: View {
    private let items: [MediaViewerItem]
    private let selection: Binding<Int>
    private let actions: [MediaViewerAction]
    private let onDismiss: () -> Void
    private let video: (MediaViewerItem) -> Video

    /// Creates a media viewer whose videos play in the app's own player.
    ///
    /// - Parameters:
    ///   - items: The photos and videos, in the order a person swipes through them.
    ///   - selection: The index of the one showing, from 0.
    ///   - actions: What a person can do with the item showing, in the bottom bar's order; none by default.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes a photo down or uses VoiceOver's
    ///     escape.
    ///   - video: The app's player for a video item, which plays it as the app plays videos.
    public init(
        _ items: [MediaViewerItem],
        selection: Binding<Int>,
        actions: [MediaViewerAction] = [],
        onDismiss: @escaping () -> Void,
        @ViewBuilder video: @escaping (MediaViewerItem) -> Video
    ) {
        self.items = items
        self.selection = selection
        self.actions = actions
        self.onDismiss = onDismiss
        self.video = video
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlRunning
    @EnvironmentLog private var log
    /// Whether a person left the bars showing: a tap on the media hides them and shows them again.
    @State private var isChromeShown = true
    /// Whether the photo showing is zoomed in, which stops the paging.
    @State private var isZoomed = false

    /// The pages, and the bars over them while they show.
    public var body: some View {
        let metrics = MediaViewerMetrics(theme.components.mediaViewer, in: theme)
        let events = MediaViewerEvents(log: log)
        let assistive = isVoiceOverRunning || isSwitchControlRunning
        let showsChrome = MediaViewerLook.showsChrome(isChromeShown, assistiveTechnologyRuns: assistive)
        let index = CarouselLook.shown(selection.wrappedValue, count: items.count)
        let pages = MediaViewerLook.pages(items, showing: index)
        let current = items.indices.contains(index) ? items[index] : nil
        let offered = actions.filter { action in
            current.map { MediaViewerLook.offers(action.kind, on: $0.access) } ?? false
        }
        VStack(spacing: 0) {
            if showsChrome, let current {
                MediaViewerTopBar(item: current, metrics: metrics) {
                    MediaViewerLook.dismiss(.closeButton, events: events, onDismiss: onDismiss)
                }
                .motionTransition(.opacity)
            }
            Carousel(
                Text(MediaViewerLook.titleWords),
                pages,
                selection: pages.count == items.count ? selection : .constant(0)
            ) { item in
                MediaViewerPage(item: item, playsVideo: Video.self != EmptyView.self, video: video) {
                    MediaViewerLook.dismiss(.picture, events: events, onDismiss: onDismiss)
                } tap: {
                    MediaViewerLook.toggleChrome($isChromeShown, assistiveTechnologyRuns: assistive, events: events)
                }
            }
            .scrollDisabled(isZoomed)
            .onZoomChange { isZoomed = $0 }
            .frame(maxHeight: .infinity)
            if showsChrome, let current, current.caption != nil || !offered.isEmpty {
                MediaViewerBottomBar(item: current, index: index, actions: offered, metrics: metrics, events: events)
                    .motionTransition(.opacity)
            }
        }
        .motion(.standard, value: showsChrome)
        // Under the status bar and the home indicator too, so the presenter's background never shows as a band.
        .surface(.background, extendingInto: .all)
        .viewAccessibility(MediaViewerLook.accessibility) { (_: MediaViewerLook.Action) in
            MediaViewerLook.dismiss(.escape, events: events, onDismiss: onDismiss)
        }
        .onAppear {
            events.shown(index: index, count: items.count)
        }
        .onChange(of: index) { _, index in
            events.page(index: index)
        }
    }
}

extension MediaViewer where Video == EmptyView {
    /// Creates a media viewer that shows a video's frame as a photo, for an app that plays videos elsewhere or not at
    /// all.
    ///
    /// - Parameters:
    ///   - items: The photos and videos, in the order a person swipes through them.
    ///   - selection: The index of the one showing, from 0.
    ///   - actions: What a person can do with the item showing, in the bottom bar's order; none by default.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes a photo down or uses VoiceOver's
    ///     escape.
    public init(
        _ items: [MediaViewerItem],
        selection: Binding<Int>,
        actions: [MediaViewerAction] = [],
        onDismiss: @escaping () -> Void
    ) {
        self.init(items, selection: selection, actions: actions, onDismiss: onDismiss) { _ in EmptyView() }
    }
}

/// One page of a media viewer: the app's player for a video, where the app gives one and the person may see it, else
/// the picture to zoom into, which a swipe down closes. A tap on it hides the bars, or shows them again.
struct MediaViewerPage<Video: View>: View {
    /// What the page shows.
    let item: MediaViewerItem
    /// Whether the app plays videos in the viewer, in `video`.
    let playsVideo: Bool
    /// The app's player for a video item.
    let video: (MediaViewerItem) -> Video
    /// Closes the viewer, as the picture's swipe down or its escape asks.
    let close: () -> Void
    /// Hides the bars or shows them again.
    let tap: () -> Void

    var body: some View {
        Group {
            // The gallery item's one rule: a video the person may not see yet never plays, even with the app's player.
            if item.media.opening(canPlayVideo: playsVideo) == .playVideo {
                video(item)
            } else {
                ZoomableImage(item.media.image, preview: item.media.preview, onDismiss: close)
            }
        }
        .contentShape(.rect)
        .onTapGesture(perform: tap)
    }
}

/// The viewer's top bar: the X button, the item's author and date, and "View once" on a view-once item.
private struct MediaViewerTopBar: View {
    let item: MediaViewerItem
    let metrics: MediaViewerMetrics
    let close: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: metrics.spacing) {
            IconButton(Text(KitWords.close), systemImage: "xmark", action: close)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                if let author = item.author {
                    author
                        .textRole(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let date = item.date {
                    TimestampText(date, style: .relative)
                        .textRole(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(MediaViewerLook.detailsAccessibility)
            if item.access == .viewOnce {
                HStack(spacing: theme.spacing.xxSmall) {
                    Icon(systemImage: MediaThumbnailLook.viewOnceSymbol(.unopened), textStyle: .subheadline)
                    Text(MediaThumbnailLook.viewOnceWords)
                        .textRole(.secondary)
                }
                .viewAccessibility(MediaViewerLook.viewOnceAccessibility)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.bar, extendingInto: .top)
    }
}

/// The viewer's bottom bar: the item's caption, then the app's actions offered on it.
private struct MediaViewerBottomBar: View {
    let item: MediaViewerItem
    let index: Int
    let actions: [MediaViewerAction]
    let metrics: MediaViewerMetrics
    let events: MediaViewerEvents

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if let caption = item.caption {
                ExpandableText(caption)
            }
            if !actions.isEmpty {
                HStack(spacing: metrics.spacing) {
                    ForEach(actions.indices, id: \.self) { position in
                        let action = actions[position]
                        IconButton(action.title, systemImage: action.systemImage, role: action.role) {
                            MediaViewerLook.tap(action, index: index, events: events)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.bar, extendingInto: .bottom)
    }
}

#Preview("Media viewer") {
    @Previewable @State var shown = 0
    let items = [
        MediaViewerItem(
            GalleryItem(id: "beach", image: ImageReference(id: "beach")),
            author: Text(verbatim: "Asha"),
            date: .now,
            caption: Text(verbatim: "Low tide this morning")
        ),
        MediaViewerItem(GalleryItem(id: "hill", image: ImageReference(id: "hill")), author: Text(verbatim: "Ravi"))
    ]
    let forward = MediaViewerAction(
        Text(verbatim: "Forward"),
        kind: .forward,
        systemImage: "arrowshape.turn.up.forward"
    ) { _ in }
    ThemesPreview {
        MediaViewer(items, selection: $shown, actions: [forward]) {}
            .frame(width: 320, height: 560)
    }
}
