import SwiftUI

extension Theme {
    /// The sizes the kit's controls share, by control size: the space inside a button or a chip, the side of a small
    /// control people pick or drag, and a ring's diameter.
    ///
    /// The values are at the regular density, before Dynamic Type; the theme's ``Density`` scales them, so draw with
    /// ``ResolvedTheme/sizes``, which is at the density where a view is drawn. Each view picks its size from the
    /// environment's `controlSize`. A size only one component uses is that component's, in its tokens (such as
    /// ``IconButtonTokens``), so this group stays small.
    ///
    /// ```swift
    /// let sizes = Theme.Sizes(
    ///     controlPadding: { Theme.Sizes.standard.controlPadding($0).scaled(by: 1.2) },
    ///     controlSide: Theme.Sizes.standard.controlSide,
    ///     ringDiameter: Theme.Sizes.standard.ringDiameter
    /// )
    /// let theme = Theme(brand: brand, sizes: sizes)
    /// ```
    ///
    /// Taps always count over at least ``HitArea/minimumSize``, whatever the sizes: a control drawn smaller takes taps
    /// beyond its edges.
    public struct Sizes: Sendable, Hashable {
        private var paddings: ControlSizeValues<ControlPadding>
        private var sides: ControlSizeValues<CGFloat>
        private var rings: ControlSizeValues<CGFloat>

        /// Creates sizes from their value at each control size, in points, at the regular density. A negative value
        /// is drawn as zero.
        ///
        /// - Parameters:
        ///   - controlPadding: The space inside a button or a chip of each size, around its label.
        ///   - controlSide: The side of a small control of each size that people pick or drag, such as a swatch or a
        ///     slider's thumb.
        ///   - ringDiameter: The diameter of a ring of each size, such as a ring gauge or a progress ring.
        public init(
            controlPadding: (ControlSize) -> ControlPadding,
            controlSide: (ControlSize) -> CGFloat,
            ringDiameter: (ControlSize) -> CGFloat
        ) {
            paddings = ControlSizeValues { controlPadding($0).clamped }
            sides = ControlSizeValues { max(controlSide($0), 0) }
            rings = ControlSizeValues { max(ringDiameter($0), 0) }
        }

        private init(
            paddings: ControlSizeValues<ControlPadding>,
            sides: ControlSizeValues<CGFloat>,
            rings: ControlSizeValues<CGFloat>
        ) {
            self.paddings = paddings
            self.sides = sides
            self.rings = rings
        }

        /// The space inside a button or a chip of `size`, around its label.
        public func controlPadding(_ size: ControlSize) -> ControlPadding {
            paddings[size]
        }

        /// The side of a small control of `size` that people pick or drag, such as a swatch or a slider's thumb,
        /// before Dynamic Type.
        public func controlSide(_ size: ControlSize) -> CGFloat {
            sides[size]
        }

        /// The diameter of a ring of `size`, such as a ring gauge or a progress ring, before Dynamic Type.
        public func ringDiameter(_ size: ControlSize) -> CGFloat {
            rings[size]
        }

        /// The kit's sizes: padding from 4 by 8 points at the mini size to 18 by 24 at the extra large one (10 by 16
        /// at the regular size), sides from 20 to 40 points (28, as the system slider's thumb), and rings from 32 to
        /// 80 points (52).
        public static let standard = Sizes(
            controlPadding: { size in
                switch size {
                case .mini: ControlPadding(vertical: 4, horizontal: 8)
                case .small: ControlPadding(vertical: 6, horizontal: 12)
                case .large: ControlPadding(vertical: 14, horizontal: 20)
                case .extraLarge: ControlPadding(vertical: 18, horizontal: 24)
                default: ControlPadding(vertical: 10, horizontal: 16)
                }
            },
            controlSide: { size in
                switch size {
                case .mini: 20
                case .small: 24
                case .large: 34
                case .extraLarge: 40
                default: 28
                }
            },
            ringDiameter: { size in
                switch size {
                case .mini: 32
                case .small: 40
                case .large: 64
                case .extraLarge: 80
                default: 52
                }
            }
        )

        /// These sizes at `density`: padding scaled and rounded to whole points, so each size keeps more than the one
        /// below it; sides and rings scaled onto the 2-point grid.
        func scaled(for density: Density) -> Sizes {
            let scale = density.scale
            return Sizes(
                paddings: paddings.map { $0.scaled(by: scale) },
                sides: sides.map { Spacing.onGrid($0 * scale) },
                rings: rings.map { Spacing.onGrid($0 * scale) }
            )
        }
    }

    /// The space inside a control, above and below its label and before and after it.
    public struct ControlPadding: Sendable, Hashable {
        /// The space above and below the label, in points.
        public var vertical: CGFloat
        /// The space before and after the label, in points.
        public var horizontal: CGFloat

        /// Creates padding from the space above and below the label and before and after it, in points.
        public init(vertical: CGFloat, horizontal: CGFloat) {
            self.vertical = vertical
            self.horizontal = horizontal
        }

        /// This padding scaled by `scale`, in whole points.
        public func scaled(by scale: CGFloat) -> ControlPadding {
            ControlPadding(vertical: (vertical * scale).rounded(), horizontal: (horizontal * scale).rounded())
        }

        /// This padding with no negative side.
        var clamped: ControlPadding {
            ControlPadding(vertical: max(vertical, 0), horizontal: max(horizontal, 0))
        }
    }
}

/// One value for each control size. A size the kit doesn't know yet takes the regular size's value.
struct ControlSizeValues<Value> {
    private var mini: Value
    private var small: Value
    private var regular: Value
    private var large: Value
    private var extraLarge: Value

    /// Makes the value for each size.
    init(_ make: (ControlSize) -> Value) {
        mini = make(.mini)
        small = make(.small)
        regular = make(.regular)
        large = make(.large)
        extraLarge = make(.extraLarge)
    }

    /// The value for `size`.
    subscript(size: ControlSize) -> Value {
        switch size {
        case .mini: mini
        case .small: small
        case .large: large
        case .extraLarge: extraLarge
        default: regular
        }
    }

    /// The values with each one transformed.
    func map<Result>(_ transform: (Value) -> Result) -> ControlSizeValues<Result> {
        ControlSizeValues<Result> { transform(self[$0]) }
    }
}

extension ControlSizeValues: Sendable where Value: Sendable {}
extension ControlSizeValues: Equatable where Value: Equatable {}
extension ControlSizeValues: Hashable where Value: Hashable {}
