import NamusKitCore
import SwiftUI

/// All the photos and videos of a conversation, a person or a listing, in sections under their headings, such as one
/// for each month, as square tiles in as many columns as fit. A tap opens an item, such as in a ``MediaViewer`` at its
/// place among them; while the app selects items, a tap ticks one instead.
///
/// The app passes the sections in the order it shows them, each with its heading in its own words, such as a month
/// formatted in the person's locale, and opens the item tapped. While it selects, to share or delete several at once,
/// it passes the selection: each tile shows a checkbox and a tap ticks or unticks it. Where it loads the grid a page at
/// a time, `onNeedsMore` asks for the next page as the last tile shows, and the app says it's loading with
/// `isLoadingMore`, which shows a progress ring under the grid. With no sections it draws nothing: show an
/// ``EmptyState`` in its place.
///
/// ```swift
/// ScrollView {
///     MediaGrid(
///         months,
///         selection: isSelecting ? $chosen : nil,
///         isLoadingMore: isLoading,
///         onNeedsMore: loadNextPage
///     ) { id in
///         openViewer(at: id)
///     }
/// }
/// ```
///
/// It's a lazy grid: put it in a `ScrollView`, alone or under the screen's header, and it makes tiles only as they
/// come into view. It shows pictures only: a screen that also lists links and documents puts its own picker of the
/// kinds, such as Media, Links and Docs, above the grid, shows the others as ``LinkCard``s and ``FileCard``s, and
/// writes the kind a person picks to its own log.
///
/// - States: photos and videos in one section or several; selecting, each tile ticked or not; loading more.
/// - Interactions: a tap on a tile, or VoiceOver's activation of it, opens its item; while selecting, it ticks or
///   unticks it instead, and opens nothing. The last tile showing asks for more.
///
/// VoiceOver reads each section's heading as a heading, then each tile as its thumbnail's button, "Photo" or "Video,
/// 42 seconds"; while selecting, each tile is one button that says "selected" while ticked, which activating ticks or
/// unticks. At accessibility text sizes the tiles are twice as wide, so fewer columns fit and each picture and its
/// marks show larger. Tiles fill from the leading edge, so the grid mirrors in right-to-left languages. The tiles'
/// least side and the space between them come from ``MediaGridTokens``.
///
/// It writes to the log under "ui.media-grid": at debug, each section's place as its heading shows, and a request for
/// more with how many sections there are; at info, each tap that opens an item and each tick, with the item's place
/// among all the grid's items and whether it's ticked now. Never an item's identifier, a heading or what an item shows.
/// Each tile writes its own.
///
/// Don't use it for photos sent together in one message, which are a ``MediaMosaic``, or for a few pictures in a row,
/// which a carousel shows.
///
/// - Made of: a ``SectionHeader`` over each section, a ``MediaThumbnail`` for each item in square tiles, a
///   ``SelectionMark`` of the checkbox kind on the theme's surface over media while selecting, and a progress ring
///   while loading more.
/// - Used by: an app's media screens for a conversation, a profile or a listing.
public struct MediaGrid: View {
    /// A group of a grid's items under one heading, such as the photos and videos of one month.
    public struct Section: Sendable, Equatable, Identifiable {
        /// What the app finds the section by. The kit's logs never write it.
        public var id: String
        /// The heading over the section, such as "December 2026", in the app's words.
        public var title: Text
        /// The section's photos and videos, in the order they show.
        public var items: [GalleryItem]

        /// Creates a section.
        ///
        /// - Parameters:
        ///   - id: What the app finds the section by.
        ///   - title: The heading over the section.
        ///   - items: The section's photos and videos, in order.
        public init(id: String, title: Text, items: [GalleryItem]) {
            self.id = id
            self.title = title
            self.items = items
        }
    }

    private let sections: [Section]
    private let selection: Binding<Set<GalleryItem.ID>>?
    private let isLoadingMore: Bool
    private let onNeedsMore: (() -> Void)?
    private let onOpen: (GalleryItem.ID) -> Void

    /// Creates a grid.
    ///
    /// - Parameters:
    ///   - sections: The sections, in the order they show.
    ///   - selection: The items ticked while the app selects; nil, the default, while it doesn't, when a tap opens.
    ///   - isLoadingMore: Whether the app is loading more items, which shows a progress ring under the grid; false
    ///     by default.
    ///   - onNeedsMore: What the last tile showing does, such as loading the next page; nil, the default, where the
    ///     app gives every item at once. It isn't asked while `isLoadingMore` is true.
    ///   - onOpen: What a tap on a tile does, given its item's identifier, such as opening it full screen.
    public init(
        _ sections: [Section],
        selection: Binding<Set<GalleryItem.ID>>? = nil,
        isLoadingMore: Bool = false,
        onNeedsMore: (() -> Void)? = nil,
        onOpen: @escaping (GalleryItem.ID) -> Void
    ) {
        self.sections = sections
        self.selection = selection
        self.isLoadingMore = isLoadingMore
        self.onNeedsMore = onNeedsMore
        self.onOpen = onOpen
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The grid.
    public var body: some View {
        let metrics = MediaGridMetrics(theme.components.mediaGrid, in: theme)
        let events = MediaGridEvents(log: log)
        VStack(spacing: theme.spacing.medium) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: metrics.tileSide), spacing: metrics.spacing)],
                spacing: metrics.spacing
            ) {
                // Each section is known by the app's identifier, each tile by its item's.
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    SwiftUI.Section {
                        ForEach(section.items) { item in
                            tile(item, events: events)
                        }
                    } header: {
                        SectionHeader(section.title)
                            .padding(.horizontal, theme.spacing.medium)
                            .padding(.top, theme.spacing.small)
                            .padding(.bottom, theme.spacing.xxSmall)
                            .onAppear { events.sectionShown(index: index) }
                    }
                }
            }
            if isLoadingMore {
                ProgressView()
                    .progressViewStyle(.ring)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
            }
        }
        .motion(.standard, value: selection != nil)
    }

    /// The tile of `item`: its thumbnail in a square, which a tap opens; while selecting, a checkbox at its trailing
    /// corner and one target over it that ticks it.
    private func tile(_ item: GalleryItem, events: MediaGridEvents) -> some View {
        let isSelecting = selection != nil
        let isSelected = selection?.wrappedValue.contains(item.id) ?? false
        let accessibility = MediaGridLook.tileAccessibility(isSelecting: isSelecting, isSelected: isSelected)
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                MediaThumbnail(item.image, preview: item.preview, kind: item.kind) {
                    MediaGridLook.open(item.id, in: sections, events: events, onOpen: onOpen)
                }
                .allowsHitTesting(!isSelecting)
            }
            .overlay(alignment: .topTrailing) {
                if isSelecting {
                    // On the surface over media, so the box reads over any picture.
                    SelectionMark(isSelected: isSelected, style: .multiple)
                        .padding(theme.spacing.xxSmall)
                        .surface(.overlayOnMedia, in: Circle())
                        .padding(theme.spacing.xSmall)
                        .motionTransition(.opacity)
                }
            }
            .overlay {
                // The one target while selecting; it takes no taps otherwise, so the thumbnail's button does.
                Color.clear
                    .contentShape(.rect)
                    .viewAccessibility(SelectableRowLook.target)
                    .onTapGesture { toggle(item.id, events: events) }
                    .allowsHitTesting(isSelecting)
            }
            .viewAccessibility(accessibility) { (_: ActionSource) in
                toggle(item.id, events: events)
            }
            .onAppear {
                guard let onNeedsMore,
                      MediaGridLook.needsMore(after: item.id, in: sections, isLoadingMore: isLoadingMore)
                else { return }
                MediaGridLook.askForMore(sections: sections.count, events: events, onNeedsMore: onNeedsMore)
            }
    }

    /// Ticks or unticks the item `id`, while the app selects.
    private func toggle(_ id: GalleryItem.ID, events: MediaGridEvents) {
        guard let selection else { return }
        MediaGridLook.toggle(id, in: sections, selection: selection, events: events)
    }
}

#Preview("Media grid") {
    let months = [
        MediaGrid.Section(
            id: "december",
            title: Text(verbatim: "December 2026"),
            items: (0..<7).map { GalleryItem(id: "photo-\($0)", image: nil) }
        ),
        MediaGrid.Section(
            id: "november",
            title: Text(verbatim: "November 2026"),
            items: [GalleryItem(id: "clip", image: nil, kind: .video(length: .seconds(42)))]
        )
    ]
    ThemesPreview {
        ScrollView {
            MediaGrid(months, selection: .constant(["photo-1"]), isLoadingMore: true) { _ in }
        }
        .frame(width: 360, height: 420)
    }
}
