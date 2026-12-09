#if os(macOS)
@testable import NamusKitUI

// The level each sample's components sit at: a switch over every sample of every group, as the accessibility and log
// coverage name each sample, so none can be added without the website's gallery placing it. A sample made of several
// components sits at the highest level among them.
extension WebsiteGallery {
    /// The level `sample`'s components sit at.
    static func level(of sample: ComponentSample) -> Level {
        switch sample {
        case .base(let sample): level(of: sample)
        case .text(let sample): level(of: sample)
        case .mark(let sample): level(of: sample)
        case .control(let sample): level(of: sample)
        case .conversation(let sample): level(of: sample)
        }
    }

    /// The level of one of the base components' samples.
    static func level(of sample: BaseSample) -> Level {
        switch sample {
        case .listRow, .listRowPlain, .banner, .bannerPlain, .emptyState:
            .molecules
        case .avatar, .avatarSymbol, .avatarWithoutName, .badgeCount, .badgeOverflow, .badgeLabel, .badgeMuted,
             .badgeDiscount, .chip, .chipSelected, .chipWithTone, .chipWithCount, .chipToggle, .primaryButton,
             .destructivePrimaryButton, .secondaryButton, .floatingButton, .floatingButtonOverMedia,
             .iconButtonBorderless, .iconButtonPrimary, .iconButtonSecondaryDestructive, .iconButtonFloating,
             .iconButtonFloatingDisabled, .iconButtonOverMedia, .field, .fieldFocused, .fieldInvalid,
             .surfaceBackground, .surfaceCard, .surfaceField, .surfaceChip, .surfaceBar, .surfaceFloatingControl,
             .surfaceSheet, .surfaceMenu, .surfaceOverlayOnMedia, .surfaceInShape, .textStyle, .motion, .haptic:
            .atoms
        }
    }

    /// The level of one of the text samples.
    static func level(of sample: TextSample) -> Level {
        switch sample {
        case .textRoles, .icon, .iconNamed, .iconOverMedia, .separator, .separatorInset, .priceText,
             .priceTextProminent, .priceTextFree, .priceTextUnitPrice, .originalPriceText, .originalPriceTextCaption,
             .countText, .countTextCompact, .countTextNoun, .countdown, .countdownEndingSoon, .countdownEnded,
             .timestampRelative, .timestampDate, .timestampTime, .stockInStock, .stockLimited, .stockOutOfStock,
             .stockUnavailableHere, .matchHighlight:
            .atoms
        }
    }

    /// The level of one of the marks' samples.
    static func level(of sample: MarkSample) -> Level {
        switch sample {
        case .ratingSymbol, .ratingSymbolInput, .indicatorDot, .selectionMarkSingle, .selectionMarkMultiple,
             .verificationBadge, .verificationBadgeCaptioned, .stepMarker, .stepMarkerPlain, .stepConnector,
             .stepConnectorVertical, .swipeStamp, .imagePlaceholder, .skeletonBlock, .skeleton, .cardSurfaceButton,
             .cardSurfaceButtonDisabled:
            .atoms
        }
    }

    /// The level of one of the controls' samples.
    static func level(of sample: ControlSample) -> Level {
        switch sample {
        case .legibilityScrim, .concealed, .concealedText, .flowStack, .flowStackCentered, .sliderThumb, .filledTrack,
             .slider, .swatch, .swatchDisabled, .swatchPattern, .symbolToggle, .symbolToggleDisabled, .capacityGauge,
             .ringGauge, .codeCharacterBox:
            .atoms
        }
    }

    /// The level of one of the conversation samples.
    static func level(of sample: ConversationSample) -> Level {
        switch sample {
        case .qrCode:
            .molecules
        case .bubbleOutgoingRun, .bubbleIncoming, .deliveryMarks, .deliveryMarksOnMedia, .durationText,
             .durationTextRunning, .waveformBars, .waveformBarsLive, .typingDots, .captionLabel, .captionLabelToned,
             .distanceText, .codeGroups, .watermark, .personColor, .timestampCompact, .timestampDay,
             .timestampLastSeen, .iconFilled, .badgeSymbol:
            .atoms
        }
    }
}
#endif
