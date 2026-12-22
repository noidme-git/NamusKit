import SwiftUI

extension Theme {
    /// How much width a screen is given: compact, for one column, or regular, with room for a side column.
    public enum WidthClass: Sendable, Hashable, CaseIterable {
        /// A phone held upright, a narrow window, a column of a split view: one column.
        case compact
        /// A tablet, a wide window, a phone held sideways where the system gives it a regular width: room for a
        /// side column beside the main content, and for more columns in a grid.
        case regular
    }

    /// The measures a ``Layout`` takes at one width class, in points, at the regular density.
    public struct LayoutMetrics: Sendable, Hashable {
        /// The space between the screen's edges and its content, at its leading and trailing edges. A negative
        /// margin is drawn as none.
        public var margin: CGFloat
        /// The space between two columns, and between the rows of a grid. A negative gutter is drawn as none.
        public var gutter: CGFloat
        /// The narrowest a grid's column may be, such as one card: a grid takes as many columns as fit at least
        /// this wide, and always one.
        public var minimumColumnWidth: CGFloat
        /// The widest a column of words and rows may be, so its lines stay short enough to read: on a wider
        /// screen the column keeps this width, in the middle. A grid fills the width instead.
        public var readableWidth: CGFloat

        /// Creates the measures of one width class, in points, at the regular density.
        ///
        /// - Parameters:
        ///   - margin: The space between the screen's edges and its content.
        ///   - gutter: The space between two columns, and between the rows of a grid.
        ///   - minimumColumnWidth: The narrowest a grid's column may be.
        ///   - readableWidth: The widest a column of words and rows may be.
        public init(margin: CGFloat, gutter: CGFloat, minimumColumnWidth: CGFloat, readableWidth: CGFloat) {
            self.margin = margin
            self.gutter = gutter
            self.minimumColumnWidth = minimumColumnWidth
            self.readableWidth = readableWidth
        }
    }

    /// How a theme lays out a screen at each width it's given: the margins between the screen's edges and its content,
    /// the gutter between columns, the narrowest a grid's column may be, the widest a column of words and rows may be,
    /// the width of a column beside the main content, and how much of the screen's height a panel under its main view
    /// takes.
    ///
    /// The kit's templates lay every screen out with it, so a theme decides a screen's grid as it decides its spacing.
    /// The width class comes from the width a screen is given, never from the device or how it's held: compact where
    /// the system says the width is compact, as on a phone held upright, or where a screen is given less than
    /// ``regularMinimumWidth``, as in a narrow window or a column of a split view; regular otherwise. At a regular
    /// width a template puts a side column, such as a summary or a gallery, beside its main content; at a compact
    /// width, and at accessibility text sizes at any width, it lays out one column.
    ///
    /// ```swift
    /// var layout = Theme.Layout.standard
    /// layout.sideColumnWidth = 300
    /// layout.regular.minimumColumnWidth = 200
    /// let theme = Theme(brand: brand, layout: layout)
    /// #expect(theme.verify().isEmpty)
    /// ```
    ///
    /// The measures are at the regular density, in points. The theme's ``Density`` scales the margins and gutters,
    /// which are space, as it scales all space; the widths and the panel's shares stay as they are. Draw with
    /// ``ResolvedTheme/layout``, which is at the density where a view is drawn. ``verify(overrides:)`` checks that the
    /// side column leaves the main column room. Every built-in family takes the ``standard`` layout.
    ///
    /// Pure value code: it writes nothing to the log.
    public struct Layout: Sendable, Hashable {
        /// The measures at a compact width.
        public var compact: LayoutMetrics
        /// The measures at a regular width.
        public var regular: LayoutMetrics
        /// The width of a column beside the main content at a regular width, such as a summary or a gallery, in
        /// points.
        public var sideColumnWidth: CGFloat
        /// The least width a screen can be given and count as regular, in points: below it a screen is compact
        /// whatever the system says, and at it and above it, regular unless the system says compact.
        public var regularMinimumWidth: CGFloat
        /// The share of a screen's height, from 0 to 1, that a panel under the screen's main view takes, such as a
        /// place picker's places under its map, or a stream's chat over its player: as a sheet at its medium height,
        /// so the view above stays in sight. A share outside 0 to 1 is drawn as the nearer end.
        public var panelShare: CGFloat
        /// The share a panel takes instead at accessibility text sizes, where ``ResolvedTheme/stacksContent``: larger
        /// than ``panelShare``, so the panel's rows, grown with the text, still show more than one at a time.
        public var stackedPanelShare: CGFloat

        /// Creates a layout from its measures at each width class.
        ///
        /// - Parameters:
        ///   - compact: The measures at a compact width.
        ///   - regular: The measures at a regular width.
        ///   - sideColumnWidth: The width of a column beside the main content at a regular width.
        ///   - regularMinimumWidth: The least width a screen can be given and count as regular.
        ///   - panelShare: The share of a screen's height a panel under its main view takes; half by default.
        ///   - stackedPanelShare: The share a panel takes at accessibility text sizes; three quarters by default.
        public init(
            compact: LayoutMetrics,
            regular: LayoutMetrics,
            sideColumnWidth: CGFloat,
            regularMinimumWidth: CGFloat,
            panelShare: CGFloat = 0.5,
            stackedPanelShare: CGFloat = 0.75
        ) {
            self.compact = compact
            self.regular = regular
            self.sideColumnWidth = sideColumnWidth
            self.regularMinimumWidth = regularMinimumWidth
            self.panelShare = panelShare
            self.stackedPanelShare = stackedPanelShare
        }

        /// The kit's layout, which every built-in family takes, from the theme's spacing: margins of 16 points and
        /// gutters of 12 at a compact width, 24 and 16 at a regular one (``Spacing/large`` and ``Spacing/medium``,
        /// then ``Spacing/xLarge`` and ``Spacing/large``); a grid's columns at least 144 points wide compact and 180
        /// regular, so a phone held upright shows two; lines of words at most 672 points; a side column 320 points
        /// wide; regular from 600 points; and a panel under a screen's main view half the screen's height, as a
        /// sheet's medium height, and three quarters of it at accessibility text sizes.
        public static let standard = Layout(
            compact: LayoutMetrics(margin: 16, gutter: 12, minimumColumnWidth: 144, readableWidth: 672),
            regular: LayoutMetrics(margin: 24, gutter: 16, minimumColumnWidth: 180, readableWidth: 672),
            sideColumnWidth: 320,
            regularMinimumWidth: 600,
            panelShare: 0.5,
            stackedPanelShare: 0.75
        )

        /// The measures at `widthClass`.
        public subscript(widthClass: WidthClass) -> LayoutMetrics {
            switch widthClass {
            case .compact: compact
            case .regular: regular
            }
        }

        /// The width class of a screen given `width` points, where the system gives `sizeClass` as its horizontal size
        /// class, or none, as on the Mac: compact where the size class is compact or the width is under
        /// ``regularMinimumWidth``, else regular.
        ///
        /// - Parameters:
        ///   - width: The width the screen is given, in points, its margins included.
        ///   - sizeClass: The system's horizontal size class where the screen is drawn; nil where it gives none.
        public func widthClass(forWidth width: CGFloat, sizeClass: UserInterfaceSizeClass?) -> WidthClass {
            sizeClass == .compact || !(width >= regularMinimumWidth) ? .compact : .regular
        }

        /// The width class of the screen around content `width` points wide that sits between the screen's margins,
        /// as a template's content does: the class of a screen that wide with the regular margin at each side, so the
        /// content lays out at the class the template around it chose. A screen narrower than ``regularMinimumWidth``
        /// by less than the two margins' difference, with the compact margins, can't be told from a regular one by
        /// its content's width; it's taken as regular.
        func widthClass(forContentWidth width: CGFloat, sizeClass: UserInterfaceSizeClass?) -> WidthClass {
            widthClass(forWidth: width + 2 * TokenSafety.length(regular.margin), sizeClass: sizeClass)
        }

        /// The share of a screen's height a panel under its main view takes where the theme stacks content, at
        /// accessibility text sizes, or doesn't: ``stackedPanelShare`` or ``panelShare``, kept from 0 to 1.
        func panelShare(stacksContent: Bool) -> CGFloat {
            TokenSafety.share(stacksContent ? stackedPanelShare : panelShare)
        }

        /// How many columns a grid takes in `width` points at `widthClass`: as many as fit, each at least the
        /// narrowest column wide, between the margins and with a gutter between each two; always at least one. At
        /// accessibility text sizes lay out one column instead, as ``ResolvedTheme/stacksContent`` says.
        ///
        /// - Parameters:
        ///   - width: The width the grid is given, in points, its margins included.
        ///   - widthClass: The width class it's drawn at.
        public func columns(fitting width: CGFloat, in widthClass: WidthClass) -> Int {
            let metrics = self[widthClass]
            let margin = TokenSafety.length(metrics.margin)
            let gutter = TokenSafety.length(metrics.gutter)
            let column = max(TokenSafety.length(metrics.minimumColumnWidth), 1)
            let room = (width - 2 * margin + gutter) / (column + gutter)
            guard room.isFinite, room >= 2 else { return 1 }
            return Int(room.rounded(.down))
        }

        /// How wide the main column is beside the side column in `width` points at a regular width: what's left
        /// between the margins after the side column and a gutter.
        func mainColumnWidth(besideSideColumnIn width: CGFloat) -> CGFloat {
            width - 2 * TokenSafety.length(regular.margin) - TokenSafety.length(regular.gutter)
                - TokenSafety.length(sideColumnWidth)
        }

        /// Whether the side column leaves the main column at least the narrowest column wide at the narrowest regular
        /// width: what ``Theme/verify(overrides:)`` checks.
        var sideColumnFits: Bool {
            mainColumnWidth(besideSideColumnIn: regularMinimumWidth) >= TokenSafety.length(regular.minimumColumnWidth)
        }

        /// This layout at `density`: its margins and gutters scaled onto the 2-point grid, a negative one as none; its
        /// widths as they are.
        func scaled(for density: Density) -> Layout {
            var layout = self
            layout.compact = compact.spaced(by: density.scale)
            layout.regular = regular.spaced(by: density.scale)
            return layout
        }
    }
}

extension Theme.LayoutMetrics {
    /// These measures with the margin and gutter multiplied by `scale`, on the 2-point grid; a negative one, or none,
    /// as none.
    fileprivate func spaced(by scale: CGFloat) -> Self {
        func space(_ value: CGFloat) -> CGFloat {
            let length = TokenSafety.length(value)
            return length == 0 ? 0 : Spacing.onGrid(length * scale)
        }
        var metrics = self
        metrics.margin = space(margin)
        metrics.gutter = space(gutter)
        return metrics
    }
}
