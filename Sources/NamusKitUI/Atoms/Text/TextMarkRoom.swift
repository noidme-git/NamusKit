import SwiftUI

/// The room a view keeps between its edges and the words that meet them, for the marks Devanagari, Tamil and Telugu
/// draw past a line's box: vowel signs above and below the line, and a heavy weight's side bearings.
///
/// A `Text`'s frame is its lines' typographic box, and those marks reach a little past it, about two and a half points
/// at the default text size, further at larger ones. A view whose words run to its edges, such as a section header or
/// a fact row, would draw them outside its frame, over the view beside it or cut off where a container clips. It
/// keeps the theme's smallest spacing there instead, grown by as much as the marks grow, so what it draws stays inside
/// it.
///
/// ```swift
/// layout { ... }
///     .textMarkRoom()
/// ```
///
/// The room grows with the text and has no cap of its own, a deliberate exception to capping a component's growth:
/// it grows only as far as the marks on the text it pads do, so it's never larger than they need. Keep it at the edges
/// words actually pass: above and below for words in a regular weight, such as a list row's or expandable text's, and
/// at the sides too only where a heavy weight's side bearings pass the frame, such as a section header's title, whose
/// documentation then says its words start that far in. A regular weight's side bearings pass the frame too once the
/// text grows past its default size, by about two points at the largest, so at the sides it isn't given it keeps what
/// the room has grown by: none at the default size and smaller, five points at the largest.
///
/// The room grows as body text does. Words in a smaller style grow faster at the accessibility sizes, and their marks
/// with them, so a view whose words are smaller, such as a badge's footnote, keeps room that grows as their style does:
/// `textMarkRoom(relativeTo: .footnote)`.
///
/// A view whose words already sit inside padding of its own, such as a chip or a banner, doesn't need it while that
/// padding is at least the room; where the room outgrows it at the largest sizes, as a notice's does, the view keeps
/// the larger of the two with ``TextMarkPadding``. Where a view's own spacing parts its words from what's beside them
/// at the default size, it keeps only what the room grows by, with ``TextMarkGrowth``, and lines of words one under
/// another keep it between them in a ``TextMarkStack``. It only lays out, and writes nothing to the log.
///
/// - Made of: padding of ``Spacing/xxSmall``, grown by ``markReach`` for each time larger the type is drawn
///   (``TypeScale``), as ``DynamicTypeGrowth/withText`` lets it grow; at the sides it isn't given, padding of what that
///   has grown by.
/// - Used by: ``ListRow``, ``SectionHeader``, ``ExpandableText``, ``FactRow``, ``Countdown``, ``StepProgress``,
///   ``StatusTimeline``, ``PriceLabel``, ``SortMenu``, ``RatingIndicator``, ``RangeSlider``, ``ChipGroup``,
///   ``CallRow``, ``CooldownButton``, ``CouponField``, ``FacetSection``, ``FeatureRow``, ``FileCard``, ``Footnote``,
///   ``LabelledInput``,
///   ``FormField``, ``GatedContent``, ``LinkCard``, ``MediaThumbnail``, ``NumberPad``, ``OngoingBar``, ``PersonTitle``,
///   ``QuoteBlock``, ``ReceiptRow``, ``RingGaugeStyle``, ``RingProgressViewStyle``, ``SelectionMarkToggleStyle``,
///   ``SharedContactCard``, ``SponsoredMark``, ``ThreadRow``, ``VerificationBadge``,
///   ``OfferCard``,
///   ``SearchSuggestionRow``, ``TimestampLine``, ``CallHeader``, ``ActionTile``, ``CapacityGaugeStyle``,
///   ``QuotaMeter``, ``PollOptionRow``, ``ScaleIndicator``, ``PlaceRow``, ``DataTable``, ``ThemePicker``,
///   ``ChoiceGroup``, ``PriceBreakdown``, ``SwatchPicker``, ``FilterBar``, ``OptionSearchList``, ``NotificationRow``,
///   ``PermissionPrompt``, ``PeoplePicker``, ``ShipmentTimeline``, ``ProductCard``, ``RequestRow``,
///   ``Shelf``'s and ``RailSplit``'s lines, ``FactList``,
///   ``ActionBar``, ``SwiftUI/View/disabledReason(_:)``,
///   ``MatchBreakdown``, ``LocationLine``, ``DisclosureRowStyle``, ``PromotionTile``, ``DeliveryPromiseLine``,
///   ``SearchField``'s accessories' reasons,
///   ``RatingPicker``'s words, ``CheckedField``'s answers, ``SheetTemplate``'s header, ``ListingRow``'s
///   provider, ``AddressForm``, ``BidHistoryList``, ``BidPanel``, ``DealCard``, ``OrderRow``, ``ProviderCard``,
///   ``ReviewComposer``, ``CartRow``'s line of an order, ``LocationCard``'s words, ``CaptureControls``' choice of
///   photo or video; and through the room's other forms, ``Badge``, ``InlineNotice``, ``ReviewRow`` and
///   ``StoryViewer``.
struct TextMarkRoom: ViewModifier {
    /// The edges words may meet.
    let edges: Edge.Set

    /// How the room grows with Dynamic Type: as the type, and the marks on it, do.
    nonisolated static let growth = DynamicTypeGrowth.withText

    /// How far the marks reach past a line's box at the default text size, in points: half a point past the room
    /// there, as far as anti-aliasing reaches. The room grows by as much again for each time larger the text is
    /// drawn, as the marks do, so they never reach further past it: grown in proportion, the room fell a point and a
    /// half short of a Telugu vowel sign under a footnote's line at the largest size.
    nonisolated static let markReach: CGFloat = 2.5

    @Environment(\.resolvedTheme) private var theme
    @TypeScale private var textScale

    /// Room at `edges` for words in `textStyle`, whose marks grow as that style does.
    init(edges: Edge.Set, relativeTo textStyle: Font.TextStyle = .body) {
        self.edges = edges
        _textScale = TypeScale(relativeTo: textStyle)
    }

    func body(content: Content) -> some View {
        let spacing = theme.spacing
        content
            .padding(edges, Self.room(spacing: spacing, textScale: textScale))
            .padding(Edge.Set.horizontal.subtracting(edges), Self.grownBy(spacing: spacing, textScale: textScale))
    }

    /// The room at each edge in `spacing`, while type is drawn at `textScale` times its default size, in whole points:
    /// the smallest spacing, and ``markReach`` more for each time larger than its default size the type is drawn.
    nonisolated static func room(spacing: Spacing, textScale: CGFloat) -> CGFloat {
        (spacing.xxSmall + markReach * (growth.factor(at: textScale) - 1)).rounded()
    }

    /// What ``room(spacing:textScale:)`` has grown by past its default, while text is drawn at `textScale` times its
    /// default size, in points: what the marks have grown by, kept at a side the view isn't given, for a regular
    /// weight's side bearings, which pass a text's frame only as it grows, and where a view's own spacing parts its
    /// words from what's beside them at the default size.
    nonisolated static func grownBy(spacing: Spacing, textScale: CGFloat) -> CGFloat {
        room(spacing: spacing, textScale: textScale) - room(spacing: spacing, textScale: 1)
    }
}

extension View {
    /// Keeps room between the view's `edges` and the words that meet them, for the marks Devanagari, Tamil and Telugu
    /// draw past a line's box, grown as words in `textStyle` grow. See ``TextMarkRoom``.
    package func textMarkRoom(_ edges: Edge.Set = .all, relativeTo textStyle: Font.TextStyle = .body) -> some View {
        modifier(TextMarkRoom(edges: edges, relativeTo: textStyle))
    }
}

/// What ``TextMarkRoom``'s room has grown by past its default size, kept at a view's `edges`, for the marks Devanagari,
/// Tamil and Telugu draw past a line's box where the view's own spacing parts its words from what's beside them at the
/// default text size: none there and smaller, five points at the largest. Words under a part across a gap that doesn't
/// grow, such as a swatch tile's name under its face, keep it above them; words in a regular weight that meet a view's
/// sides keep it there, for side bearings that pass a text's frame only as it grows.
///
/// ```swift
/// name
///     .textMarkGrowth(.top)
/// ```
///
/// It only lays out, and writes nothing to the log.
///
/// - Made of: padding of what ``TextMarkRoom``'s room has grown by.
/// - Used by: ``SwatchPicker``'s tiles, for their names and prices, and ``ReviewRow``'s header.
struct TextMarkGrowth: ViewModifier {
    /// The edges padded.
    let edges: Edge.Set

    @Environment(\.resolvedTheme) private var theme
    @TypeScale private var textScale

    func body(content: Content) -> some View {
        content.padding(edges, TextMarkRoom.grownBy(spacing: theme.spacing, textScale: textScale))
    }
}

extension View {
    /// Keeps what ``TextMarkRoom``'s room has grown by at the view's `edges`, where its own spacing parts its words
    /// from what's beside them at the default text size. See ``TextMarkGrowth``.
    func textMarkGrowth(_ edges: Edge.Set) -> some View {
        modifier(TextMarkGrowth(edges: edges))
    }
}

/// Lines of words one under another, such as a name over the line under it: `spacing` apart at the default text size,
/// and at larger ones further by what ``TextMarkRoom``'s room has grown by, under one line and over the next, so the
/// marks Devanagari, Tamil and Telugu draw below one line and above the next, which grow with the text, never meet.
///
/// ```swift
/// TextMarkStack(spacing: theme.spacing.xxSmall) {
///     Text(name).textRole(.headline)
///     Text(line).textRole(.secondary)
/// }
/// ```
///
/// It only lays out, and writes nothing to the log.
///
/// - Made of: a `VStack` from the leading edge, its spacing grown as ``TextMarkRoom``'s room grows.
/// - Used by: ``ListRow``, ``SharedContactCard`` and ``StoryViewer``'s poster.
struct TextMarkStack<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    @Environment(\.resolvedTheme) private var theme
    @TypeScale private var textScale

    /// Lines `spacing` apart at the default text size.
    init(spacing: CGFloat, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing(spacing, in: theme.spacing, textScale: textScale)) {
            content
        }
    }

    /// The space between lines `spacing` apart at the default text size, with the theme's `themeSpacing`, while text
    /// is drawn at `textScale` times its default size, in points: grown by twice what ``TextMarkRoom``'s room has grown
    /// by, for the marks under one line and those over the next.
    nonisolated static func spacing(_ spacing: CGFloat, in themeSpacing: Spacing, textScale: CGFloat) -> CGFloat {
        spacing + 2 * TextMarkRoom.grownBy(spacing: themeSpacing, textScale: textScale)
    }
}

/// Padding of a view's own around its words, kept at least as large as the room ``TextMarkRoom`` keeps, for the same
/// marks: words inside padding of their own, such as a notice's, have room for them at the default text size, but the
/// marks grow with the text and outgrow a fixed padding at the largest sizes, where the room grows past it.
///
/// ```swift
/// words
///     .textMarkPadding(.vertical, padding.vertical)
/// ```
///
/// It only lays out, and writes nothing to the log.
///
/// - Made of: padding of the view's own length, or ``TextMarkRoom``'s room where that's larger.
/// - Used by: ``InlineNotice``.
struct TextMarkPadding: ViewModifier {
    /// The edges padded.
    let edges: Edge.Set
    /// The view's own padding at those edges, in points.
    let length: CGFloat

    @Environment(\.resolvedTheme) private var theme
    @TypeScale private var textScale

    func body(content: Content) -> some View {
        content.padding(edges, Self.length(length, spacing: theme.spacing, textScale: textScale))
    }

    /// The padding for a view's own `length` in `spacing`, while text is drawn at `textScale` times its default size,
    /// in points: that length, or ``TextMarkRoom``'s room where that's larger.
    nonisolated static func length(_ length: CGFloat, spacing: Spacing, textScale: CGFloat) -> CGFloat {
        max(length, TextMarkRoom.room(spacing: spacing, textScale: textScale))
    }
}

extension View {
    /// Pads the view's `edges` by `length`, and at least by the room ``TextMarkRoom`` keeps, for words inside padding
    /// of the view's own. See ``TextMarkPadding``.
    func textMarkPadding(_ edges: Edge.Set, _ length: CGFloat) -> some View {
        modifier(TextMarkPadding(edges: edges, length: length))
    }
}

/// The room between the lines of words that wrap, for the same marks: as much as two lines drawn one under the other as
/// views keep between them, each with ``TextMarkRoom`` above and below, so the marks under one line never meet those
/// over the next.
///
/// ```swift
/// Text("\(title): \(value)")
///     .textMarkLineSpacing()
/// ```
///
/// A text's own lines are spaced for its script, which is enough while one part runs on; where one text holds parts
/// that mustn't touch, such as a column's title and a cell's value, the marks of one part's line meet the next line's
/// other part. A view whose words are of one part doesn't need it. It only lays out, and writes nothing to the log.
///
/// - Made of: line spacing of twice ``TextMarkRoom``'s room, grown as it does.
/// - Used by: ``DataTable``, for its rows' lines at the accessibility text sizes.
struct TextMarkLineSpacing: ViewModifier {
    @Environment(\.resolvedTheme) private var theme
    @TypeScale private var textScale

    func body(content: Content) -> some View {
        content.lineSpacing(Self.spacing(spacing: theme.spacing, textScale: textScale))
    }

    /// The space between lines in `spacing`, while text is drawn at `textScale` times its default size, in points:
    /// twice the room ``TextMarkRoom`` keeps at an edge.
    nonisolated static func spacing(spacing: Spacing, textScale: CGFloat) -> CGFloat {
        2 * TextMarkRoom.room(spacing: spacing, textScale: textScale)
    }
}

extension View {
    /// Keeps room between the lines of this view's words that wrap, for the marks Devanagari, Tamil and Telugu draw
    /// past a line's box. See ``TextMarkLineSpacing``.
    func textMarkLineSpacing() -> some View {
        modifier(TextMarkLineSpacing())
    }
}
