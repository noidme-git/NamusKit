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
///   ``FilterBar``'s quick chips, ``LabelledInput``,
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

    /// The sides `systemImage` draws past its box on, in `direction`, where a view that sets it at its edge keeps room
    /// so it stays inside: the phone's handset and a recent search's clock arrow reach past the symbol's left side,
    /// and the identity's shield past its right, by up to about a point and a half at the default text size. A symbol
    /// isn't mirrored for right-to-left reading, so it passes the same side in both directions, the leading side in
    /// one and the trailing in the other. None for every other symbol, which stays inside its box at the default text
    /// size.
    static func overhang(of systemImage: String, in direction: LayoutDirection) -> Edge.Set {
        let passesLeft: Bool
        switch systemImage {
        case "phone.fill.badge.checkmark", "clock.arrow.circlepath": passesLeft = true
        case "person.badge.shield.checkmark.fill": passesLeft = false
        default: return []
        }
        return passesLeft == (direction == .leftToRight) ? .leading : .trailing
    }
}

/// The room a symbol drawn in a text's type keeps at its sides, where a view sets it at its edge, as words keep
/// ``TextMarkRoom``'s: the room, grown as words in the text's style grow, at a side it draws past its box on even at
/// the default size (``Icon/overhang(of:in:)``); what the room has grown by at its other sides, since every symbol's
/// ink passes its box a little as it grows, as words' side bearings do; and none at a side the view's words follow it
/// on, where its ink only reaches into the space before them.
///
/// ```swift
/// Icon(systemImage: symbol)
///     .iconOverhangRoom(symbol, except: .trailing)
/// ```
///
/// It only lays out, and writes nothing to the log.
///
/// - Made of: padding of ``TextMarkRoom``'s room at the sides ``Icon/overhang(of:in:)`` names, and of what it has grown
///   by at the other sides.
/// - Used by: ``SearchSuggestionRow``'s symbol and ``VerificationBadge``'s.
struct IconOverhangRoom: ViewModifier {
    /// The symbol's name.
    let systemImage: String
    /// The sides the view's words follow the symbol on, which keep no room.
    let followed: Edge.Set

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @TypeScale private var textScale

    /// Room at the sides `systemImage` passes, but those in `followed`, for a symbol drawn in `textStyle`'s type.
    init(systemImage: String, except followed: Edge.Set, relativeTo textStyle: Font.TextStyle) {
        self.systemImage = systemImage
        self.followed = followed
        _textScale = TypeScale(relativeTo: textStyle)
    }

    func body(content: Content) -> some View {
        let spacing = theme.spacing
        let overhang = Icon.overhang(of: systemImage, in: layoutDirection).subtracting(followed)
        content
            .padding(overhang, TextMarkRoom.room(spacing: spacing, textScale: textScale))
            .padding(
                Edge.Set.horizontal.subtracting(overhang).subtracting(followed),
                TextMarkRoom.grownBy(spacing: spacing, textScale: textScale)
            )
    }
}

extension View {
    /// Keeps room at the sides of `systemImage` but those in `followed`, as words in `textStyle` keep it: the room
    /// where it draws past its box, and what the room has grown by elsewhere. See ``IconOverhangRoom``.
    func iconOverhangRoom(
        _ systemImage: String,
        except followed: Edge.Set = [],
        relativeTo textStyle: Font.TextStyle = .body
    ) -> some View {
        modifier(IconOverhangRoom(systemImage: systemImage, except: followed, relativeTo: textStyle))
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
