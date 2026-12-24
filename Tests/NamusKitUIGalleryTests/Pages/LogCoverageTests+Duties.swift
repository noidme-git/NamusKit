@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    // MARK: - What each sample writes

    /// Whether a sample's component writes to the log.
    enum Duty {
        /// It writes as this component.
        case writes(LoggedComponent)
        /// It writes nothing, for the component's reason.
        case silent(SilentComponent)
    }

    /// The components that write nothing, and why.
    enum SilentComponent: String, CaseIterable {
        case avatar
        case badge
        case chip
        case buttonStyles
        case listRow
        case surface
        case textStyle
        case motion
        case haptic
        case textRole
        case textTone
        case icon
        case iconTile
        case separator
        case priceText
        case originalPriceText
        case countText
        case timestampText
        case arrivalText
        case stockStatusText
        case matchHighlightText
        case ratingSymbol
        case indicatorDot
        case selectionMark
        case stepMarker
        case stepConnector
        case viewfinderFrame
        case swipeStamp
        case imagePlaceholder
        case skeleton
        case cardSurfaceButtonStyle
        case legibilityScrim
        case flowStack
        case sliderThumb
        case filledTrack
        case swatch
        case capacityGauge
        case ringGauge
        case codeCharacterBox
        case segmentedRing, ringProgress, gestureModifiers
        case bubbleShape, deliveryMark, durationText, waveformBars, typingDots
        case captionLabelStyle, distanceText, codeGroupsText, watermark, personColor
        case tagList
        case priceLabel, ratingIndicator
        case featureRow
        case avatarPresence, avatarRing
        case avatarStack, receiptRow
        case timestampLine, callHeader, participantTile
        case scaleIndicator
        case textButtonStyle
        case buttonLoading
        case liveProgressTemplate

        /// Why it writes nothing.
        var reason: String {
            switch self {
            case .avatar:
                "Avatar only draws the picture and name it's given; nothing in it can be tapped or changes by itself."
            case .badge:
                "Badge only draws the count or label it's given; the app writes the change that sets it."
            case .chip:
                "Chip only draws its title and the accessory it's given; a chip people toggle is ChipToggleStyle, "
                    + "which writes under ui.chip, and an accessory's own controls write their taps."
            case .buttonStyles:
                "PrimaryButtonStyle, SecondaryButtonStyle and FloatingButtonStyle only draw a button; the action the "
                    + "app or the owning component gives the button writes the tap."
            case .listRow:
                "ListRow is one element with no control of its own; the control around it writes."
            case .surface:
                "surface(_:) only draws a role's material; the theme that decides it writes when it's installed."
            case .textStyle:
                "textStyle(_:) only sets a font from the theme."
            case .motion:
                "motion(_:value:) and motionTransition(_:) only time changes the view's owner makes and writes."
            case .haptic:
                "haptic(_:trigger:) answers a change the control that owns it writes; whether haptics play is the "
                    + "theme's, written when it's installed."
            case .textRole:
                "textRole(_:) only sets a font and a colour from the theme."
            case .textTone:
                "textTone(_:) only sets a tone's text colour from the theme; the app writes the change of status."
            case .icon:
                "Icon only draws the symbol it's given; nothing in it can be tapped or changes by itself."
            case .iconTile:
                "IconTile only draws the icon it's given on its fill; nothing in it can be tapped or changes by itself."
            case .separator:
                "Separator only draws a line."
            case .priceText:
                "PriceText only formats the price it's given; an amount is never logged, and the app writes the change."
            case .originalPriceText:
                "OriginalPriceText only formats the price it's given; an amount is never logged."
            case .countText:
                "CountText only formats the count it's given; the app writes the change that sets it."
            case .timestampText:
                "TimestampText only formats the date it's given; its minutely update is a tick, not an event."
            case .arrivalText:
                "ArrivalText only writes the days it's given; a date is never logged, and its redraw at midnight is a "
                    + "tick, not an event."
            case .stockStatusText:
                "StockStatusText only words the status it's given; the app writes the change that sets it."
            case .matchHighlightText:
                "MatchHighlightText only styles the matches it's given; it never logs the text."
            case .ratingSymbol:
                "RatingSymbol only draws the share it's given; the rating view around it writes what people rate."
            case .indicatorDot:
                "IndicatorDot only draws whether it's active; the view it marks, such as a page indicator, writes the "
                    + "change."
            case .selectionMark:
                "SelectionMark only draws whether its choice is selected; the row people tap writes the choice."
            case .stepMarker:
                "StepMarker only draws its step's status; the view that lays the steps out writes the change of step."
            case .stepConnector:
                "StepConnector only draws the line to a step; the markers and their view carry the steps."
            case .viewfinderFrame:
                "ViewfinderFrame only draws corners where the app puts it; the scan around it writes what's found."
            case .swipeStamp:
                "SwipeStamp only follows the drag progress it's given; the card that owns the drag writes the swipe."
            case .imagePlaceholder:
                "ImagePlaceholder only draws why there's no image; the view that loads the image writes its loads "
                    + "and failures."
            case .skeleton:
                "SkeletonBlock and skeleton(_:) only draw placeholders; the view that loads the content writes its "
                    + "loads."
            case .cardSurfaceButtonStyle:
                "CardSurfaceButtonStyle only draws a card that's a button; the card's action writes what it does."
            case .legibilityScrim:
                "legibilityScrim(edge:) only draws a gradient behind words; nothing in it changes or can be tapped."
            case .flowStack:
                "FlowStack only lays out the views it's given; they write what happens to them."
            case .sliderThumb:
                "SliderThumb only draws the knob; the slider that handles the drag writes what people do."
            case .filledTrack:
                "FilledTrack only draws the share it's given; the slider or gauge around it writes the change."
            case .swatch:
                "Swatch only draws the colour or face it's given; the picker around it writes the choice, and the view "
                    + "that loads a pattern's image writes its loads."
            case .capacityGauge:
                "CapacityGaugeStyle only draws the gauge's value; the view that sets the value writes the change."
            case .ringGauge:
                "RingGaugeStyle only draws the gauge's value; the view that sets the value writes the change."
            case .codeCharacterBox:
                "CodeCharacterBox only draws one character of a code; the code field writes its state once, never "
                    + "the code."
            case .segmentedRing: "SegmentedRing only draws which items were seen; the app writes what's opened."
            case .ringProgress: "RingProgressViewStyle only draws a task's progress; the task's owner writes it."
            case .gestureModifiers: "The gesture modifiers run or change only what the app gives; the app writes it."
            case .bubbleShape, .deliveryMark, .durationText, .waveformBars, .typingDots, .captionLabelStyle,
                 .distanceText, .codeGroupsText, .watermark, .personColor:
                conversationReason
            case .tagList:
                "TagList only draws the tags it's given; nothing in it can be tapped or changes by itself."
            case .priceLabel:
                "PriceLabel only shows the prices it's given; an amount is never logged, and the app writes the change."
            case .ratingIndicator:
                "RatingIndicator only shows the rating it's given; the app writes the change that sets it."
            case .featureRow:
                "FeatureRow only shows the feature it's given; nothing in it can be tapped or changes by itself."
            case .avatarPresence, .avatarRing, .avatarStack:
                peopleReason
            case .receiptRow:
                "ReceiptRow only shows the status or member and the date it's given; the app writes the receipts."
            case .timestampLine:
                "TimestampLine only draws a message's time, status and flags; the app writes the change that sets "
                    + "them, and a message's details are never logged."
            case .callHeader:
                "CallHeader only draws who a call is with and how it's going; the call's screen writes the call, and a "
                    + "name is never logged."
            case .participantTile:
                "ParticipantTile only draws a person's video or avatar and the marks it's given; the call's screen "
                    + "writes who joins, leaves and speaks."
            case .scaleIndicator:
                "ScaleIndicator only shows where the app's value sits between two ends; nothing in it can be tapped, "
                    + "and the app writes the change that moves it."
            case .textButtonStyle:
                "TextButtonStyle only draws a button as its words in a tone; the action the app or the owning "
                    + "component gives the button writes the tap."
            case .buttonLoading:
                "buttonLoading(_:) only shows that the app is working on a button's action; the action writes what it "
                    + "does."
            case .liveProgressTemplate:
                "LiveProgressTemplate only draws the steps and the arrival its activity's state holds; the app writes "
                    + "its updates, and its step bar the change of step."
            }
        }
    }

    // swiftlint:disable cyclomatic_complexity
    /// What `sample` writes, through which component: a switch over every sample of every group, so none can be
    /// added without saying what it writes.
    static func duty(of sample: ComponentSample) -> Duty {
        switch sample {
        case .base(let sample): baseDuty(of: sample)
        case .text(let sample): textDuty(of: sample)
        case .mark(let sample): markDuty(of: sample)
        case .control(let sample): controlDuty(of: sample)
        case .conversation(let sample): conversationDuty(of: sample)
        case .gesture(let sample): gestureDuty(of: sample)
        case .progress(let sample): progressDuty(of: sample)
        case .content(let sample): contentDuty(of: sample)
        case .input(let sample): inputDuty(of: sample)
        case .display(let sample): displayDuty(of: sample)
        case .form(let sample): formDuty(of: sample)
        case .common(let sample): commonDuty(of: sample)
        case .entry(let sample): entryDuty(of: sample)
        case .feedback(let sample): feedbackDuty(of: sample)
        case .people(let sample): peopleDuty(of: sample)
        case .chat(let sample): chatDuty(of: sample)
        case .call(let sample): callDuty(of: sample)
        case .measure(let sample): measureDuty(of: sample)
        case .share(let sample): shareDuty(of: sample)
        case .media(let sample): mediaDuty(of: sample)
        case .setting(let sample): settingDuty(of: sample)
        case .profile(let sample): profileDuty(of: sample)
        case .template(let sample): templateDuty(of: sample)
        case .page(let sample): pageDuty(of: sample)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// What one of the base components' samples writes, as ``duty(of:)`` asks.
    static func baseDuty(of sample: BaseSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .avatar, .avatarSymbol, .avatarWithoutName:
            .silent(.avatar)
        case .badgeCount, .badgeOverflow, .badgeLabel, .badgeMuted, .badgeDiscount:
            .silent(.badge)
        case .badgeStill:
            .silent(.badge)
        case .chip, .chipSelected, .chipWithTone, .chipWithCount:
            .silent(.chip)
        case .chipToggle:
            .writes(.chip)
        case .chipWithTokens:
            // The chip draws silently; its part of the app's overrides are written by componentTokens(_:_:).
            .writes(.theme)
        case .primaryButton, .destructivePrimaryButton, .secondaryButton, .floatingButton, .floatingButtonOverMedia:
            .silent(.buttonStyles)
        case .textButton, .textButtonDestructive, .textButtonDisabled:
            .silent(.textButtonStyle)
        case .iconButtonBorderless, .iconButtonPrimary, .iconButtonSecondaryDestructive, .iconButtonFloating,
             .iconButtonFloatingDisabled, .iconButtonOverMedia, .iconButtonWithTokens:
            .writes(.iconButton)
        case .iconButtonBadge, .iconButtonBadgeOverflow:
            .writes(.iconButton)
        case .listRow, .listRowPlain:
            .silent(.listRow)
        case .banner, .bannerPlain:
            .writes(.banner)
        case .emptyState:
            .writes(.emptyState)
        case .field, .fieldFocused, .fieldInvalid:
            .writes(.field)
        case .surfaceBackground, .surfaceCard, .surfaceField, .surfaceChip, .surfaceBar, .surfaceFloatingControl,
             .surfaceSheet, .surfaceMenu, .surfaceOverlayOnMedia, .surfaceInShape:
            .silent(.surface)
        case .textStyle:
            .silent(.textStyle)
        case .motion:
            .silent(.motion)
        case .autoplaysWhenVisible:
            .writes(.autoplay)
        case .haptic:
            .silent(.haptic)
        }
    }
}
