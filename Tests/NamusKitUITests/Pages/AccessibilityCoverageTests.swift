import SwiftUI
import Testing
@testable import NamusKitUI

/// Every gallery sample, and so every public component, accounted for: what VoiceOver gets from it, worked out through
/// the seam its views apply (``ViewAccessibility``) in the state the sample shows, or read by the system as it reads
/// its own views, or a modifier that adds nothing VoiceOver reads. A sample can't be added without saying which. Each
/// sample is then drawn, and what its views applied is read off the drawing (``AppliedAccessibility``): so a component
/// that stopped applying its label, traits or tap area fails here, as one that stopped writing an event fails the log
/// coverage. Each component's own tests check its words.
@MainActor
struct AccessibilityCoverageTests {
    /// What VoiceOver gets from a sample.
    enum Reading {
        /// Nothing: decoration, or a part the view around it reads. The value is the component's.
        case hidden(ViewAccessibility)
        /// A part people act on through a control around it, such as a swatch: VoiceOver skips it, and it takes taps
        /// over the minimum area. The value is the component's.
        case controlPart(ViewAccessibility)
        /// An element, or several, that VoiceOver reads. The value is the component's.
        case element(ViewAccessibility)
        /// A control: the name the component gives it, which VoiceOver and Voice Control use, or nil where the system
        /// reads the control by its own label; and what the component gives its label for touch.
        case control(name: ViewAccessibility?, target: ViewAccessibility)
        /// A gesture modifier's: the view keeps its own words, and gains what people do in place of the gesture, by
        /// name or by activating it, and, where people act on it, taps over the minimum area. The value is the
        /// modifier's.
        case gesture(ViewAccessibility)
        /// The system's own reading of the control or view the component styles, with why.
        case system(String)
        /// A modifier that only draws, adding nothing VoiceOver reads, with why.
        case addsNothing(String)

        /// The values the sample's components apply, as the drawn sample must show them.
        var applied: [ViewAccessibility] {
            switch self {
            case .hidden(let accessibility), .controlPart(let accessibility), .element(let accessibility),
                 .gesture(let accessibility):
                [accessibility]
            case .control(let name, let target):
                [name, target].compactMap(\.self)
            case .system, .addsNothing:
                []
            }
        }
    }

    /// Monday, 30 November 2026, 00:53 UTC: the gallery's fixed moment for its dated samples.
    nonisolated static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    /// The calendar the dated samples are read in.
    nonisolated static let calendar = Calendar(identifier: .gregorian)
    /// The time zone the dated samples are read in.
    nonisolated static let utc = TimeZone(identifier: "UTC") ?? .gmt

    /// What VoiceOver gets from a timestamp the gallery draws in `style` at ``moment``.
    static func timestamp(_ style: TimestampText.Style) -> Reading {
        let shown = TimestampMoment(
            date: moment,
            now: moment,
            calendar: calendar,
            timeZone: utc,
            locale: Locale(identifier: "en_IN")
        )
        return .element(TimestampFormat.accessibility(style, at: shown))
    }

    @Test("Every sample is skipped, read or named as its component says, and every control takes taps over the minimum")
    func everySampleIsAccountedFor() {
        for sample in ComponentSample.allCases {
            switch Self.reading(of: sample) {
            case .hidden(let accessibility):
                #expect(accessibility.isHidden, "\(sample)")
            case .controlPart(let accessibility):
                #expect(accessibility.isHidden, "\(sample)")
                #expect((accessibility.minimumHitSide ?? 0) >= HitArea.minimumSize, "\(sample)")
            case .element(let accessibility):
                #expect(!accessibility.isHidden, "\(sample)")
                let isNamed = accessibility.label != .own || accessibility.value != nil
                #expect(accessibility.element != .ignoringParts || isNamed, "\(sample) is read as nothing")
            case .control(let name, let target):
                if let name {
                    #expect(!name.isHidden, "\(sample)")
                    #expect(name.label != .own || name.element == .asDrawn, "\(sample) is unnamed")
                }
                #expect(!target.isHidden, "\(sample)")
                #expect((target.minimumHitSide ?? 0) >= HitArea.minimumSize, "\(sample)")
            case .gesture(let accessibility):
                #expect(!accessibility.isHidden, "\(sample)")
                #expect(accessibility.label == .own, "\(sample) hides the view's own words")
                #expect((accessibility.minimumHitSide ?? HitArea.minimumSize) >= HitArea.minimumSize, "\(sample)")
            case .system(let reason), .addsNothing(let reason):
                #expect(!reason.isEmpty, "\(sample)")
            }
        }
    }

    @Test("Every sample, as drawn, applies what its reading says: each label's source, traits and tap area")
    func everySampleAppliesItsReading() {
        for sample in ComponentSample.allCases {
            let applied = AppliedAccessibilityReading.values(in: Self.drawn(sample))
                .map(AccessibilityStructure.init)
            for expected in Self.reading(of: sample).applied.map(AccessibilityStructure.init) {
                #expect(applied.contains(expected), "\(sample) doesn't apply \(expected); it applies \(applied)")
            }
        }
    }

    /// The structure alone passed a component that read another state's words, or renamed its actions: so each drawn
    /// sample's words are compared too, resolved in English, except where they're worked out from the moment the
    /// sample is drawn.
    @Test("Every sample, as drawn, says its reading's words: each label, value, hint, action name and Voice Control name")
    func everySampleSaysItsWords() {
        for sample in ComponentSample.allCases where !Self.wordsDependOnTheMoment.contains(sample) {
            let applied = AppliedAccessibilityReading.values(in: Self.drawn(sample)).map { accessibility in
                (structure: AccessibilityStructure(accessibility), words: AccessibilityWords(accessibility))
            }
            for expected in Self.reading(of: sample).applied {
                let structure = AccessibilityStructure(expected)
                let words = AccessibilityWords(expected)
                let says = applied.contains { $0.structure == structure && $0.words == words }
                #expect(says, "\(sample) doesn't say \(words); it says \(applied.map(\.words))")
            }
        }
    }

    /// The samples whose words are worked out from the moment they're drawn, such as "2 hours left" or "today": their
    /// structure is compared, and their words in their components' own tests, on an injected moment.
    static let wordsDependOnTheMoment: Set<ComponentSample> = [
        .text(.countdown), .text(.countdownEndingSoon), .text(.countdownEnded),
        .text(.timestampRelative), .text(.timestampDate), .text(.timestampTime),
        .conversation(.timestampCompact), .conversation(.timestampDay), .conversation(.timestampLastSeen)
    ]

    /// `sample` as the gallery draws it, read in English in India, on the Gregorian calendar, in UTC: the locale, calendar
    /// and zone the readings are worked out in.
    static func drawn(_ sample: ComponentSample) -> some View {
        ComponentSampleView(sample: sample)
            .environment(\.locale, Locale(identifier: "en_IN"))
            .environment(\.calendar, calendar)
            .environment(\.timeZone, utc)
    }

    /// What VoiceOver gets from `sample`: a switch over every sample of every group.
    static func reading(of sample: ComponentSample) -> Reading {
        switch sample {
        case .base(let sample): baseReading(of: sample)
        case .text(let sample): textReading(of: sample)
        case .mark(let sample): markReading(of: sample)
        case .control(let sample): controlReading(of: sample)
        case .conversation(let sample): conversationReading(of: sample)
        case .gesture(let sample): gestureReading(of: sample)
        }
    }

    /// An icon button named `name`, as the gallery's are.
    private static func iconButton(_ name: String) -> IconButton {
        IconButton(Text(verbatim: name), systemImage: "square.and.arrow.up") {}
    }

    /// What VoiceOver gets from a countdown the gallery draws with `secondsLeft`.
    private static func countdown(secondsLeft: TimeInterval) -> Reading {
        .element(CountdownSpeech.accessibility(
            now: moment,
            end: moment.addingTimeInterval(secondsLeft),
            endedText: Text(verbatim: "Ended")
        ))
    }

    // swiftlint:disable cyclomatic_complexity
    /// What VoiceOver gets from one of the base components' samples.
    static func baseReading(of sample: BaseSample) -> Reading {
        switch sample {
        case .avatar:
            .element(AvatarLook.accessibility(name: "Ada Lovelace"))
        case .avatarSymbol:
            .element(AvatarLook.accessibility(name: "Design team"))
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
        case .chip, .chipWithTone, .chipWithCount:
            .element(ChipLook(isSelected: false).titleAccessibility)
        case .chipSelected, .chipWithTokens:
            .element(ChipLook(isSelected: true).titleAccessibility)
        case .chipToggle:
            .control(name: ChipToggle.accessibility(isOn: true), target: ButtonChromeLook.labelAccessibility)
        case .primaryButton, .destructivePrimaryButton, .secondaryButton, .floatingButton, .floatingButtonOverMedia:
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonBorderless, .iconButtonFloating:
            .control(name: iconButton("Share").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonPrimary, .iconButtonWithTokens:
            .control(name: iconButton("Add").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonSecondaryDestructive, .iconButtonOverMedia:
            .control(name: iconButton("Delete").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonFloatingDisabled:
            .control(name: iconButton("Close").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .listRow, .listRowPlain:
            .element(ListRow<EmptyView, EmptyView>.accessibility)
        case .banner, .bannerPlain:
            .element(Banner<EmptyView>.accessibility)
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
        case .countText, .countTextCompact:
            .element(CountText.accessibility(1_204, noun: nil))
        case .countTextNoun:
            .element(CountText.accessibility(14) { _ in Text(verbatim: "bids") })
        case .countdown:
            countdown(secondsLeft: 3 * 60 * 60)
        case .countdownEndingSoon:
            countdown(secondsLeft: 30 * 60)
        case .countdownEnded:
            countdown(secondsLeft: -60)
        case .timestampRelative:
            timestamp(.relative)
        case .timestampDate:
            timestamp(.date)
        case .timestampTime:
            timestamp(.time)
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
        case .verificationBadge:
            .element(VerificationKind.photo.badgeAccessibility)
        case .verificationBadgeCaptioned:
            .element(VerificationKind.purchase.badgeAccessibility)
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
        }
    }
    // swiftlint:enable cyclomatic_complexity
}
