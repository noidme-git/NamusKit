import SwiftUI

extension View {
    /// Draws this view on the surface the theme gives `role`, in the role's shape: Liquid Glass, an opaque surface
    /// raised to its height, a system material, or nothing but an edge, whatever the theme maps the role to.
    ///
    /// This is the one way the kit's views get a background, so a view drawn on `.card` looks right in every theme.
    /// Apply it after the view's padding and frame, as with any background. The surface also colours what's on it so
    /// it reads there, unless the content sets its own colour.
    ///
    /// ```swift
    /// VStack(alignment: .leading) { ... }
    ///     .padding(theme.spacing.large)
    ///     .surface(.card)
    ///
    /// Text("Unread")
    ///     .padding(.horizontal, theme.spacing.medium)
    ///     .surface(.chip, isSelected: showsUnreadOnly)
    /// ```
    ///
    /// Place neighbouring floating surfaces in one `GlassEffectContainer`: where a theme draws them as glass, they're
    /// drawn together and can blend, since glass can't sample other glass.
    ///
    /// - Parameters:
    ///   - role: What the surface is for.
    ///   - isSelected: Whether the surface is selected: it takes the accent's colours, and an accent edge where the
    ///     theme outlines selection.
    ///   - isFocused: Whether the surface has the keyboard's focus: it takes an accent edge.
    ///   - isInvalid: Whether what's on the surface is invalid: it takes a danger edge, even while focused. Say why in
    ///     words near it; colour alone doesn't tell everyone.
    ///   - isInteractive: Whether people act on the surface itself, as on a card that's a button: its edge is a
    ///     control's, and glass reacts to touch. Fields, chips and floating controls always count as interactive for
    ///     their edges.
    public func surface(
        _ role: SurfaceRole,
        isSelected: Bool = false,
        isFocused: Bool = false,
        isInvalid: Bool = false,
        isInteractive: Bool = false
    ) -> some View {
        surface(SurfaceRequest(
            role: role,
            isSelected: isSelected,
            isFocused: isFocused,
            isInvalid: isInvalid,
            isInteractive: isInteractive
        ))
    }

    /// Draws this view on the surface the theme gives `role`, in `shape` rather than the role's own shape, such as a
    /// circle for a round button.
    ///
    /// - Parameters:
    ///   - role: What the surface is for.
    ///   - shape: The surface's shape.
    ///   - isSelected: Whether the surface is selected.
    ///   - isFocused: Whether the surface has the keyboard's focus.
    ///   - isInvalid: Whether what's on the surface is invalid.
    ///   - isInteractive: Whether people act on the surface itself.
    public func surface(
        _ role: SurfaceRole,
        in shape: some InsettableShape,
        isSelected: Bool = false,
        isFocused: Bool = false,
        isInvalid: Bool = false,
        isInteractive: Bool = false
    ) -> some View {
        surface(
            SurfaceRequest(
                role: role,
                isSelected: isSelected,
                isFocused: isFocused,
                isInvalid: isInvalid,
                isInteractive: isInteractive
            ),
            in: shape
        )
    }

    /// Draws this view on the surface `request` asks for, in its role's shape.
    func surface(_ request: SurfaceRequest) -> some View {
        modifier(RoleShapedSurface(request: request))
    }

    /// Draws this view on the surface `request` asks for, in `shape`.
    func surface(_ request: SurfaceRequest, in shape: some InsettableShape) -> some View {
        modifier(SurfaceModifier(request: request, shape: shape))
    }
}

/// What a view asks of a surface: its role, a tone to colour it in, its state, and what it carries.
struct SurfaceRequest: Hashable, Sendable {
    /// What the surface is for.
    var role: SurfaceRole
    /// A tone to colour the surface in: its fill on a floating surface, its quiet surface on content.
    var tint: Tone?
    /// Whether the surface is selected.
    var isSelected = false
    /// Whether the surface has the keyboard's focus.
    var isFocused = false
    /// Whether what's on the surface is invalid.
    var isInvalid = false
    /// Whether people act on the surface itself.
    var isInteractive = false
    /// What the surface carries, such as a destructive or disabled control's label.
    var content = SurfaceContent.standard

    /// The tone the surface is coloured in: its tint, or the accent while selected; none for a disabled control,
    /// which is neutral.
    var tone: Tone? {
        content == .disabled ? nil : tint ?? (isSelected ? .accent : nil)
    }

    /// Whether the surface's edge is a control's.
    var hasControlEdge: Bool {
        isInteractive || role.isInteractive
    }

    /// The edge the surface's state calls for.
    var edge: SurfaceEdge {
        SurfaceEdge(isSelected: isSelected, isFocused: isFocused, isInvalid: isInvalid)
    }
}

/// What a surface carries, so that it can colour it to read on what it draws.
enum SurfaceContent: Hashable, CaseIterable, Sendable {
    /// Content of the app's own: text, symbols, a control's label.
    case standard
    /// The label of a control that deletes or ends something.
    case destructive
    /// The label of a disabled control.
    case disabled

    /// What a button's label is to the surface it sits on: disabled whatever its role, else destructive or standard.
    init(role: ButtonRole?, isEnabled: Bool) {
        if !isEnabled {
            self = .disabled
        } else if role == .destructive {
            self = .destructive
        } else {
            self = .standard
        }
    }

    /// The text colour of this content on the palette's neutral surfaces.
    func text<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .standard: palette.primaryText
        case .destructive: palette.danger.text
        case .disabled: palette.secondaryText
        }
    }
}

/// Which edge a surface's state calls for. An invalid surface shows as invalid even while it's focused.
enum SurfaceEdge: Hashable {
    case resting
    case selected
    case focused
    case invalid

    init(isSelected: Bool, isFocused: Bool, isInvalid: Bool) {
        self = isInvalid ? .invalid : isFocused ? .focused : isSelected ? .selected : .resting
    }
}

/// The colour of the content on a surface.
enum SurfaceForeground<Value> {
    /// The content's own colour, at `opacity`: on regular glass and system materials, which adapt to what's behind
    /// them as the system's colours do.
    case own(opacity: Double)
    /// White at `opacity`: on clear glass, whose dimming is there for white.
    case white(opacity: Double)
    /// A colour of the palette that reads on what the surface draws.
    case palette(Value)
}

extension SurfaceForeground: Equatable where Value: Equatable {}

extension SurfaceForeground where Value == Color {
    /// The style the surface gives its content.
    var shapeStyle: AnyShapeStyle {
        switch self {
        case .own(let opacity) where opacity == 1: AnyShapeStyle(.foreground)
        case .own(let opacity): AnyShapeStyle(ForegroundStyle().opacity(opacity))
        case .white(let opacity): AnyShapeStyle(Color.white.opacity(opacity))
        case .palette(let color): AnyShapeStyle(color)
        }
    }
}

/// What a surface is filled with beneath its content.
enum SurfaceFill<Value> {
    /// An opaque colour.
    case color(Value)
    /// One of the system's materials.
    case material(Theme.SurfaceMaterial.Thickness)
}

extension SurfaceFill: Equatable where Value: Equatable {}

extension Optional where Wrapped == SurfaceFill<Color> {
    /// The style a surface is filled with: its colour or material, or nothing.
    var shapeStyle: AnyShapeStyle {
        switch self {
        case .color(let color)?: AnyShapeStyle(color)
        case .material(let thickness)?: AnyShapeStyle(thickness.material)
        case nil: AnyShapeStyle(Color.clear)
        }
    }
}

/// What a surface draws, worked out from the material its theme gives its role, the theme's edges and heights, and
/// the accessibility settings, from any palette: the surface reads it from a `Palette<Color>`, and the tests measure
/// it on a `Palette<SRGBColor>`.
///
/// Every colour content takes reads on what the surface draws: the palette's text on its backgrounds, surfaces and
/// fill, and on the lighter tones of raised surfaces, which stop at the fill; a tone's text on its quiet surface; a
/// tone's content colour on its fill; and the glass surface's own colours on glass.
struct SurfaceLook<Value> {
    /// Liquid Glass as a surface draws it.
    struct LiquidGlass {
        var isClear: Bool
        var isInteractive: Bool
        var tint: Value?
    }

    /// An edge: its colour and width.
    struct Edge {
        var color: Value
        var width: Theme.BorderWidth
    }

    /// The glass drawn behind the content, or `nil` for none.
    private(set) var liquidGlass: LiquidGlass?
    /// The opacity of the black layer beneath the glass.
    private(set) var dimming: Double = 0
    /// The fill beneath the content, or `nil` for none.
    private(set) var fill: SurfaceFill<Value>?
    /// The colour of the content.
    private(set) var foreground: SurfaceForeground<Value>
    /// The edge, or `nil` for none.
    private(set) var edge: Edge?
    /// The height whose shadow the surface casts, from 0 (none) to 4.
    private(set) var elevation = 0

    /// What a surface draws for `request` with the resolved `material`, `borders`, `elevation` and `settings`, in
    /// `palette`, with `clearTint` giving a tone's tint on clear glass and `raised` the surface colour at a height.
    init(
        _ request: SurfaceRequest,
        material: Theme.SurfaceMaterial,
        borders: Theme.Borders,
        elevation: Theme.Elevation,
        settings: AccessibilityPreferences,
        palette: Palette<Value>,
        clearTint: (Tone) -> Value,
        raised: (Int) -> Value
    ) {
        var glassOutline: Value?
        switch material {
        case .glass(let base):
            var glass = base.interactive(request.isInteractive)
            if let tone = request.tone {
                glass = glass.tinted(tone)
            }
            let rendering = glass.rendering(
                reduceTransparency: settings.reducesTransparency,
                contrast: settings.contrast
            )
            let colors = GlassSurfaceColors(
                glass: glass,
                carrying: request.content,
                rendering: rendering,
                palette: palette,
                clearTint: clearTint
            )
            if case let .glass(isClear, _) = rendering {
                liquidGlass = LiquidGlass(
                    isClear: isClear,
                    isInteractive: glass.carrying(request.content).isInteractive,
                    tint: colors.tint
                )
            }
            dimming = rendering.dimming
            fill = colors.solidFill.map(SurfaceFill.color)
            foreground = colors.foreground
            glassOutline = colors.outline
        case .solid(let level):
            let height = elevation == .raised ? Theme.Elevation.clamped(level) : 0
            let base = switch request.role {
            case .background: palette.background
            case .field, .chip: palette.fill
            case .card, .bar, .floatingControl, .sheet, .menu, .overlayOnMedia: raised(height)
            }
            let colors = Self.opaque(base, for: request, in: palette)
            fill = .color(colors.fill)
            foreground = .palette(colors.content)
            self.elevation = height
        case .systemMaterial(let thickness):
            if request.tone == nil {
                fill = .material(thickness)
                foreground = request.content == .destructive
                    ? .palette(palette.danger.text)
                    : .own(opacity: request.content == .disabled ? GlassSurfaceColors<Value>.disabledOpacity : 1)
            } else {
                let colors = Self.opaque(palette.surface, for: request, in: palette)
                fill = .color(colors.fill)
                foreground = .palette(colors.content)
            }
        case .clear:
            if request.tone == nil {
                foreground = .palette(request.content.text(in: palette))
            } else {
                let colors = Self.opaque(palette.surface, for: request, in: palette)
                fill = .color(colors.fill)
                foreground = .palette(colors.content)
            }
        }
        edge = Self.edge(for: request, borders: borders, palette: palette, isGlass: liquidGlass != nil, glassOutline)
    }

    /// The fill and content colour of an opaque surface on `base`: the tone's fill and content colour on a floating
    /// surface, its quiet surface and text colour on content; else the base, with the content's text colour.
    private static func opaque(
        _ base: Value,
        for request: SurfaceRequest,
        in palette: Palette<Value>
    ) -> (fill: Value, content: Value) {
        guard let tone = request.tone else {
            return (base, request.content.text(in: palette))
        }
        let colors = palette[request.content == .destructive ? .danger : tone]
        return request.role.isFloating ? (colors.fill, colors.onFill) : (colors.surface, colors.text)
    }

    /// The edge of a surface: danger while invalid, the accent while focused or (where the theme outlines it)
    /// selected, at the theme's emphasized width; else the role's edge at rest, a control's or a separator, except on
    /// Liquid Glass, which draws its own. Glass that turned solid keeps its separator outline.
    private static func edge(
        for request: SurfaceRequest,
        borders: Theme.Borders,
        palette: Palette<Value>,
        isGlass: Bool,
        _ glassOutline: Value?
    ) -> Edge? {
        let emphasized = max(borders.emphasized, .thin)
        switch request.edge {
        case .invalid:
            return Edge(color: palette.danger.text, width: emphasized)
        case .focused:
            return Edge(color: palette.accent.text, width: emphasized)
        case .selected where borders.outlinesSelection:
            return Edge(color: palette.accent.text, width: emphasized)
        case .selected, .resting:
            break
        }
        guard !isGlass else { return nil }
        let width = borders.width(for: request.role, isInteractive: request.isInteractive)
        if width > .none {
            return Edge(color: request.hasControlEdge ? palette.outline : palette.separator, width: width)
        }
        return glassOutline.map { Edge(color: $0, width: .thin) }
    }
}

extension SurfaceLook where Value == Color {
    /// What a surface draws for `request` in `theme`.
    init(_ request: SurfaceRequest, in theme: ResolvedTheme) {
        self.init(
            request,
            material: theme.material(for: request.role),
            borders: theme.borders,
            elevation: theme.elevation,
            settings: theme.settings,
            palette: theme.palette,
            clearTint: { theme.theme.clearGlassTint($0) },
            raised: { theme.theme.raisedSurface($0) }
        )
    }

    /// The Liquid Glass to draw, or `.identity` for none.
    var glass: Glass {
        guard let liquidGlass else { return .identity }
        let glass: Glass = liquidGlass.isClear ? .clear : .regular
        return glass.tint(liquidGlass.tint).interactive(liquidGlass.isInteractive)
    }
}

extension SurfaceLook where Value == SRGBColor {
    /// The exact colours a surface draws for `request` in `theme`, in `appearance`, with `settings` (whose contrast
    /// follows the appearance's).
    init(
        _ request: SurfaceRequest,
        in theme: Theme,
        appearance: Appearance,
        settings: AccessibilityPreferences = .standard
    ) {
        var settings = settings
        settings.contrast = appearance.contrast
        let resolved = ResolvedTheme(theme: theme, settings: settings)
        self.init(
            request,
            material: resolved.material(for: request.role),
            borders: resolved.borders,
            elevation: theme.elevation,
            settings: settings,
            palette: theme.palette(for: appearance),
            clearTint: { theme.clearGlassTint($0, in: appearance) },
            raised: { theme.raisedSurface($0, in: appearance) }
        )
    }
}

/// A surface in its role's shape, from the theme's corners.
private struct RoleShapedSurface: ViewModifier {
    let request: SurfaceRequest

    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.modifier(SurfaceModifier(request: request, shape: theme.corners.shape(for: request.role)))
    }
}

/// Draws a surface in one view structure, whatever its material: switching themes or settings changes values, not
/// views, so the content keeps its identity and state.
private struct SurfaceModifier<Outline: InsettableShape>: ViewModifier {
    let request: SurfaceRequest
    let shape: Outline

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let look = SurfaceLook(request, in: theme)
        let shadow = theme.elevation.shadow(level: look.elevation)
        content
            .foregroundStyle(look.foreground.shapeStyle)
            .background {
                shape
                    .fill(look.fill.shapeStyle)
                    .shadow(color: shadow?.color ?? .clear, radius: shadow?.radius ?? 0, y: shadow?.y ?? 0)
            }
            .overlay(
                shape.strokeBorder(
                    look.edge?.color ?? .clear,
                    lineWidth: look.edge?.width.points(displayScale: displayScale) ?? 0
                )
            )
            .glassEffect(look.glass, in: shape)
            .background(Color.black.opacity(look.dimming), in: shape)
    }
}
