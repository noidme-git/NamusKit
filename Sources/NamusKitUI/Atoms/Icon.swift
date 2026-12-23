import SwiftUI

/// An SF Symbol in one of the theme's colours, sized to a text style so it grows with Dynamic Type.
///
/// An icon without a name is decoration: VoiceOver skips it, as it should a symbol beside words that already say
/// what it means. Give it a name when the symbol stands alone and means something, and VoiceOver reads the name.
///
/// ```swift
/// Icon(systemImage: "chevron.forward")                                    // the palette's colour for marks
/// Icon("Verified", systemImage: "checkmark.seal.fill", coloring: .accent) // named, in the accent
/// Icon(systemImage: "play.fill", coloring: .inherited)                    // the colour of what it sits on
///     .surface(.overlayOnMedia)
/// ```
///
/// To show the glyph on a filled circle or rounded square, as settings rows, action circles and permission screens
/// show symbols, put the icon in an ``IconTile``.
///
/// It only draws, and writes nothing to the log.
///
/// Don't make it a button: an action is an ``IconButton``, which gives it a tap area, a name for VoiceOver and Voice
/// Control, and a press response.
///
/// - Made of: an SF Symbol in one of the palette's colours, sized to a text style.
/// - Used by: ``ActionBar``, ``ActionTile``, ``AddressCard``, ``Avatar``, ``Badge``, ``Banner``, ``CallRow``,
///   ``BidPanel``,
///   ``CaptureControls``,
///   ``CollectionCard``,
///   ``AddressForm``'s errors,
///   ``ReviewComposer``'s errors,
///   ``CartRow``, ``CelebrationOverlay``,
///   ``CheckedField``, ``Chip``, ``ChipToggleStyle``, ``CodeField``, ``Countdown``, ``CountdownText``, ``CouponField``,
///   ``ChipGroup``'s marks,
///   ``DeliveryCheck``, ``DeliveryMark``, ``EmptyState``, ``FacetSection``, ``FeatureRow``, ``FileCard``,
///   ``FilterBar``'s quick chips,
///   ``LabelledInput``,
///   ``FormField``, ``GatedContent``, ``HoldToConfirmButton``, ``IconButton``, ``IconTile``, ``ImagePlaceholder``,
///   ``InlineNotice``, ``LocationCard``, ``MatchBreakdown``,
///   ``LocationPicker``'s current location,
///   ``LocationLine``,
///   ``DisclosureRowStyle``,
///   ``BundlePicker``'s strip, ``GeneratedAnswerCard``'s disclosure,
///   ``Turntable``'s 360° symbol,
///   ``PromotionTile``,
///   ``DeliveryPromiseLine``,
///   ``MediaThumbnail``, ``MediaViewer``, ``OngoingBar``, ``OutcomeTemplate``, ``OverflowMenu``,
///   ``ParticipantTile``,
///   ``PermissionPrompt``, ``PhoneField``, ``PriceBreakdown``, ``ProductCard``, ``ProductGallery``, ``ProfileCard``,
///   ``ProfileTile``,
///   ``PersonTitle``'s status after the name,
///   ``PhotoSlotGrid``,
///   ``PromotionList``,
///   ``RatingIndicator``'s pill,
///   ``RailSplit``'s chips,
///   ``QuoteBlock``, ``RatingSymbol``, ``ReactionPicker``, ``RecordingBar``, ``ReportForm``,
///   ``RequestRow``'s warning,
///   ``ReviewRow``, ``SafetyMenu``, ``SearchField``, ``SearchSuggestionRow``, ``SelectionMark``, ``SortMenu``,
///   ``SponsoredMark``, ``StepMarker``, ``SuggestionChips``, ``SwatchPicker``, ``SymbolToggleStyle``, ``ThreadRow``,
///   ``TabStrip``,
///   ``ThumbnailStrip``'s video marks,
///   ``ListingRow``'s highlight,
///   ``TimestampLine``, ``VariantPicker``, ``VerificationBadge``, ``VerificationList``, ``VoiceClipPlayer``,
///   ``ThresholdNote``'s and
///   ``CompletenessCard``'s checkmarks, ``PlaceRow``'s checkmark,
///   ``FormTemplate``'s and ``StepFlowTemplate``'s summaries of what to fix,
///   ``PlacePickerTemplate``'s pin,
///   `fieldSurface(isFocused:isInvalid:)`, `concealed(_:label:)`,
///   `edgeSwipeAction(edge:systemImage:label:threshold:perform:)`, and an app's rows and marks.
public struct Icon: View {
    /// Which colour an icon is drawn in.
    public enum Coloring: Sendable, Hashable {
        /// The palette's colour for marks that aren't words, such as a chevron or a row's symbol: at least 3:1 on
        /// every surface.
        case neutral
        /// A tone's text colour, for a symbol that means something, such as a verified seal or a warning.
        case tone(Tone)
        /// The colour of what the icon sits on: the words beside it, a filled control, or a surface over photos,
        /// which colours what's on it so it reads there.
        case inherited

        /// The accent's text colour.
        public static let accent = Coloring.tone(.accent)
        /// Success's text colour.
        public static let success = Coloring.tone(.success)
        /// The warning's text colour.
        public static let warning = Coloring.tone(.warning)
        /// Danger's text colour.
        public static let danger = Coloring.tone(.danger)

        /// The colour in `palette`, or nil to keep the colour of what the icon sits on.
        func color<Value>(in palette: Palette<Value>) -> Value? {
            switch self {
            case .neutral: palette.icon
            case .tone(let tone): palette[tone].text
            case .inherited: nil
            }
        }
    }

    /// How an icon's symbol is sized.
    enum Sizing: Sendable, Hashable {
        /// To a text style, so it grows with Dynamic Type; nil takes the font of the text around it.
        case textStyle(Font.TextStyle?)
        /// To fit the frame it's given, keeping its proportions, as a placeholder's symbol fits a thumbnail of any
        /// size.
        case fitted
    }

    /// What an icon draws: one symbol, or one symbol twice, the second overlapping the first, as two checks mark
    /// something delivered.
    enum Glyph: Hashable {
        /// The symbol, once.
        case symbol(String)
        /// The symbol twice, side by side and overlapping, read as one mark.
        case doubled(String)

        /// The symbol drawn.
        var systemImage: String {
            switch self {
            case .symbol(let systemImage), .doubled(let systemImage): systemImage
            }
        }

        /// Whether the symbol is drawn twice.
        var isDoubled: Bool {
            if case .doubled = self { true } else { false }
        }
    }

    /// What the icon draws: ``IconTile`` puts the same glyph on its filled shape.
    let glyph: Glyph
    private let name: Text?
    private let coloring: Coloring
    private let sizing: Sizing

    /// Creates a decorative icon, which VoiceOver skips.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    public init(systemImage: String, coloring: Coloring = .neutral, textStyle: Font.TextStyle? = nil) {
        self.init(name: nil, systemImage: systemImage, coloring: coloring, sizing: .textStyle(textStyle))
    }

    /// Creates a decorative icon sized by `sizing`, which VoiceOver skips: for a kit view whose symbol fits a frame
    /// rather than a text style.
    init(systemImage: String, coloring: Coloring = .neutral, sizing: Sizing) {
        self.init(name: nil, systemImage: systemImage, coloring: coloring, sizing: sizing)
    }

    /// Creates an icon named by a localized string from the app's main bundle, which VoiceOver reads.
    ///
    /// - Parameters:
    ///   - nameKey: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    public init(
        _ nameKey: LocalizedStringKey,
        systemImage: String,
        coloring: Coloring = .neutral,
        textStyle: Font.TextStyle? = nil
    ) {
        self.init(name: Text(nameKey), systemImage: systemImage, coloring: coloring, sizing: .textStyle(textStyle))
    }

    /// Creates an icon named by a localized string resource, such as one from a package's own bundle.
    ///
    /// - Parameters:
    ///   - nameResource: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    @_disfavoredOverload
    public init(
        _ nameResource: LocalizedStringResource,
        systemImage: String,
        coloring: Coloring = .neutral,
        textStyle: Font.TextStyle? = nil
    ) {
        self.init(
            name: Text(nameResource),
            systemImage: systemImage,
            coloring: coloring,
            sizing: .textStyle(textStyle)
        )
    }

    /// Creates an icon named by a string read as it is.
    ///
    /// - Parameters:
    ///   - name: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    @_disfavoredOverload
    public init<Name: StringProtocol>(
        _ name: Name,
        systemImage: String,
        coloring: Coloring = .neutral,
        textStyle: Font.TextStyle? = nil
    ) {
        self.init(name: Text(name), systemImage: systemImage, coloring: coloring, sizing: .textStyle(textStyle))
    }

    /// Creates an icon named by a `Text`, such as a formatted one.
    ///
    /// - Parameters:
    ///   - name: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    public init(_ name: Text, systemImage: String, coloring: Coloring = .neutral, textStyle: Font.TextStyle? = nil) {
        self.init(name: name, systemImage: systemImage, coloring: coloring, sizing: .textStyle(textStyle))
    }

    private init(name: Text?, systemImage: String, coloring: Coloring, sizing: Sizing) {
        self.init(name: name, glyph: .symbol(systemImage), coloring: coloring, sizing: sizing)
    }

    /// Creates an icon that draws `glyph`: the kit's own marks use it for a symbol drawn twice.
    init(name: Text?, glyph: Glyph, coloring: Coloring, textStyle: Font.TextStyle?) {
        self.init(name: name, glyph: glyph, coloring: coloring, sizing: .textStyle(textStyle))
    }

    private init(name: Text?, glyph: Glyph, coloring: Coloring, sizing: Sizing) {
        self.glyph = glyph
        self.name = name
        self.coloring = coloring
        self.sizing = sizing
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.font) private var surroundingFont

    /// Whether VoiceOver skips the icon: it has no name.
    var isDecorative: Bool {
        name == nil
    }

    /// What VoiceOver hears of the icon: its name, as an image, or nothing for an icon without one, which is
    /// decoration.
    var accessibility: ViewAccessibility {
        name.map { .reading(.given($0), traits: .isImage) } ?? .hidden
    }

    /// The text style the icon is sized to: its own; nil for an icon that takes the font around it or fits its frame.
    var sizingTextStyle: Font.TextStyle? {
        if case .textStyle(let textStyle) = sizing { textStyle } else { nil }
    }

    /// Whether the glyph fits the frame it's given, rather than a text style.
    var fitsFrame: Bool {
        sizing == .fitted
    }

    /// The icon.
    public var body: some View {
        let textStyle = sizingTextStyle
        IconFace(glyph: glyph, color: coloring.color(in: theme.palette), fitsFrame: fitsFrame)
            .font(textStyle.map(theme.typography.font) ?? surroundingFont)
            .viewAccessibility(accessibility)
    }
}

#Preview {
    ThemesPreview {
        Icon(systemImage: "chevron.forward", textStyle: .body)
        Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill", coloring: .accent, textStyle: .title2)
        Icon(systemImage: "checkmark.circle.fill", coloring: .success)
        Icon(systemImage: "exclamationmark.triangle.fill", coloring: .warning)
        Icon(systemImage: "xmark.octagon.fill", coloring: .danger)
        IconOverMediaPreview()
    }
}

/// An icon that takes the colour of the surface over media it sits on, inset by the theme's spacing.
private struct IconOverMediaPreview: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Icon(systemImage: "play.fill", coloring: .inherited, textStyle: .headline)
            .padding(theme.spacing.medium)
            .surface(.overlayOnMedia, in: Circle())
    }
}
