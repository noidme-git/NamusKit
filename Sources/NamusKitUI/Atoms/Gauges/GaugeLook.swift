import SwiftUI

/// What the kit's gauge styles share: how a gauge's value is kept in range, and how VoiceOver reads the gauge, its
/// value as a ``PercentReading``.
enum GaugeLook {
    /// `value` kept within 0 to 1, as the share of a track it fills; a value that isn't a number counts as 0.
    static func fraction(_ value: Double) -> Double {
        TrackLook.share(value)
    }

    /// What VoiceOver hears of a gauge drawn by one of the kit's styles at `value`: one element, read by the gauge's
    /// label, with its value as a whole percentage, rounded down. The current value's own label is left to the eye:
    /// the styles ask for one that says the same percentage, since a view can't be compared with it.
    static func accessibility(value: Double) -> ViewAccessibility {
        accessibility(spokenValue: PercentReading.spokenValue(value))
    }

    /// What VoiceOver hears of a gauge drawn by one of the kit's styles that reads its value as `spokenValue`, such as
    /// a ring gauge's score out of 5: one element, read by the gauge's label, with that value.
    static func accessibility(spokenValue: ViewAccessibility.Words) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .configuration, value: spokenValue)
    }
}

extension View {
    /// Gives a gauge drawn by one of the kit's styles what ``GaugeLook/accessibility(value:)`` says.
    func gaugeAccessibility(_ configuration: GaugeStyleConfiguration) -> some View {
        viewAccessibility(GaugeLook.accessibility(value: configuration.value), configurationLabel: configuration.label)
    }

    /// Gives a gauge drawn by one of the kit's styles what ``GaugeLook/accessibility(spokenValue:)`` says of `value`.
    func gaugeAccessibility(_ configuration: GaugeStyleConfiguration, value: ViewAccessibility.Words) -> some View {
        viewAccessibility(GaugeLook.accessibility(spokenValue: value), configurationLabel: configuration.label)
    }
}
