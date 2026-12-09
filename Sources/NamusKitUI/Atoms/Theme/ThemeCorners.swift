import SwiftUI

extension Theme {
    /// How round a theme's shapes are: four corner radii, from small controls to sheets, and whether controls are
    /// capsules.
    ///
    /// Surfaces take their shape from their role: cards the large radius, fields, banners and bubbles the medium
    /// one, sheets the extra large one, and chips, buttons and floating controls are capsules or rounded rectangles.
    /// Corners are continuous, as Apple draws them. For a shape inset inside another, such as a card's image, use
    /// SwiftUI's `ConcentricRectangle`, which takes its corners from the shape it sits in. A bubble in a run takes the
    /// small radius where it meets the next, and a tail where ``drawsBubbleTails`` says (see ``BubbleShape``).
    public struct Corners: Sendable, Hashable {
        /// Tags, badges, small tiles and thumbnails.
        public var small: CGFloat
        /// Fields, banners, tiles; buttons that aren't capsules.
        public var medium: CGFloat
        /// Cards and grouped sections.
        public var large: CGFloat
        /// Sheets and floating panels.
        public var extraLarge: CGFloat
        /// The shape of chips, badges, buttons and floating controls.
        public var controls: ControlShape
        /// Whether the first bubble of a run points at its author's side with a tail. Without tails, bubbles are
        /// rounded rectangles that keep no room for one.
        public var drawsBubbleTails: Bool

        /// Creates corners from their radii, in points, the shape of controls, and whether bubbles have tails.
        public init(
            small: CGFloat,
            medium: CGFloat,
            large: CGFloat,
            extraLarge: CGFloat,
            controls: ControlShape,
            drawsBubbleTails: Bool = true
        ) {
            self.small = small
            self.medium = medium
            self.large = large
            self.extraLarge = extraLarge
            self.controls = controls
            self.drawsBubbleTails = drawsBubbleTails
        }

        /// Nearly square: radii of 2, 4, 6 and 8 points, and rounded-rectangle controls.
        public static let sharp = Corners(small: 2, medium: 4, large: 6, extraLarge: 8, controls: .roundedRectangle)

        /// Apple's usual radii of 8, 12, 20 and 28 points, and capsule controls.
        public static let rounded = Corners(small: 8, medium: 12, large: 20, extraLarge: 28, controls: .capsule)

        /// Soft and large: radii of 12, 18, 28 and 36 points, and capsule controls.
        public static let round = Corners(small: 12, medium: 18, large: 28, extraLarge: 36, controls: .capsule)

        /// The whole scale, smallest first.
        var scale: [CGFloat] {
            [small, medium, large, extraLarge]
        }

        /// The shape of a surface in `role`.
        func shape(for role: SurfaceRole) -> SurfaceShape {
            switch role {
            case .background: .rectangle
            case .card: .roundedRectangle(radius: large)
            case .field, .outgoingBubble, .incomingBubble: .roundedRectangle(radius: medium)
            case .chip: smallControl
            case .bar, .floatingControl, .overlayOnMedia: control
            case .sheet: .roundedRectangle(radius: extraLarge)
            case .menu: .roundedRectangle(radius: large)
            }
        }

        /// The shape of a small control or mark, such as a chip or a badge.
        var smallControl: SurfaceShape {
            controls == .capsule ? .capsule : .roundedRectangle(radius: small)
        }

        /// The shape of a control, such as a floating one.
        var control: SurfaceShape {
            controls == .capsule ? .capsule : .roundedRectangle(radius: medium)
        }

        /// The shape of a button.
        var button: ButtonBorderShape {
            controls == .capsule ? .capsule : .roundedRectangle(radius: medium)
        }

        /// The shape of a control as tall as it's wide, such as an icon button, a slider's thumb or a swatch: a circle
        /// where controls are capsules, else the medium radius, as a button's.
        var squareControl: SurfaceShape {
            controls == .capsule ? .circle : .roundedRectangle(radius: medium)
        }
    }
}

extension Theme {
    /// The shape of chips, badges, buttons and floating controls.
    public enum ControlShape: Sendable, Hashable, CaseIterable {
        /// Fully rounded ends.
        case capsule
        /// A rounded rectangle: the small radius for chips and badges, the medium one for buttons and floating
        /// controls.
        case roundedRectangle
    }
}

/// A surface's shape as its theme draws it: a rectangle, a continuous rounded rectangle, a capsule or a circle. One
/// shape type for all of them, so a surface keeps its identity when its theme changes its corners.
struct SurfaceShape: InsettableShape, Hashable {
    enum Kind: Hashable {
        case rectangle
        case roundedRectangle(radius: CGFloat)
        case capsule
        case circle
    }

    var kind: Kind
    private var inset: CGFloat = 0

    init(_ kind: Kind) {
        self.kind = kind
    }

    /// A rectangle, without rounded corners.
    static let rectangle = SurfaceShape(.rectangle)

    /// Fully rounded ends.
    static let capsule = SurfaceShape(.capsule)

    /// A circle, centred, as wide as the shorter side.
    static let circle = SurfaceShape(.circle)

    /// A rectangle with continuous corners of `radius`.
    static func roundedRectangle(radius: CGFloat) -> SurfaceShape {
        SurfaceShape(.roundedRectangle(radius: radius))
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        switch kind {
        case .rectangle:
            return Rectangle().path(in: rect)
        case .roundedRectangle(let radius):
            return RoundedRectangle(cornerRadius: max(radius - inset, 0), style: .continuous).path(in: rect)
        case .capsule:
            return Capsule(style: .continuous).path(in: rect)
        case .circle:
            return Circle().path(in: rect)
        }
    }

    nonisolated func inset(by amount: CGFloat) -> SurfaceShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}
