import NamusKitUI
import SwiftUI

/// The samples of the controls, layout and overlays: the scrim, concealed content, the flow, the slider's parts
/// and its filled track, swatches, the symbol toggle, the gauges, a code's boxes, the rings, the checkbox toggle, a
/// button disabled for a reason and a menu of more actions.
enum ControlSample: String, CaseIterable {
    case legibilityScrim
    case concealed
    case concealedText
    case flowStack
    case flowStackCentered
    case sliderThumb
    case filledTrack
    case slider
    case swatch
    case swatchDisabled
    case swatchPattern
    case symbolToggle
    case symbolToggleDisabled
    case capacityGauge
    case ringGauge
    case ringGaugeOutOf
    case buttonLoading
    case codeCharacterBox
    case segmentedRing
    case segmentedRingDifferentiated
    case ringProgress
    case ringProgressIndeterminate
    case ringProgressDisabled
    case ringProgressOnFill
    case selectionMarkToggle
    case selectionMarkToggleDisabled
    case selectionMarkToggleMixed
    case scoreGauge
    case disabledReason
    case overflowMenu
}

/// One of the controls' samples, drawn with the theme above it.
struct ControlSampleView: View {
    let sample: ControlSample

    @Environment(\.theme) private var theme

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let interests = ["Hiking", "Jazz", "Cooking", "Travel", "Photography", "Chess"]
    private static let photoSide: CGFloat = 120
    private static let rowWidth: CGFloat = 240
    private static let navy = Color(red: 0.11, green: 0.2, blue: 0.45)
    private static let olive = Color(red: 0.42, green: 0.45, blue: 0.2)
    private static let rust = Color(red: 0.6, green: 0.24, blue: 0.12)
    private static let ringSide: CGFloat = 56
    private static let pattern = LinearGradient(
        colors: [navy, olive, rust],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        switch sample {
        case .legibilityScrim:
            MediaBackdrop {
                Color.clear.frame(width: Self.photoSide, height: Self.photoSide)
            }
            .overlay(alignment: .bottom) {
                Text(verbatim: "Ada, 29")
                    .textStyle(.headline)
                    .padding(theme.spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .legibilityScrim(edge: .bottom)
            }
            .clipShape(theme.corners.shape(for: .card))
        case .concealed:
            MediaBackdrop {
                Color.clear.frame(width: Self.photoSide, height: Self.photoSide)
            }
            .concealed(true, label: Text(verbatim: "Visible once you accept"))
        case .concealedText:
            Text(verbatim: SamplePhoneNumber.full)
                .concealed(true, label: Text(verbatim: "Shared after you connect"))
        case .flowStack:
            FlowStack {
                ForEach(Self.interests, id: \.self) { Chip($0) }
            }
            .frame(width: Self.rowWidth)
        case .flowStackCentered:
            FlowStack(alignment: .center, spacing: \.xSmall) {
                ForEach(Self.interests, id: \.self) { Chip($0, isSelected: $0 == "Jazz") }
            }
            .frame(width: Self.rowWidth)
        case .sliderThumb:
            HStack(spacing: theme.spacing.large) {
                SliderThumb()
                SliderThumb(isDragging: true)
                SliderThumb().disabled(true)
            }
        case .filledTrack:
            VStack(spacing: theme.spacing.medium) {
                FilledTrack(filled: 0...0.4)
                FilledTrack(filled: 0.2...0.7, tone: .success)
                FilledTrack(filled: 0...0.6).disabled(true)
            }
            .frame(width: Self.rowWidth)
        case .slider:
            FilledTrack(filled: 0.25...0.75)
                .overlay {
                    HStack {
                        SliderThumb()
                        Spacer()
                        SliderThumb(isDragging: true)
                    }
                    .padding(.horizontal, theme.spacing.xxLarge)
                }
                .frame(width: Self.rowWidth)
        case .swatch:
            HStack(spacing: theme.spacing.xSmall) {
                Swatch(Self.navy, isSelected: true)
                Swatch(.white)
                Swatch(Self.olive, isAvailable: false)
                Swatch(Self.rust)
            }
        case .swatchDisabled:
            HStack(spacing: theme.spacing.xSmall) {
                Swatch(Self.navy, isSelected: true)
                Swatch(Self.olive, isAvailable: false)
            }
            .disabled(true)
        case .swatchPattern:
            // A gradient stands in for a pattern's image, loaded before the swatch is drawn.
            HStack(spacing: theme.spacing.xSmall) {
                Swatch(isSelected: true) { Self.pattern }
                Swatch(isAvailable: false) { Self.pattern }
            }
        case .symbolToggle:
            HStack(spacing: theme.spacing.medium) {
                Toggle(isOn: .constant(true)) { Text(verbatim: "Save to Wishlist") }
                    .toggleStyle(.symbol("heart", tone: .danger))
                Toggle(isOn: .constant(false)) { Text(verbatim: "Save to Wishlist") }
                    .toggleStyle(.symbol("heart", tone: .danger))
                Toggle(isOn: .constant(true)) { Text(verbatim: "Shortlist") }
                    .toggleStyle(.symbol("star"))
            }
        case .symbolToggleDisabled:
            Toggle(isOn: .constant(true)) { Text(verbatim: "Bookmark") }
                .toggleStyle(.symbol("bookmark"))
                .disabled(true)
        case .capacityGauge:
            VStack(spacing: theme.spacing.medium) {
                Gauge(value: 0.67) {
                    Text(verbatim: "5 stars")
                } currentValueLabel: {
                    Text(verbatim: "67%")
                }
                .gaugeStyle(.capacity)
                Gauge(value: 0.85) {
                    Text(verbatim: "Claimed")
                } currentValueLabel: {
                    Text(verbatim: "85%")
                }
                .gaugeStyle(.capacity(tone: .warning))
            }
            .frame(width: Self.rowWidth)
        case .ringGauge:
            HStack(spacing: theme.spacing.large) {
                Gauge(value: 0.6) {
                    Text(verbatim: "Profile")
                } currentValueLabel: {
                    Text(verbatim: "60%")
                }
                .gaugeStyle(.ring)
                Gauge(value: 0.9) {
                    Text(verbatim: "Match")
                } currentValueLabel: {
                    Text(verbatim: "90%")
                }
                .gaugeStyle(.ring(tone: .success))
                .controlSize(.large)
            }
        case .ringGaugeOutOf:
            // An average rating out of 5: the ring shows the score, as VoiceOver reads it.
            Gauge(value: 4.3, in: 0...5) {
                Text(verbatim: "Average")
            }
            .gaugeStyle(.ring(tone: .success, reading: .outOf(5)))
            .controlSize(.large)
        case .buttonLoading:
            // Waiting on the app: a spinner in the symbol's place, the words where they were.
            Button { } label: { Label { Text(verbatim: "Use my location") } icon: { Image(systemName: "location") } }
                .buttonStyle(.primary)
                .buttonLoading(true)
        case .codeCharacterBox:
            HStack(spacing: theme.spacing.small) {
                CodeCharacterBox(character: "4", alphabet: .digits)
                CodeCharacterBox(character: "2", alphabet: .digits)
                CodeCharacterBox(character: nil, alphabet: .digits, isFocused: true)
                CodeCharacterBox(character: nil, alphabet: .digits)
                CodeCharacterBox(character: "9", alphabet: .digits, isInvalid: true)
            }
        case .segmentedRing:
            HStack(spacing: theme.spacing.large) {
                SegmentedRing(seen: [false])
                    .frame(width: Self.ringSide, height: Self.ringSide)
                SegmentedRing(seen: [false, false, true])
                    .frame(width: Self.ringSide, height: Self.ringSide)
                SegmentedRing(seen: Array(repeating: true, count: 9) + [false, false, false])
                    .frame(width: Self.ringSide, height: Self.ringSide)
            }
        case .segmentedRingDifferentiated:
            SegmentedRing(seen: [true, false, true, false])
                .frame(width: Self.ringSide, height: Self.ringSide)
                .forcingAccessibility(.differentiatesWithoutColor)
        case .ringProgress:
            HStack(spacing: theme.spacing.large) {
                ProgressView(value: 0) {
                    Text(verbatim: "Starting")
                }
                ProgressView(value: 0.4) {
                    Text(verbatim: "Sending")
                } currentValueLabel: {
                    Text(verbatim: "40%")
                }
                ProgressView(value: 1) {
                    Text(verbatim: "Sent")
                }
                .progressViewStyle(.ring(tone: .success))
            }
            .progressViewStyle(.ring)
        case .ringProgressIndeterminate:
            ProgressView {
                Text(verbatim: "Waiting")
            }
            .progressViewStyle(.ring)
        case .ringProgressDisabled:
            ProgressView(value: 0.6)
                .progressViewStyle(.ring)
                .disabled(true)
        case .ringProgressOnFill:
            // On the brand's colour, as a start-up screen draws it.
            ProgressView(value: 0.6) {
                Text(verbatim: "Starting")
            }
            .progressViewStyle(.ring(onFill: .accent))
            .padding(theme.spacing.large)
            .background(theme.palette.accent.fill, in: theme.corners.shape(for: .card))
        case .selectionMarkToggle:
            // A consent sample starts off; "Select all" shows the mark on.
            VStack(alignment: .leading, spacing: theme.spacing.small) {
                Toggle(isOn: .constant(false)) { Text(verbatim: "Share my location with my trusted contacts") }
                Toggle(isOn: .constant(true)) { Text(verbatim: "Select all") }
            }
            .toggleStyle(.selectionMark)
            .frame(width: Self.rowWidth)
        case .selectionMarkToggleDisabled:
            Toggle(isOn: .constant(false)) { Text(verbatim: "Email me offers") }
                .toggleStyle(.selectionMark)
                .disabled(true)
        case .selectionMarkToggleMixed:
            // "Select all" over a list where only some are chosen.
            Toggle(sources: [Binding.constant(true), .constant(false)], isOn: \.self) { Text(verbatim: "Select all") }
                .toggleStyle(.selectionMark)
        case .scoreGauge:
            // A score is a ring gauge whose tone the app picks by its own bands: low, middling and high.
            HStack(spacing: theme.spacing.large) {
                ForEach([0.25, 0.6, 0.85], id: \.self) { score in
                    Gauge(value: score) {
                        Text(verbatim: "Complete")
                    } currentValueLabel: {
                        Text(score, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                    }
                    .gaugeStyle(.ring(tone: score < 1 / 3 ? .warning : score > 2 / 3 ? .success : .accent))
                }
            }
        case .disabledReason:
            Button(String("Return items")) {}
                .buttonStyle(.secondary)
                .disabledReason(Text(verbatim: "Return window closed on 2 Dec"))
                .frame(width: Self.rowWidth)
        case .overflowMenu:
            // A row's more actions: two plain items, then a destructive one.
            OverflowMenu(items: [
                MenuAction(id: "edit", String("Edit"), systemImage: "pencil") {},
                MenuAction(id: "share", String("Share"), systemImage: "square.and.arrow.up") {},
                MenuAction(id: "delete", String("Delete"), systemImage: "trash", role: .destructive) {}
            ])
        }
    }
}
