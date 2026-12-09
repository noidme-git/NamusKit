import SwiftUI

/// What the kit's gauge styles share: how a gauge's value is kept in range, and how VoiceOver reads it.
enum GaugeLook {
    /// `value` kept within 0 to 1, as the share of a track it fills; a value that isn't a number counts as 0.
    static func fraction(_ value: Double) -> Double {
        SliderTrackLook.share(value)
    }

    /// How far below a whole percentage a share may fall from floating-point error and still count as it, so 0.29
    /// reads "29 percent", though 0.29 × 100 comes to 28.999….
    static let percentTolerance = 1e-9

    /// The share VoiceOver reads, as a whole percentage rounded down: a gauge reads "100 percent" only when it's
    /// full, never for a deal that's 99.6% claimed.
    static func spokenFraction(_ value: Double) -> Double {
        (fraction(value) * 100 + percentTolerance).rounded(.down) / 100
    }

    /// How VoiceOver reads a gauge's value: a whole percentage, in the reader's locale.
    static func spokenValue(_ value: Double) -> Text {
        Text(spokenFraction(value), format: .percent.precision(.fractionLength(0)))
    }
}

extension View {
    /// One element for a gauge drawn by one of the kit's styles: read by the gauge's label, with its value as a
    /// percentage. The current value's own label is left to the eye: the styles ask for one that says the same
    /// percentage, since a view can't be compared with it.
    func gaugeAccessibility(_ configuration: GaugeStyleConfiguration) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel { _ in configuration.label }
            .accessibilityValue(GaugeLook.spokenValue(configuration.value))
    }
}
