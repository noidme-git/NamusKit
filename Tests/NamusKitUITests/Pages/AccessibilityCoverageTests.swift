import SwiftUI
import Testing
@testable import NamusKitUI

/// Every gallery sample, and so every public component, accounted for: what VoiceOver gets from it, worked out through
/// the seam its views apply (``ViewAccessibility``) in the state the sample shows, or read by the system as it reads
/// its own views, or a modifier that adds nothing VoiceOver reads. A sample can't be added without saying which, and
/// each component's own tests check its words; this checks that none is silent where it should speak, none speaks
/// where it should be skipped, and every control has a name and takes taps over the minimum area.
@MainActor
struct AccessibilityCoverageTests {
    /// What VoiceOver gets from a sample.
    enum Reading {
        /// Nothing: decoration, or a part the view around it reads. The value is the component's.
        case hidden(ViewAccessibility)
        /// An element, or several, that VoiceOver reads. The value is the component's.
        case element(ViewAccessibility)
        /// A control: its name, which VoiceOver and Voice Control use, and what its label gives touch.
        case control(name: ViewAccessibility, target: ViewAccessibility)
        /// The system's own reading of the control or view the component styles, with why.
        case system(String)
        /// A modifier that only draws, adding nothing VoiceOver reads, with why.
        case addsNothing(String)
    }

    @Test("Every sample is skipped, read or named as its component says, and every control takes taps over the minimum")
    func everySampleIsAccountedFor() {
        for sample in ComponentSample.allCases {
            switch Self.reading(of: sample) {
            case .hidden(let accessibility):
                #expect(accessibility.isHidden, "\(sample)")
            case .element(let accessibility):
                #expect(!accessibility.isHidden, "\(sample)")
                let isNamed = accessibility.label != .own || accessibility.value != nil
                #expect(accessibility.element != .ignoringParts || isNamed, "\(sample) is read as nothing")
            case .control(let name, let target):
                #expect(!name.isHidden, "\(sample)")
                #expect(name.label != .own || name.element == .asDrawn, "\(sample) is unnamed")
                #expect((target.minimumHitSide ?? 0) >= HitArea.minimumSize, "\(sample)")
            case .system(let reason), .addsNothing(let reason):
                #expect(!reason.isEmpty, "\(sample)")
            }
        }
    }

    /// What VoiceOver gets from `sample`: a switch over every sample of every group.
    static func reading(of sample: ComponentSample) -> Reading {
        switch sample {
        case .base(let sample): baseReading(of: sample)
        case .text(let sample): textReading(of: sample)
        case .mark(let sample): markReading(of: sample)
        case .control(let sample): controlReading(of: sample)
        }
    }

    /// An icon button, as the gallery's are.
    private static var iconButton: IconButton {
        IconButton(Text(verbatim: "Share"), systemImage: "square.and.arrow.up") {}
    }

    // swiftlint:disable cyclomatic_complexity
    /// What VoiceOver gets from one of the base components' samples.
    static func baseReading(of sample: BaseSample) -> Reading {
        switch sample {
        case .avatar, .avatarSymbol:
            .element(AvatarLook.accessibility(name: "Ada Lovelace"))
        case .avatarWithoutName:
            .hidden(AvatarLook.accessibility(name: ""))
        case .badgeCount, .badgeMuted:
            .element(Badge(count: 7).accessibility)
        case .badgeOverflow:
            .element(Badge(count: 1_000).accessibility)
        case .badgeLabel:
            .element(Badge(Text(verbatim: "New")).accessibility)
        case .badgeDiscount:
            .element(Badge(discount: Decimal(string: "0.5")).accessibility)
        case .chip, .chipHighlighted, .chipWithCount:
            .element(ChipLook(isSelected: false).titleAccessibility)
        case .chipSelected:
            .element(ChipLook(isSelected: true).titleAccessibility)
        case .chipToggle:
            .control(name: .toggle(isOn: true), target: .control)
        case .primaryButton, .destructivePrimaryButton, .secondaryButton, .floatingButton, .floatingButtonOverMedia:
            .control(name: ViewAccessibility(), target: .control)
        case .iconButtonBorderless, .iconButtonPrimary, .iconButtonSecondaryDestructive, .iconButtonFloating,
             .iconButtonFloatingDisabled, .iconButtonOverMedia:
            .control(name: iconButton.accessibility, target: .control)
        case .listRow, .listRowPlain:
            .element(ListRow<EmptyView, EmptyView>.accessibility)
        case .banner, .bannerPlain:
            .element(Banner<EmptyView>.accessibility(title: Text(verbatim: "Saved")))
        case .emptyState:
            .system("ContentUnavailableView reads the empty state's title, description and actions")
        case .field, .fieldFocused, .fieldInvalid:
            .system("The text field reads itself; the surface and its invalid symbol only draw")
        case .surfaceBackground, .surfaceCard, .surfaceField, .surfaceChip, .surfaceBar, .surfaceFloatingControl,
             .surfaceSheet, .surfaceMenu, .surfaceOverlayOnMedia, .surfaceInShape:
            .addsNothing("A surface only draws behind what's on it, which reads itself")
        case .textStyle:
            .addsNothing("A text style only sets the font of the words, which read themselves")
        case .motion:
            .addsNothing("Motion only moves what's drawn")
        case .haptic:
            .addsNothing("A haptic draws nothing")
        }
    }

    /// What VoiceOver gets from one of the text samples.
    static func textReading(of sample: TextSample) -> Reading {
        switch sample {
        case .textRoles:
            .addsNothing("A text role only sets the font and colour of the words, which read themselves")
        case .icon, .iconOverMedia:
            .hidden(Icon(systemImage: "chevron.right").accessibility)
        case .iconNamed:
            .element(Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill").accessibility)
        case .separator, .separatorInset:
            .hidden(Separator.accessibility)
        case .priceText, .priceTextProminent, .priceTextFree, .priceTextUnitPrice:
            .element(PriceText.accessibility)
        case .originalPriceText, .originalPriceTextCaption:
            .element(OriginalPriceText.accessibility)
        case .countText, .countTextCompact, .countTextNoun:
            .element(CountText.accessibility(1_204, noun: nil))
        case .countdown, .countdownEndingSoon, .countdownEnded:
            .element(CountdownSpeech.accessibility(now: .now, end: .now, endedText: Text(verbatim: "Ended")))
        case .timestampRelative, .timestampDate, .timestampTime:
            .element(TimestampFormat.accessibility(date: .now, calendar: .current, timeZone: .current))
        case .stockInStock, .stockLimited, .stockOutOfStock, .stockUnavailableHere:
            .system("Its words are read as they show, and say the status its colour shows")
        case .matchHighlight:
            .element(MatchHighlight.accessibility(text: "Red running shoes"))
        }
    }

    /// What VoiceOver gets from one of the marks' samples.
    static func markReading(of sample: MarkSample) -> Reading {
        switch sample {
        case .ratingSymbol, .ratingSymbolInput:
            .hidden(RatingSymbol.accessibility)
        case .indicatorDot:
            .hidden(IndicatorDot.accessibility)
        case .selectionMarkSingle, .selectionMarkMultiple:
            .hidden(SelectionMark.accessibility)
        case .verificationBadge, .verificationBadgeCaptioned:
            .element(VerificationKind.photo.badgeAccessibility)
        case .stepMarker, .stepMarkerPlain:
            .hidden(StepMarker.accessibility)
        case .stepConnector, .stepConnectorVertical:
            .hidden(StepConnector.accessibility)
        case .swipeStamp:
            .hidden(SwipeStamp.accessibility)
        case .imagePlaceholder:
            .element(ImagePlaceholder.Reason.failed.accessibility(label: nil))
        case .skeletonBlock:
            .hidden(SkeletonAccessibility.block)
        case .skeleton:
            .element(SkeletonAccessibility(isLoading: true).loading ?? .hidden)
        case .cardSurfaceButton, .cardSurfaceButtonDisabled:
            .system("A card button is read as the system reads a button: one element, by its content")
        }
    }

    /// What VoiceOver gets from one of the controls' samples.
    static func controlReading(of sample: ControlSample) -> Reading {
        switch sample {
        case .legibilityScrim:
            .hidden(LegibilityScrimLook.accessibility)
        case .concealed, .concealedText:
            .element(ConcealedLook.coverAccessibility(label: Text(verbatim: "Visible once you accept")))
        case .flowStack, .flowStackCentered:
            .addsNothing("A flow only lays out its views, which read themselves in order")
        case .sliderThumb:
            .hidden(.controlPart)
        case .filledTrack, .slider:
            .hidden(TrackLook.accessibility)
        case .swatch, .swatchDisabled, .swatchPattern:
            .hidden(.controlPart)
        case .symbolToggle, .symbolToggleDisabled:
            .control(name: SymbolToggleLook.accessibility(isOn: true), target: .control)
        case .capacityGauge, .ringGauge:
            .element(GaugeLook.accessibility(value: 0.6))
        case .codeCharacterBox:
            .hidden(CodeCharacterBoxLook.accessibility)
        }
    }
    // swiftlint:enable cyclomatic_complexity
}
