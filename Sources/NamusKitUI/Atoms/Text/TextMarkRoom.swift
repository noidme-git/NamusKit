import SwiftUI

/// The room a view keeps between its edges and the words that meet them, for the marks Devanagari, Tamil and Telugu
/// draw past a line's box: vowel signs above and below the line, and a heavy weight's side bearings.
///
/// A `Text`'s frame is its lines' typographic box, and those marks reach a little past it, about two and a half points
/// at the default text size, further at larger ones. A view whose words run to its edges, such as a section header or
/// a fact row, would draw them outside its frame, over the view beside it or cut off where a container clips. It
/// keeps the theme's smallest spacing there instead, grown with the text, so what it draws stays inside it.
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
/// documentation then says its words start that far in.
///
/// A view whose words already sit inside padding of its own, such as a chip or a banner, doesn't need it. It only lays
/// out, and writes nothing to the log.
///
/// - Made of: padding of ``Spacing/xxSmall``, grown by ``DynamicTypeGrowth/withText``.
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
///   ``ReviewComposer``, ``CartRow``'s line of an order, ``LocationCard``'s words and ``CaptureControls``' choice of
///   photo or video.
struct TextMarkRoom: ViewModifier {
    /// The edges words may meet.
    let edges: Edge.Set

    /// How the room grows with Dynamic Type: as the text, and the marks on it, do.
    nonisolated static let growth = DynamicTypeGrowth.withText

    @Environment(\.resolvedTheme) private var theme
    @TextScale private var textScale

    func body(content: Content) -> some View {
        content.padding(edges, Self.room(spacing: theme.spacing, textScale: textScale))
    }

    /// The room at each edge in `spacing`, while text is drawn at `textScale` times its default size, in points.
    nonisolated static func room(spacing: Spacing, textScale: CGFloat) -> CGFloat {
        growth.scaled(spacing.xxSmall, textScale: textScale)
    }
}

extension View {
    /// Keeps room between the view's `edges` and the words that meet them, for the marks Devanagari, Tamil and Telugu
    /// draw past a line's box. See ``TextMarkRoom``.
    package func textMarkRoom(_ edges: Edge.Set = .all) -> some View {
        modifier(TextMarkRoom(edges: edges))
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
    @TextScale private var textScale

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
