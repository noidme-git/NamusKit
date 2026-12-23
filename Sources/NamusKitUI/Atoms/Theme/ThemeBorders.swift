import CoreGraphics

extension Theme {
    /// How wide an edge is.
    public enum BorderWidth: Sendable, Hashable, Comparable, CaseIterable {
        /// No edge.
        case none
        /// One pixel of the screen it's drawn on.
        case hairline
        /// One point.
        case thin
        /// Two points.
        case thick

        /// The width in points on a screen of `displayScale` pixels per point.
        func points(displayScale: CGFloat) -> CGFloat {
            switch self {
            case .none: 0
            case .hairline: 1 / max(displayScale, 1)
            case .thin: 1
            case .thick: 2
            }
        }
    }

    /// The edges a theme draws: around each surface role at rest, around anything people act on, around a
    /// focused, invalid or selected surface, and the line a ``Separator`` draws between things.
    ///
    /// The edge of something people act on is the palette's ``Palette/outline``, which stands out at 3:1; any other
    /// edge is the ``Palette/separator``. A focused surface's edge is in the ``focusTone``, the accent unless the
    /// theme picks another, and an invalid one's in danger, always, so focus and errors show in every theme; a
    /// selected one's is in its tone, the accent unless it's tinted, where ``outlinesSelection`` says so. Each is the
    /// tone's text colour, which ``Theme/verify(overrides:)`` checks reads on every surface. Increase Contrast gives
    /// everything people act on and every separator at least a thin edge, and outlines selection. Differentiate
    /// Without Color outlines selection, and a surface whose tint marks a state, such as a chip in a tone, in that
    /// tone. Button Shapes (Show Borders) gives everything people act on at least a thin edge, and marks the controls
    /// drawn without a shape: a borderless icon button takes the edge round its shape, and a text button a line under
    /// its words. Liquid Glass draws its own edge, so it takes only the focused, invalid and selected ones, and those
    /// that mark a state.
    public struct Borders: Sendable, Hashable {
        private var widths: RoleValues<BorderWidth>
        /// The least edge of anything people act on: buttons, fields, chips, floating controls, and surfaces marked
        /// interactive.
        public var interactive: BorderWidth
        /// The edge of a focused, invalid or outlined selected surface; never less than ``BorderWidth/thin``.
        public var emphasized: BorderWidth {
            didSet { emphasized = max(emphasized, .thin) }
        }
        /// Whether a selected surface draws an edge in its tone, the accent unless it's tinted, as well as its colour,
        /// so selection shows by more than colour.
        public var outlinesSelection: Bool
        /// The tone of the edge around a surface with the keyboard's focus, such as a focused field: the accent by
        /// default. Pick another where the accent is too close to danger, which marks an invalid one.
        public var focusTone: Tone
        /// Whether a surface whose tint marks a state, such as a chip in a tone, draws an edge in that tone: only with
        /// Differentiate Without Color on.
        private(set) var outlinesTintedStates = false
        /// Whether a control drawn without a shape of its own shows it's a control: a borderless icon button by the
        /// ``interactive`` edge round its shape, a text button by a line under its words. Only with Button Shapes on.
        private(set) var marksBorderlessControls = false
        /// How thick a ``Separator`` is.
        public var separator: BorderWidth

        /// Creates the edges of a theme.
        ///
        /// - Parameters:
        ///   - interactive: The least edge of anything people act on. None by default.
        ///   - emphasized: The edge of a focused, invalid or outlined selected surface; at least thin.
        ///   - outlinesSelection: Whether a selected surface draws an edge in its tone, the accent unless it's
        ///     tinted.
        ///   - focusTone: The tone of a focused surface's edge; the accent by default.
        ///   - separator: How thick a separator is; a hairline by default.
        ///   - width: The edge of each role at rest.
        public init(
            interactive: BorderWidth = .none,
            emphasized: BorderWidth = .thick,
            outlinesSelection: Bool = false,
            focusTone: Tone = .accent,
            separator: BorderWidth = .hairline,
            width: (SurfaceRole) -> BorderWidth
        ) {
            widths = RoleValues(width)
            self.interactive = interactive
            self.emphasized = max(emphasized, .thin)
            self.outlinesSelection = outlinesSelection
            self.focusTone = focusTone
            self.separator = separator
        }

        /// The edge of `role` at rest.
        public subscript(role: SurfaceRole) -> BorderWidth {
            get { widths[role] }
            set { widths[role] = newValue }
        }

        /// A thin edge on fields, which people find by it, and none elsewhere; hairline separators.
        public static let standard = Borders { $0 == .field ? .thin : .none }

        /// Thin edges on cards, fields, chips, bubbles, floating controls, menus and buttons, and on selected
        /// surfaces; hairline separators.
        public static let outlined = Borders(interactive: .thin, outlinesSelection: true) { role in
            switch role {
            case .card, .field, .chip, .floatingControl, .menu, .outgoingBubble, .incomingBubble: .thin
            case .background, .bar, .sheet, .overlayOnMedia: .none
            }
        }

        /// Thick edges on everything people act on and on bubbles, thin ones on cards and menus, edges on selected
        /// surfaces, and separators a point thick.
        public static let highContrast = Borders(
            interactive: .thick,
            outlinesSelection: true,
            separator: .thin
        ) { role in
            switch role {
            case .field, .chip, .floatingControl, .outgoingBubble, .incomingBubble: .thick
            case .card, .menu, .sheet, .overlayOnMedia: .thin
            case .background, .bar: .none
            }
        }

        /// The edge of `role` at rest, or `resting` where a component's tokens give one, at least ``interactive``
        /// when people act on it: the floor no override drops below, which Increase Contrast and Button Shapes raise to
        /// thin.
        func width(for role: SurfaceRole, isInteractive: Bool, resting: BorderWidth? = nil) -> BorderWidth {
            let width = resting ?? widths[role]
            return isInteractive || role.isInteractive ? max(width, interactive) : width
        }

        /// How wide a mark is drawn where its width, not only its colour, tells two states apart, as a segmented
        /// ring's new and seen arcs do with Differentiate Without Color: the ``emphasized`` edge, at least thick,
        /// where it's `isMarked`, and a hairline where it isn't. The two are at least a point apart on any screen,
        /// where the emphasized edge at its thinnest is half a point from a hairline at 2x.
        func stateWidth(isMarked: Bool) -> BorderWidth {
            isMarked ? max(emphasized, .thick) : .hairline
        }

        /// These edges as they are drawn with `settings`.
        func resolved(for settings: AccessibilityPreferences) -> Borders {
            var borders = self
            if settings.increasesContrast {
                borders.interactive = max(interactive, .thin)
                borders.separator = max(separator, .thin)
                borders.outlinesSelection = true
            }
            if settings.differentiatesWithoutColor {
                borders.outlinesSelection = true
                borders.outlinesTintedStates = true
            }
            if settings.showsButtonShapes {
                borders.interactive = max(borders.interactive, .thin)
                borders.marksBorderlessControls = true
            }
            return borders
        }
    }
}
