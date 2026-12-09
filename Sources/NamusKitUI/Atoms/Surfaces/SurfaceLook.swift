import SwiftUI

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
    case material(Theme.MaterialThickness)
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
    /// The separator outline of glass turned solid, which stays its edge at rest.
    private var solidGlassOutline: Value?

    /// What a surface draws for `request` with the resolved `material`, `borders`, `elevation`, `opacities` and
    /// `settings`, in `palette`, with `clearTint` giving a tone's tint on clear glass and `raised` the surface colour
    /// at a height.
    /// A solid surface stands at its material's height plus the request's raise, which gives it both the shadow and
    /// the lighter tone of that height, where the theme shows height.
    init(
        _ request: SurfaceRequest,
        material: Theme.SurfaceMaterial,
        borders: Theme.Borders,
        elevation: Theme.Elevation,
        opacities: Theme.Opacities,
        settings: AccessibilityPreferences,
        palette: Palette<Value>,
        clearTint: (Tone) -> Value,
        raised: (Int) -> Value
    ) {
        switch material {
        case .glass(let glass):
            self.init(
                on: glass,
                for: request,
                opacities: opacities,
                settings: settings,
                palette: palette,
                clearTint: clearTint
            )
        case .solid(let level):
            let height = elevation.showsHeight ? Theme.Elevation.clamped(level + request.raise) : 0
            let base = switch request.role {
            case .background: palette.background
            case .field, .chip: palette.fill
            case .card, .bar, .floatingControl, .sheet, .menu, .overlayOnMedia, .outgoingBubble, .incomingBubble:
                raised(height)
            }
            self.init(opaqueOn: base, for: request, in: palette)
            self.elevation = height
        case .tinted(let tone):
            var tinted = request
            tinted.tint = request.tint ?? tone
            self.init(opaqueOn: palette.surface, for: tinted, in: palette)
        case .systemMaterial(let thickness) where request.tone == nil:
            self.init(foreground: request.content == .destructive
                ? .palette(palette.danger.text)
                : .own(opacity: request.content.opacity(in: opacities)))
            fill = .material(thickness)
        case .clear where request.tone == nil:
            self.init(foreground: .palette(request.content.text(in: palette)))
        case .systemMaterial, .clear:
            self.init(opaqueOn: palette.surface, for: request, in: palette)
        }
        edge = Self.edge(
            for: request,
            borders: borders,
            palette: palette,
            isGlass: liquidGlass != nil,
            solidGlassOutline
        )
    }

    /// A surface that colours its content `foreground` and draws nothing yet.
    private init(foreground: SurfaceForeground<Value>) {
        self.foreground = foreground
    }

    /// An opaque surface on `base`: the tone's fill and content colour on a floating surface, its quiet surface and
    /// text colour on content; else the base, with the content's text colour.
    private init(opaqueOn base: Value, for request: SurfaceRequest, in palette: Palette<Value>) {
        guard let tone = request.tone else {
            self.init(foreground: .palette(request.content.text(in: palette)))
            fill = .color(base)
            return
        }
        let colors = palette[request.content == .destructive ? .danger : tone]
        let (fill, content) = request.role.isFloating ? (colors.fill, colors.onFill) : (colors.surface, colors.text)
        self.init(foreground: .palette(content))
        self.fill = .color(fill)
    }

    /// Glass for `request`: tinted in its tone, reacting to touch where people act on it, and turned regular or solid
    /// as the settings ask.
    private init(
        on base: GlassSurface,
        for request: SurfaceRequest,
        opacities: Theme.Opacities,
        settings: AccessibilityPreferences,
        palette: Palette<Value>,
        clearTint: (Tone) -> Value
    ) {
        var glass = base.interactive(request.isInteractive)
        if let tone = request.tone {
            glass = glass.tinted(tone)
        }
        let rendering = glass.rendering(reduceTransparency: settings.reducesTransparency, contrast: settings.contrast)
        let colors = GlassSurfaceColors(
            glass: glass,
            carrying: request.content,
            rendering: rendering,
            opacities: opacities,
            palette: palette,
            clearTint: clearTint
        )
        self.init(foreground: colors.foreground)
        if case let .glass(isClear, _) = rendering {
            liquidGlass = LiquidGlass(
                isClear: isClear,
                isInteractive: glass.carrying(request.content).isInteractive,
                tint: colors.tint
            )
        }
        dimming = rendering.dimming
        fill = colors.solidFill.map(SurfaceFill.color)
        solidGlassOutline = colors.outline
    }

    /// The edge of a surface: danger while invalid, the theme's focus tone while focused, and its tone (its selected
    /// tone unless it's tinted) while selected, where the theme outlines selection, or while its tint marks a state,
    /// where the theme outlines those, as it does with Differentiate Without Color; each at the theme's emphasized
    /// width. Else the role's edge at rest, or the one its component's tokens give, a control's or a separator, except
    /// on Liquid Glass, which draws its own. A surface that shows its boundary takes a control's edge, at least thin,
    /// wherever it isn't glass; any other glass that turned solid keeps its separator outline.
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
            return Edge(color: palette[borders.focusTone].text, width: emphasized)
        case .selected where borders.outlinesSelection, .tintedState where borders.outlinesTintedStates:
            return Edge(color: palette[request.tone ?? request.selectedTone].text, width: emphasized)
        case .selected, .tintedState, .resting:
            break
        }
        guard !isGlass else { return nil }
        let width = borders.width(for: request.role, isInteractive: request.isInteractive, resting: request.restingEdge)
        if request.showsBoundary {
            return Edge(color: palette.outline, width: max(width, .thin))
        }
        if width > .none {
            return Edge(color: request.hasControlEdge ? palette.outline : palette.separator, width: width)
        }
        return glassOutline.map { Edge(color: $0, width: .thin) }
    }
}

extension SurfaceLook: Equatable where Value: Equatable {}

extension SurfaceLook.LiquidGlass: Equatable where Value: Equatable {}

extension SurfaceLook.Edge: Equatable where Value: Equatable {}

extension SurfaceLook where Value == Color {
    /// What a surface draws for `request` in `theme`.
    init(_ request: SurfaceRequest, in theme: ResolvedTheme) {
        self.init(
            request,
            material: theme.material(for: request),
            borders: theme.borders,
            elevation: theme.elevation,
            opacities: theme.opacities,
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
            material: resolved.material(for: request),
            borders: resolved.borders,
            elevation: theme.elevation,
            opacities: theme.opacities,
            settings: settings,
            palette: theme.palette(for: appearance),
            clearTint: { theme.clearGlassTint($0, in: appearance) },
            raised: { theme.raisedSurface($0, in: appearance) }
        )
    }
}
