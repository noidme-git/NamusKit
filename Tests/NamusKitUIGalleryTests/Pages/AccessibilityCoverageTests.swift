import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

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

    // swiftlint:disable cyclomatic_complexity
    /// What VoiceOver gets from `sample`: a switch over every sample of every group.
    static func reading(of sample: ComponentSample) -> Reading {
        switch sample {
        case .base(let sample): baseReading(of: sample)
        case .text(let sample): textReading(of: sample)
        case .mark(let sample): markReading(of: sample)
        case .control(let sample): controlReading(of: sample)
        case .conversation(let sample): conversationReading(of: sample)
        case .gesture(let sample): gestureReading(of: sample)
        case .progress(let sample): progressReading(of: sample)
        case .content(let sample): contentReading(of: sample)
        case .input(let sample): inputReading(of: sample)
        case .display(let sample): displayReading(of: sample)
        case .form(let sample): formReading(of: sample)
        case .common(let sample): commonReading(of: sample)
        case .entry(let sample): entryReading(of: sample)
        case .feedback(let sample): feedbackReading(of: sample)
        case .people(let sample): peopleReading(of: sample)
        case .chat(let sample): chatReading(of: sample)
        case .call(let sample): callReading(of: sample)
        case .measure(let sample): measureReading(of: sample)
        case .share(let sample): shareReading(of: sample)
        case .media(let sample): mediaReading(of: sample)
        case .setting(let sample): settingReading(of: sample)
        case .profile(let sample): profileReading(of: sample)
        case .template(let sample): templateReading(of: sample)
        case .page(let sample): pageReading(of: sample)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// An icon button named `name`, as the gallery's are.
    private static func iconButton(_ name: String) -> IconButton {
        IconButton(Text(verbatim: name), systemImage: "square.and.arrow.up") {}
    }

    /// The gallery's cart button, with `badge` on it.
    private static func cart(badge: Int) -> IconButton {
        IconButton(Text(verbatim: "Cart"), systemImage: "cart", badge: badge) {}
    }

    /// What VoiceOver gets from a countdown the gallery draws with `secondsLeft`.
    static func countdown(secondsLeft: TimeInterval) -> Reading {
        .element(CountdownSpeech.accessibility(
            now: moment,
            end: moment.addingTimeInterval(secondsLeft),
            endedText: Text(verbatim: "Ended")
        ))
    }

    // swiftlint:disable cyclomatic_complexity function_body_length
    /// What VoiceOver gets from one of the base components' samples.
    static func baseReading(of sample: BaseSample) -> Reading {
        switch sample {
        case .avatar:
            .element(AvatarLook.accessibility(name: "Anya Lal"))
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
        case .badgeStill:
            .element(Badge(count: 3).accessibility)
        case .chip, .chipWithTone, .chipWithCount:
            .element(ChipLook(isSelected: false).titleAccessibility)
        case .chipSelected, .chipWithTokens:
            .element(ChipLook(isSelected: true).titleAccessibility)
        case .chipToggle:
            .control(name: ChipToggle.accessibility(isOn: true), target: ButtonChromeLook.labelAccessibility)
        case .primaryButton, .destructivePrimaryButton, .secondaryButton, .floatingButton, .floatingButtonOverMedia,
             .textButton, .textButtonDestructive, .textButtonDisabled:
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonBorderless, .iconButtonFloating:
            .control(name: iconButton("Share").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonPrimary, .iconButtonWithTokens:
            .control(name: iconButton("Add").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonSecondaryDestructive, .iconButtonOverMedia:
            .control(name: iconButton("Delete").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonFloatingDisabled:
            .control(name: iconButton("Close").accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonBadge:
            .control(name: cart(badge: 3).accessibility, target: ButtonChromeLook.labelAccessibility)
        case .iconButtonBadgeOverflow:
            .control(name: cart(badge: 250).accessibility, target: ButtonChromeLook.labelAccessibility)
        case .listRow, .listRowPlain:
            .element(ListRow<EmptyView, Text, EmptyView>.accessibility)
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
        case .autoplaysWhenVisible:
            .addsNothing("Autoplay only tells the app when its video may play; the app's player reads itself")
        case .haptic:
            .addsNothing("A haptic draws nothing")
        }
    }

    /// What VoiceOver gets from one of the text samples.
    static func textReading(of sample: TextSample) -> Reading {
        switch sample {
        case .textRoles:
            .addsNothing("A text role only sets the font and colour of the words, which read themselves")
        case .textTones:
            .addsNothing("A tone only sets the colour of the words, which say what it means themselves")
        case .icon, .iconOverMedia:
            .hidden(Icon(systemImage: "chevron.forward").accessibility)
        case .iconNamed:
            .element(Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill").accessibility)
        case .separator, .separatorInset:
            .hidden(Separator.accessibility)
        case .priceText, .priceTextProminent, .priceTextFree, .priceTextUnitPrice, .priceTextRange, .priceTextPerPeriod,
             .priceTextRangePerPeriod:
            priceTextReading(of: sample)
        case .originalPriceText, .originalPriceTextCaption:
            .element(OriginalPriceText.accessibility)
        case .countText, .countTextCompact:
            .element(CountText.accessibility(1_204, noun: nil))
        case .countTextNoun:
            .element(CountText.accessibility(14) { _ in Text(verbatim: "bids") })
        case .countTextAtLeast:
            .element(CountText.accessibility(1_000, notation: .atLeast, noun: nil))
        case .countdown:
            countdown(secondsLeft: 3 * 60 * 60)
        case .countdownEndingSoon:
            countdown(secondsLeft: 30 * 60)
        case .countdownEnded:
            countdown(secondsLeft: -60)
        case .countdownMinutes, .countdownDays:
            styledCountdown(sample)
        case .timestampRelative:
            timestamp(.relative)
        case .timestampDate:
            timestamp(.date)
        case .timestampTime:
            timestamp(.time)
        case .arrivalText:
            .element(ArrivalText.accessibility(
                moment...moment.addingTimeInterval(2 * 24 * 60 * 60),
                style: ArrivalText.style(namesDays: true, now: moment, calendar: calendar, timeZone: utc)
            ))
        case .stockInStock, .stockLimited, .stockOutOfStock, .stockUnavailableHere, .stockComingSoon, .stockPreOrder:
            stockReading(of: sample)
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
        case .viewfinderFrame, .viewfinderFrameChosen:
            .hidden(ViewfinderFrame.accessibility)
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
    // swiftlint:enable cyclomatic_complexity function_body_length
}
