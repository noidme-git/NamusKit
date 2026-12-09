import SwiftUI

/// The samples of the controls, layout and overlays: the scrim, concealed content, the flow, the slider's parts,
/// swatches, the symbol toggle, the gauges and the code box.
enum ControlSample: String, CaseIterable {
    case legibilityScrim
    case concealed
    case concealedText
    case flowStack
    case flowStackCentered
    case sliderThumb
    case sliderTrack
    case slider
    case swatch
    case swatchDisabled
    case swatchPattern
    case symbolToggle
    case symbolToggleDisabled
    case capacityGauge
    case ringGauge
    case digitBox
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
            Text(verbatim: "+44 20 7946 0000")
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
        case .sliderTrack:
            VStack(spacing: theme.spacing.medium) {
                SliderTrack(filled: 0...0.4)
                SliderTrack(filled: 0.2...0.7, tone: .success)
                SliderTrack(filled: 0...0.6).disabled(true)
            }
            .frame(width: Self.rowWidth)
        case .slider:
            SliderTrack(filled: 0.25...0.75)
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
                Swatch(.color(Self.navy), isSelected: true)
                Swatch(.color(.white))
                Swatch(.color(Self.olive), isAvailable: false)
                Swatch(.color(Self.rust))
            }
        case .swatchDisabled:
            HStack(spacing: theme.spacing.xSmall) {
                Swatch(.color(Self.navy), isSelected: true)
                Swatch(.color(Self.olive), isAvailable: false)
            }
            .disabled(true)
        case .swatchPattern:
            // No loader is given, so the pattern shows the palette's fill.
            HStack(spacing: theme.spacing.xSmall) {
                Swatch(.image(ImageReference(id: "herringbone")), isSelected: true)
                Swatch(.image(ImageReference(id: "paisley")), isAvailable: false)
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
        case .digitBox:
            HStack(spacing: theme.spacing.small) {
                DigitBox(character: "4")
                DigitBox(character: "2")
                DigitBox(character: nil, isFocused: true)
                DigitBox(character: nil)
                DigitBox(character: "9", isInvalid: true)
            }
        }
    }
}
