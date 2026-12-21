import NamusKitCore
import SwiftUI

/// A named collection of things a person saved, such as a wishlist, a shortlist or a saved search: up to four of its
/// covers as an album's tiles, its name, how many things it holds, and whether it's shared or private.
///
/// ```swift
/// CollectionCard("Birthday ideas", count: list.count, covers: list.covers, isShared: true) {
///     path.append(list.id)
/// } onShare: {
///     share(list)
/// }
/// ```
///
/// The card is one button that opens the collection through `onOpen`, drawn on the theme's card surface as a
/// ``CategoryTile`` is. Its covers fill a square at its top, placed as a ``MediaMosaic`` places an album's tiles:
/// one alone, two side by side, three one over two, four two by two; a collection with no covers shows the theme's
/// placeholder there. Each cover is known by its picture, so when the app puts a new one first, only that one loads,
/// and the covers it moves along keep theirs. Under them, its name, then how many things it holds and whether it's
/// shared or private, in words and by a symbol, so neither is told by the symbol alone; a count below none shows as
/// none. Share, where the app gives `onShare`, sits over the covers' trailing corner on the theme's surface for
/// controls over media.
///
/// - States: shared or private; with covers, or empty, which shows the placeholder.
/// - Interactions: open; share.
///
/// VoiceOver reads the card as one button by its words, "Birthday ideas, 12 items, Shared", its covers left out since
/// the name says what it is, though they have words of their own; Voice Control answers to its name. Then Share, a
/// button of its own, read with the collection's name, "Share Birthday ideas", so each of the cards side by side says
/// which it shares; Voice Control answers to "Share" and to that. The words wrap at every text size, and every part
/// starts at the leading edge, so it mirrors in right-to-left languages. Its padding and the space between its covers
/// come from ``CollectionCardTokens``.
///
/// It writes to the log under "ui.collection-card", at info, each opening and each tap on Share, by touch or by
/// VoiceOver, Voice Control or Full Keyboard Access alike. Never its name, its count or its covers; each cover writes
/// its own loads.
///
/// Don't use it for one product or one profile: that's a ``ProductCard`` or a ``ProfileTile``. Don't use it for an
/// album of a conversation's photos: that's a ``MediaMosaic``.
///
/// - Made of: ``LoadedImage``s in an ``AlbumLayout``, the name and count in text roles in a ``FlowStack``, an
///   ``Icon``, and an ``IconButton``, in the ``CardSurfaceButtonStyle``.
/// - Used by: an app's wishlists, shortlists and saved searches.
public struct CollectionCard: View {
    private let title: Text
    private let count: Int
    private let covers: [ImageReference]
    private let isShared: Bool
    private let onOpen: () -> Void
    private let onShare: (() -> Void)?

    /// Creates a collection's card named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The collection's name, such as "Birthday ideas".
    ///   - count: How many things it holds.
    ///   - covers: Pictures of what it holds, in order; the first four show.
    ///   - isShared: Whether people other than its owner see it; false by default.
    ///   - onOpen: What a tap on the card does, such as opening the collection.
    ///   - onShare: What Share does; no Share without it. None by default.
    public init(
        _ titleKey: LocalizedStringKey,
        count: Int,
        covers: [ImageReference],
        isShared: Bool = false,
        onOpen: @escaping () -> Void,
        onShare: (() -> Void)? = nil
    ) {
        self.init(Text(titleKey), count: count, covers: covers, isShared: isShared, onOpen: onOpen, onShare: onShare)
    }

    /// Creates a collection's card named by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        count: Int,
        covers: [ImageReference],
        isShared: Bool = false,
        onOpen: @escaping () -> Void,
        onShare: (() -> Void)? = nil
    ) {
        self.init(
            Text(titleResource),
            count: count,
            covers: covers,
            isShared: isShared,
            onOpen: onOpen,
            onShare: onShare
        )
    }

    /// Creates a collection's card named by a string shown as it is, such as the name its owner gave it.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        count: Int,
        covers: [ImageReference],
        isShared: Bool = false,
        onOpen: @escaping () -> Void,
        onShare: (() -> Void)? = nil
    ) {
        self.init(Text(title), count: count, covers: covers, isShared: isShared, onOpen: onOpen, onShare: onShare)
    }

    /// Creates a collection's card named by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: The collection's name.
    ///   - count: How many things it holds.
    ///   - covers: Pictures of what it holds, in order; the first four show.
    ///   - isShared: Whether people other than its owner see it; false by default.
    ///   - onOpen: What a tap on the card does, such as opening the collection.
    ///   - onShare: What Share does; no Share without it. None by default.
    public init(
        _ title: Text,
        count: Int,
        covers: [ImageReference],
        isShared: Bool = false,
        onOpen: @escaping () -> Void,
        onShare: (() -> Void)? = nil
    ) {
        self.title = title
        self.count = count
        self.covers = covers
        self.isShared = isShared
        self.onOpen = onOpen
        self.onShare = onShare
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log

    /// The card, with Share over its covers where the app gives it.
    public var body: some View {
        let metrics = CollectionCardMetrics(theme.components.collectionCard, in: theme)
        let events = CollectionCardEvents(log: log)
        let isEnabled = isEnabled
        let accessibility = CollectionCardLook.cardAccessibility(title: title, count: count, isShared: isShared)
        Button {
            CollectionCardLook.open(events: events, onOpen: onOpen)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                coverSquare(spacing: metrics.coverSpacing)
                words
                    .padding(metrics.padding)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.cardSurface(isSelected: false))
        .viewAccessibility(accessibility) { (_: CollectionCardLook.Action) in
            // A disabled card never opens, however it's asked.
            if isEnabled {
                CollectionCardLook.open(events: events, onOpen: onOpen)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onShare {
                IconButton(
                    title: Text(CollectionCardLook.shareWords),
                    spokenName: CollectionCardLook.shareName(title),
                    systemImage: "square.and.arrow.up",
                    style: .floating(over: .media),
                    role: nil
                ) {
                    CollectionCardLook.share(events: events, onShare: onShare)
                }
                .padding(theme.spacing.xSmall)
            }
        }
    }

    /// The covers, in a square, as an album's tiles, each known by its picture; the theme's placeholder where there
    /// are none.
    private func coverSquare(spacing: CGFloat) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if covers.isEmpty {
                    LoadedImage(nil, failure: .placeholder)
                } else {
                    AlbumLayout(spacing: spacing) {
                        ForEach(CollectionCardLook.shownCovers(covers)) { cover in
                            LoadedImage(cover.item, failure: .placeholder)
                                .clipped()
                        }
                    }
                }
            }
            .clipped()
    }

    /// The name, then how many things it holds and whether it's shared, by words and by a symbol.
    private var words: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            title
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
            FlowStack(spacing: \.xSmall) {
                Text(CollectionCardLook.countWords(count))
                Label {
                    Text(CollectionCardLook.sharingWords(isShared: isShared))
                } icon: {
                    Icon(systemImage: CollectionCardLook.sharingSymbol(isShared: isShared), coloring: .inherited)
                }
            }
            .textRole(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    ThemesPreview {
        HStack(alignment: .top) {
            CollectionCard(String("Birthday ideas"), count: 12, covers: [], isShared: true) {} onShare: {}
            CollectionCard(String("Kitchen"), count: 1, covers: []) {}
        }
        .frame(width: 360)
    }
}
