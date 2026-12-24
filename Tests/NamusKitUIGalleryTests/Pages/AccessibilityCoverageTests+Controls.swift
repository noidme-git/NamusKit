import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    // One case a sample, so it grows with the gallery.
    // swiftlint:disable cyclomatic_complexity function_body_length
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
        case .ringGaugeOutOf:
            .element(GaugeLook.accessibility(spokenValue: RingGaugeStyle.Reading.outOf(5).spokenValue(fraction: 0.86)))
        case .buttonLoading:
            .control(
                name: ButtonLoadingLook.accessibility(isLoading: true),
                target: ButtonChromeLook.labelAccessibility
            )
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
        case .ringProgressDisabled, .ringProgressOnFill:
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
        case .selectionMarkToggleMixed:
            mixedSelectionMarkToggle
        case .scoreGauge:
            .element(GaugeLook.accessibility(value: 0.25))
        case .disabledReason:
            disabledReason("Return window closed on 2 Dec")
        case .overflowMenu:
            // One button named More Actions, whose items read by their titles.
            .control(name: OverflowMenuLook.accessibility(), target: ButtonChromeLook.labelAccessibility)
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    /// A checkbox toggle over several values, some of them on: one toggle, read by its own label, with "Mixed" as its
    /// value, whose row takes taps as a button's.
    static var mixedSelectionMarkToggle: Reading {
        .control(
            name: SelectionMarkToggleLook.accessibility(isOn: false, isMixed: true),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// What VoiceOver gets from a kit button disabled for `reason`: its title, as a button, and the reason as its hint.
    static func disabledReason(_ reason: String) -> Reading {
        let hint = DisabledReasonLook.accessibility(Text(verbatim: reason))
        return .control(name: hint, target: ButtonChromeLook.labelAccessibility)
    }
}
