import SwiftUI

/// What the kit's gauge styles share: how a gauge's value is kept in range, and one element for VoiceOver that reads
/// it as a ``PercentReading``.
enum GaugeLook {
    /// `value` kept within 0 to 1, as the share of a track it fills; a value that isn't a number counts as 0.
    static func fraction(_ value: Double) -> Double {
        SliderTrackLook.share(value)
    }
}

extension View {
    /// One element for a gauge drawn by one of the kit's styles: read by the gauge's label, with its value as a
    /// percentage. The current value's own label is left to the eye: the styles ask for one that says the same
    /// percentage, since a view can't be compared with it.
    func gaugeAccessibility(_ configuration: GaugeStyleConfiguration) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel { _ in configuration.label }
            .accessibilityValue(PercentReading.spokenValue(configuration.value))
    }
}
