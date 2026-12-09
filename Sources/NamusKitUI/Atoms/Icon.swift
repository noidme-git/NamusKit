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
/// Don't use an icon as a button: ``IconButton`` gives it a tap area, a name for Voice Control and a press response.
/// It only draws, and writes nothing to the log.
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
    private let textStyle: Font.TextStyle?
    private var filling: (shape: FillShape, fill: Fill)?

    /// Creates a decorative icon, which VoiceOver skips.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    public init(systemImage: String, coloring: Coloring = .neutral, textStyle: Font.TextStyle? = nil) {
        self.init(name: nil, systemImage: systemImage, coloring: coloring, textStyle: textStyle)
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
        self.init(name: Text(nameKey), systemImage: systemImage, coloring: coloring, textStyle: textStyle)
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
        self.init(name: Text(nameResource), systemImage: systemImage, coloring: coloring, textStyle: textStyle)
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
        self.init(name: Text(name), systemImage: systemImage, coloring: coloring, textStyle: textStyle)
    }

    /// Creates an icon named by a `Text`, such as a formatted one.
    ///
    /// - Parameters:
    ///   - name: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to draw.
    ///   - coloring: Which colour to draw it in; the palette's colour for marks by default.
    ///   - textStyle: The text style it's sized to; nil to take the font of the text around it.
    public init(_ name: Text, systemImage: String, coloring: Coloring = .neutral, textStyle: Font.TextStyle? = nil) {
        self.init(name: name, systemImage: systemImage, coloring: coloring, textStyle: textStyle)
    }

    private init(name: Text?, systemImage: String, coloring: Coloring, textStyle: Font.TextStyle?) {
        self.init(name: name, glyph: .symbol(systemImage), coloring: coloring, textStyle: textStyle)
    }

    /// Creates an icon that draws `glyph`: the kit's own marks use it for a symbol drawn twice.
    init(name: Text?, glyph: Glyph, coloring: Coloring, textStyle: Font.TextStyle?) {
        self.glyph = glyph
        self.name = name
        self.coloring = coloring
        self.textStyle = textStyle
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

    /// What VoiceOver reads: the icon's name, or nothing for a decorative one.
    var reading: AccessibilityReading {
        name.map { AccessibilityReading(label: .given($0), traits: .isImage) } ?? .hidden
    }

    /// The text style the icon is sized to: its own; a filled icon's is body when it has none, so its glyph and its
    /// shape are sized alike; nil for an icon that takes the font around it.
    var sizingTextStyle: Font.TextStyle? {
        filling == nil ? textStyle : textStyle ?? IconMetrics.filledTextStyle
    }

    /// The icon.
    public var body: some View {
        let textStyle = sizingTextStyle
        IconFace(
            glyph: glyph,
            style: IconStyle(coloring: coloring, fill: filling?.fill, in: theme),
            textStyle: textStyle,
            shape: filling.map { IconMetrics.shape($0.shape, corners: theme.corners) }
        )
        .font(textStyle.map(theme.typography.font) ?? surroundingFont)
        .dynamicTypeSize(filling == nil ? IconMetrics.anyTextSize : IconMetrics.filledTextSizes)
        .accessibilityReading(reading)
    }
}

/// An icon's sizes and shapes.
enum IconMetrics {
    /// A filled icon's side, as a multiple of its text style's size: the glyph with a margin around it.
    static let filledSideToTextSize: CGFloat = 1.7
    /// How far a filled icon's shape grows with the text: up to twice its size, as icon buttons do; its glyph stops
    /// with it at ``filledTextSizes``.
    static let filledGrowth = DynamicTypeGrowth.twice
    /// How far apart a doubled glyph's two copies sit, as a share of one copy's width: they overlap by the rest.
    static let doubledOffset: CGFloat = 0.42
    /// The text style a filled icon without one is sized to, glyph and shape alike.
    static let filledTextStyle = Font.TextStyle.body
    /// The text sizes a filled icon follows: up to the second accessibility size, about twice its default size, so
    /// a row of them stays beside its text.
    static let filledTextSizes: ClosedRange<DynamicTypeSize> = .xSmall ... .accessibility2
    /// Every text size: an icon that isn't filled grows with its text.
    static let anyTextSize: ClosedRange<DynamicTypeSize> = .xSmall ... .accessibility5

    /// The side of a filled icon sized to `textStyle` while text is drawn at `textScale` times its default size, in
    /// whole points: grown with larger text, up to twice, and kept for smaller text.
    static func filledSide(textStyle: Font.TextStyle, textScale: CGFloat) -> CGFloat {
        filledGrowth.scaled(Typography.pointSize(of: textStyle) * filledSideToTextSize, textScale: textScale)
    }

    /// The shape a filled icon's glyph sits on: a circle, or a square with the theme's small corners.
    static func shape(_ shape: Icon.FillShape, corners: Theme.Corners) -> SurfaceShape {
        switch shape {
        case .circle: .circle
        case .roundedSquare: .roundedRectangle(radius: corners.small)
        }
    }
}

/// An icon's glyph, in its colour, on its filled shape when it has one. A symbol drawn once is one image; one drawn
/// twice adds its second copy beside the first, in a layout that keeps the first copy's identity, so a change of
/// status between the two moves no more than the second copy.
private struct IconFace: View {
    let glyph: Icon.Glyph
    let style: IconStyle<Color>
    let shape: SurfaceShape?

    @ScaledMetric private var textScale: CGFloat
    private let textStyle: Font.TextStyle

    init(glyph: Icon.Glyph, style: IconStyle<Color>, textStyle: Font.TextStyle?, shape: SurfaceShape?) {
        self.glyph = glyph
        self.style = style
        self.shape = shape
        self.textStyle = textStyle ?? IconMetrics.filledTextStyle
        _textScale = ScaledMetric(wrappedValue: 100, relativeTo: textStyle ?? IconMetrics.filledTextStyle)
    }

    var body: some View {
        let side = shape.map { _ in IconMetrics.filledSide(textStyle: textStyle, textScale: textScale / 100) }
        let layout = glyph.isDoubled
            ? AnyLayout(OverlappedPair(offset: IconMetrics.doubledOffset))
            : AnyLayout(ZStackLayout())
        layout {
            Image(systemName: glyph.systemImage)
            if glyph.isDoubled {
                Image(systemName: glyph.systemImage)
            }
        }
        .foregroundStyle(style.glyph.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
        .frame(width: side, height: side)
        .background {
            if let shape, let fill = style.fill {
                shape.fill(fill)
            }
        }
    }
}

/// Two copies of a view, the second placed `offset` of a copy's width after the first, so they overlap by the rest.
/// Its vertical guides, text baselines included, are the first copy's, so a doubled icon lines up with the text
/// beside it as a single one does.
private struct OverlappedPair: Layout {
    let offset: CGFloat

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard let first = subviews.first else { return nil }
        return bounds.minY + first.dimensions(in: ProposedViewSize(first.sizeThatFits(.unspecified)))[guide]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let size = first.sizeThatFits(.unspecified)
        return CGSize(width: size.width * (1 + offset), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let size = first.sizeThatFits(.unspecified)
        for (index, subview) in subviews.enumerated() {
            let origin = CGPoint(x: bounds.minX + CGFloat(index) * size.width * offset, y: bounds.minY)
            subview.place(at: origin, proposal: ProposedViewSize(size))
        }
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
