import SwiftUI

/// What the kit's gauge styles share: how a gauge's value is kept in range, and how VoiceOver reads it.
enum GaugeLook {
    /// `value` kept within 0 to 1; a value that isn't a number counts as 0.
    static func fraction(_ value: Double) -> Double {
        value.isNaN ? 0 : min(max(value, 0), 1)
    }

    /// The share VoiceOver reads, as a whole percentage rounded down: a gauge reads "100 percent" only when it's
    /// full, never for a deal that's 99.6% claimed.
    static func spokenFraction(_ value: Double) -> Double {
        (fraction(value) * 100).rounded(.down) / 100
    }

    /// How VoiceOver reads a gauge's value: a whole percentage, in the reader's locale.
    static func spokenValue(_ value: Double) -> Text {
        Text(spokenFraction(value), format: .percent.precision(.fractionLength(0)))
    }
}

extension View {
    /// One element for a gauge drawn by one of the kit's styles: read by the gauge's label, with its value as a
    /// percentage. The current value's own label is left to the eye, since the percentage says the same.
    func gaugeAccessibility(_ configuration: GaugeStyleConfiguration) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel { _ in configuration.label }
            .accessibilityValue(GaugeLook.spokenValue(configuration.value))
    }
}
