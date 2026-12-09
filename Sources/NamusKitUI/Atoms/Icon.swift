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
/// permission screens show symbols. A filled icon grows with the text up to about twice its size, and its square
/// takes the theme's small corners.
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
        /// A colour the app chose, with a white glyph.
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

    /// This icon's glyph, in white, on `shape` filled with a colour the app chose, such as one colour for each
    /// kind of setting.
    ///
    /// The colour is the app's, so pick one that white reads on at 3:1 in every appearance. A tone's fill, which
    /// the theme checks for you, is the safer choice where one fits.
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

    /// The icon.
    public var body: some View {
        IconFace(
            glyph: glyph,
            style: IconStyle(coloring: coloring, fill: filling?.fill, in: theme.palette),
            textStyle: textStyle,
            shape: filling.map { IconMetrics.shape($0.shape, corners: theme.corners) }
        )
        .font(textStyle.map(theme.typography.font) ?? surroundingFont)
        .dynamicTypeSize(filling == nil ? IconMetrics.anyTextSize : IconMetrics.filledTextSizes)
        .accessibilityReading(reading)
    }
}

/// The colours an icon draws in: its glyph's, and the fill of the shape behind it when it's filled. From any palette:
/// the icon reads them from a `Palette<Color>`, and the tests check them on a `Palette<SRGBColor>`.
struct IconStyle<Value> {
    /// The glyph's colour; nil to keep the colour of what the icon sits on.
    let glyph: Value?
    /// The fill behind a filled icon's glyph; nil when it isn't filled.
    let fill: Value?

    /// The colours of an icon in `coloring`, or, when it's filled with a tone, the tone's fill and the content colour
    /// that reads on it.
    init(coloring: Icon.Coloring, tone: Tone?, in palette: Palette<Value>) {
        if let tone {
            self.init(glyph: palette[tone].onFill, fill: palette[tone].fill)
        } else {
            self.init(glyph: coloring.color(in: palette), fill: nil)
        }
    }

    /// An icon's colours: its glyph's, and its fill's.
    fileprivate init(glyph: Value?, fill: Value?) {
        self.glyph = glyph
        self.fill = fill
    }
}

extension IconStyle where Value == Color {
    /// The colours of an icon in `coloring`, filled with `fill` or not: a colour the app chose takes a white glyph.
    init(coloring: Icon.Coloring, fill: Icon.Fill?, in palette: Palette<Color>) {
        switch fill {
        case .tone(let tone)?:
            self.init(coloring: coloring, tone: tone, in: palette)
        case .color(let color)?:
            self.init(glyph: Color(SRGBColor.white), fill: color)
        case nil:
            self.init(coloring: coloring, tone: nil, in: palette)
        }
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

/// An icon's glyph, in its colour, on its filled shape when it has one: one structure whether it's filled or not and
/// whether its symbol is drawn once or twice, so a change of status keeps the icon's identity.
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
        self.textStyle = textStyle ?? .body
        _textScale = ScaledMetric(wrappedValue: 100, relativeTo: textStyle ?? .body)
    }

    var body: some View {
        let side = shape.map { _ in IconMetrics.filledSide(textStyle: textStyle, textScale: textScale / 100) }
        OverlappedPair(offset: glyph.isDoubled ? IconMetrics.doubledOffset : 0) {
            Image(systemName: glyph.systemImage)
            Image(systemName: glyph.systemImage)
                .opacity(glyph.isDoubled ? 1 : 0)
        }
        .foregroundStyle(style.glyph.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
        .frame(width: side, height: side)
        .background((shape ?? .circle).fill(style.fill ?? .clear))
    }
}

/// Two copies of a view, the second placed `offset` of a copy's width after the first, so they overlap by the rest;
/// at an offset of 0 the second sits exactly on the first, and the pair is as wide as one copy. Its vertical guides,
/// text baselines included, are the first copy's, so an icon still lines up with the text beside it.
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
