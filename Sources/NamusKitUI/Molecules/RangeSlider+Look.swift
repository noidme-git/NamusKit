import SwiftUI

/// What VoiceOver hears of a slider's thumbs, and when moving one plays the selection haptic.
enum RangeSliderLook {
    /// What VoiceOver hears of `thumb` at `value`: one adjustable element, named by the title and which end it is,
    /// "Price, minimum", or by the title alone for one value, with the value written by `format` as its value. Voice
    /// Control answers to the same name.
    static func thumbAccessibility<Format: FormatStyle & Sendable>(
        _ thumb: RangeSliderThumb,
        title: Text,
        value: Double,
        format: Format
    ) -> ViewAccessibility where Format.FormatInput == Double, Format.FormatOutput == String {
        let name = ViewAccessibility.Words.given(name(of: thumb, title: title))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(name),
            value: .formatted(value, format: format),
            adjustment: ViewAccessibility.Adjustment(
                increment: StepDirection.increment,
                decrement: StepDirection.decrement
            ),
            inputLabels: [name],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// "Price, minimum", "Price, maximum", or "Price" for one value.
    static func name(of thumb: RangeSliderThumb, title: Text) -> Text {
        switch thumb {
        case .lower:
            Text(
                "\(title), minimum",
                bundle: #bundle,
                comment: "VoiceOver's name for a range slider's lower thumb: the slider's title, then minimum."
            )
        case .upper:
            Text(
                "\(title), maximum",
                bundle: #bundle,
                comment: "VoiceOver's name for a range slider's upper thumb: the slider's title, then maximum."
            )
        case .value:
            title
        }
    }

    /// Whether a change of a value plays the theme's selection haptic: on a scale with steps, as a value lands on each
    /// one. Never on a scale with none, where a value changes as often as the finger moves, nor in a part of another
    /// control, whose value also moves on its own, as a playing video's position does.
    static func playsSelectionHaptic(on scale: SliderScale, isPart: Bool) -> Bool {
        scale.step > 0 && !isPart
    }
}
