import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    // swiftlint:disable cyclomatic_complexity
    /// What VoiceOver gets from one of the controls' samples.
    static func controlReading(of sample: ControlSample) -> Reading {
        switch sample {
        case .legibilityScrim:
            .hidden(LegibilityScrimLook.accessibility)
        case .concealed:
            .element(ConcealedLook.coverAccessibility(label: Text(verbatim: "Visible once you accept")))
        case .concealedText:
            .element(ConcealedLook.coverAccessibility(label: Text(verbatim: "Shared after you connect")))
        case .flowStack, .flowStackCentered:
            .addsNothing("A flow only lays out its views, which read themselves in order")
        case .sliderThumb:
            .controlPart(SliderThumbLook.accessibility)
        case .filledTrack, .slider:
            .hidden(TrackLook.accessibility)
        case .swatch, .swatchDisabled, .swatchPattern:
            .controlPart(Swatch<Color>.accessibility)
        case .symbolToggle, .symbolToggleDisabled:
            .control(name: SymbolToggleLook.accessibility(isOn: true), target: ButtonChromeLook.labelAccessibility)
        case .capacityGauge:
            .element(GaugeLook.accessibility(value: 0.67))
        case .ringGauge:
            .element(GaugeLook.accessibility(value: 0.6))
        case .codeCharacterBox:
            .hidden(CodeCharacterBoxLook.accessibility)
        case .segmentedRing:
            .element(SegmentedRingLook.accessibility(seen: [false]))
        case .segmentedRingDifferentiated:
            .element(SegmentedRingLook.accessibility(seen: [true, false, true, false]))
        case .ringProgress:
            .element(RingProgressLook.accessibility(fraction: 0.4))
        case .ringProgressIndeterminate:
            .element(RingProgressLook.accessibility(fraction: nil))
        case .ringProgressDisabled:
            .element(RingProgressLook.accessibility(fraction: 0.6))
        case .selectionMarkToggle:
            .control(
                name: SelectionMarkToggleLook.accessibility(isOn: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .selectionMarkToggleDisabled:
            .control(
                name: SelectionMarkToggleLook.accessibility(isOn: false),
                target: ButtonChromeLook.labelAccessibility
            )
        case .scoreGauge:
            .element(GaugeLook.accessibility(value: 0.25))
        case .disabledReason:
            disabledReason("Return window closed on 2 Dec")
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// What VoiceOver gets from a kit button disabled for `reason`: its title, as a button, and the reason as its hint.
    static func disabledReason(_ reason: String) -> Reading {
        let hint = DisabledReasonLook.accessibility(Text(verbatim: reason))
        return .control(name: hint, target: ButtonChromeLook.labelAccessibility)
    }
}
