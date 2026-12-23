import CoreGraphics

extension Theme {
    /// How a theme shows a control's state by fading or settling it: how far a pressed control dims and settles, how
    /// far disabled content fades, and how faint a pulsing placeholder gets; and how dark the screen behind a view that
    /// holds a person's attention goes, such as a held item's menu.
    ///
    /// Start from the standard values and change the ones you want:
    ///
    /// ```swift
    /// var opacities = Theme.Opacities.standard
    /// opacities.pressed = 0.6
    /// let theme = Theme(brand: brand, opacities: opacities)
    /// ```
    ///
    /// Each value is a fraction from 0 to 1, and one set outside that range is kept within it. Reduce Motion is applied
    /// where the values are drawn, through the theme's motion: with it on, a pressed control dims but doesn't settle,
    /// and nothing pulses. Disabled content is exempt from contrast requirements, so the disabled value isn't checked
    /// for contrast.
    public struct Opacities: Sendable, Hashable {
        /// How opaque a pressed control is drawn, so the press shows on any surface: 0.75 in the standard values.
        public var pressed: Double {
            didSet { pressed = Self.fraction(pressed) }
        }

        /// How large a pressed control is drawn, as a share of its size: it settles a little, 0.97 in the standard
        /// values, unless motion is reduced or the control is on Liquid Glass, which answers a press itself.
        public var pressedScale: CGFloat {
            didSet { pressedScale = Self.fraction(pressedScale) }
        }

        /// How opaque disabled content that keeps colours of its own is drawn, such as a label on glass or a swatch,
        /// so it fades on any background: 0.5 in the standard values. Disabled content that takes a palette colour
        /// turns the palette's quieter text colour instead.
        public var disabled: Double {
            didSet { disabled = Self.fraction(disabled) }
        }

        /// The faintest a pulsing view gets, halfway through each pulse, such as a placeholder while its content
        /// loads: 0.45 in the standard values.
        public var pulseFloor: Double {
            didSet { pulseFloor = Self.fraction(pulseFloor) }
        }

        /// How opaque the black laid over the screen behind a view that holds a person's attention until it closes is,
        /// such as a held item's menu: 0.4 in the standard values, dark enough to set the view apart and light enough
        /// to keep the screen it came from in sight. Nothing is read on it, so it isn't checked for contrast.
        public var backdropDimming: Double {
            didSet { backdropDimming = Self.fraction(backdropDimming) }
        }

        /// Creates the values, each a fraction from 0 to 1.
        ///
        /// - Parameters:
        ///   - pressed: How opaque a pressed control is drawn.
        ///   - pressedScale: How large a pressed control is drawn, as a share of its size.
        ///   - disabled: How opaque disabled content that keeps colours of its own is drawn.
        ///   - pulseFloor: The faintest a pulsing view gets.
        ///   - backdropDimming: How opaque the black over the screen behind a view that holds a person's attention is.
        public init(
            pressed: Double = 0.75,
            pressedScale: CGFloat = 0.97,
            disabled: Double = 0.5,
            pulseFloor: Double = 0.45,
            backdropDimming: Double = 0.4
        ) {
            self.pressed = Self.fraction(pressed)
            self.pressedScale = Self.fraction(pressedScale)
            self.disabled = Self.fraction(disabled)
            self.pulseFloor = Self.fraction(pulseFloor)
            self.backdropDimming = Self.fraction(backdropDimming)
        }

        /// The kit's values: a pressed control at 0.75 and 97% of its size, disabled content at half, a pulse down to
        /// 0.45, and the screen behind a view that holds a person's attention under black at 0.4.
        public static let standard = Opacities()

        /// `value` kept from 0 to 1; 1 when it isn't a number.
        private static func fraction<Value: BinaryFloatingPoint>(_ value: Value) -> Value {
            value.isNaN ? 1 : min(max(value, 0), 1)
        }
    }
}
