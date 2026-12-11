import SwiftUI

/// An SF Symbol in one of the theme's colours, sized to a text style so it grows with Dynamic Type.
///
/// An icon without a name is decoration: VoiceOver skips it, as it should a symbol beside words that already say
/// what it means. Give it a name when the symbol stands alone and means something, and VoiceOver reads the name.
///
/// ```swift
/// Icon(systemImage: "chevron.right")                                      // the palette's colour for marks
/// Icon("Verified", systemImage: "checkmark.seal.fill", coloring: .accent) // named, in the accent
/// Icon(systemImage: "play.fill", coloring: .inherited)                    // the colour of what it sits on
///     .surface(.overlayOnMedia)
/// Icon(systemImage: "wifi").filled(in: .roundedSquare, fill: .accent)     // a glyph on a filled square
/// ```
///
/// ``filled(in:fill:)`` draws the glyph on a filled circle or rounded square, as settings rows, action circles and
/// permission screens show symbols. A filled icon is sized to its text style, body when it has none, glyph and shape
/// alike; it grows with the text up to about twice its size, and its square takes the theme's small corners.
///
/// It only draws, and writes nothing to the log.
///
/// Don't make it a button: an action is an ``IconButton``, which gives it a tap area, a name for VoiceOver and Voice
/// Control, and a press response.
///
/// - Made of: an SF Symbol in one of the palette's colours, sized to a text style, on a filled shape when it's
///   filled.
/// - Used by: ``Avatar``, ``Chip``, ``IconButton``, ``RatingSymbol``, ``ImagePlaceholder``, ``SymbolToggleStyle``,
///   ``VerificationBadge``, ``SelectionMark``, ``StepMarker``, ``CountdownText``, ``DeliveryMark``, ``Badge``,
///   ``Banner``, ``EmptyState``, ``ThresholdNote``'s and ``CompletenessCard``'s checkmarks, ``PlaceRow``'s symbol
///   and checkmark, `fieldSurface(isFocused:isInvalid:)`, `concealed(_:label:)`,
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

    /// The shape a filled icon's glyph sits on.
    public enum FillShape: Sendable, Hashable, CaseIterable {
        /// A circle: an action, or a permission's or a result's symbol.
        case circle
        /// A square with the theme's small corners: a settings row's symbol, an item in a sheet of choices.
        case roundedSquare
    }

    /// What a filled icon's shape is filled with, and the glyph on it.
    enum Fill: Hashable {
        /// A tone's fill, with the tone's content colour for the glyph, which reads on it.
        case tone(Tone)
        /// A colour the app chose, with a glyph in white or the palette's dark text, whichever reads on it.
        case color(Color)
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

    private let glyph: Glyph
    private let name: Text?
    private let coloring: Coloring
    private let sizing: Sizing
    private var filling: (shape: FillShape, fill: Fill)?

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

    /// This icon's glyph on a filled `shape`: in a tone's fill with the tone's content colour, which reads on it, so
    /// the glyph shows in every theme and appearance.
    ///
    /// ```swift
    /// Icon(systemImage: "bell.badge.fill").filled(in: .roundedSquare, fill: .danger)
    /// ```
    ///
    /// - Parameters:
    ///   - shape: A circle or a rounded square; a rounded square by default.
    ///   - fill: The tone the shape is filled with.
    public func filled(in shape: FillShape = .roundedSquare, fill: Tone) -> Icon {
        var icon = self
        icon.filling = (shape, .tone(fill))
        return icon
    }

    /// This icon's glyph on `shape` filled with a colour the app chose, such as one colour for each kind of setting.
    ///
    /// The glyph is white where white reads on the colour as a mark, at 3:1, as on most strong colours, and the
    /// palette's dark text where it doesn't, as on yellow, so it shows on whatever colour the app picks. A tone's
    /// fill, which the theme checks in every appearance, is the safer choice where one fits.
    ///
    /// - Parameters:
    ///   - shape: A circle or a rounded square; a rounded square by default.
    ///   - fill: The colour the shape is filled with.
    public func filled(in shape: FillShape = .roundedSquare, fill: Color) -> Icon {
        var icon = self
        icon.filling = (shape, .color(fill))
        return icon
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

    /// The text style the icon is sized to: its own; a filled icon's is body when it has none, so its glyph and its
    /// shape are sized alike; nil for an icon that takes the font around it or fits its frame.
    var sizingTextStyle: Font.TextStyle? {
        let textStyle: Font.TextStyle? = if case .textStyle(let textStyle) = sizing { textStyle } else { nil }
        return filling == nil ? textStyle : textStyle ?? IconMetrics.filledTextStyle
    }

    /// Whether the glyph fits the frame it's given: an icon sized to fit that isn't filled, as a filled one is sized
    /// to its text style, glyph and shape alike.
    var fitsFrame: Bool {
        sizing == .fitted && filling == nil
    }

    /// The icon.
    public var body: some View {
        let textStyle = sizingTextStyle
        IconFace(
            glyph: glyph,
            style: IconStyle(coloring: coloring, fill: filling?.fill, in: theme),
            textStyle: textStyle,
            shape: filling.map { IconMetrics.shape($0.shape, corners: theme.corners) },
            fitsFrame: fitsFrame
        )
        .font(textStyle.map(theme.typography.font) ?? surroundingFont)
        .dynamicTypeSize(filling == nil ? IconMetrics.anyTextSize : IconMetrics.filledTextSizes)
        .viewAccessibility(accessibility)
    }
}

#Preview {
    ThemesPreview {
        Icon(systemImage: "chevron.right", textStyle: .body)
        Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill", coloring: .accent, textStyle: .title2)
        Icon(systemImage: "checkmark.circle.fill", coloring: .success)
        Icon(systemImage: "exclamationmark.triangle.fill", coloring: .warning)
        Icon(systemImage: "xmark.octagon.fill", coloring: .danger)
        IconOverMediaPreview()
        Icon(systemImage: "wifi").filled(fill: .accent)
        Icon(systemImage: "bell.badge.fill").filled(in: .circle, fill: .danger)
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
