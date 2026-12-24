#if os(macOS)
import Foundation
import NamusKitUITesting
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The website's component gallery: what it lists for each sample, how it draws them, and, when the website is being
/// built, the images it writes (see ``WebsiteGallery``).
@MainActor
struct WebsiteGalleryTests {
    @Test("Every sample is listed once, under a file name of its own, a name in words and a level")
    func everySampleListed() throws {
        let entries = try WebsiteGallery.entries()
        #expect(entries.count == ComponentSample.allCases.count)
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(entries.allSatisfy { !$0.name.isEmpty && $0.id.allSatisfy { $0.isLetter || $0 == "." } })
        #expect(entries.contains { $0.id == "control.slider" })
    }

    @Test("A sample that shows a molecule and no organism is listed at the molecules' level")
    func moleculeSamplesListed() throws {
        let entries = try WebsiteGallery.entries()
        let molecules = Set(entries.filter { $0.level == .molecules }.map(\.id))
        #expect(molecules == [
            // Two or more atoms as one unit, and the samples that show one but no organism, by its type, a modifier
            // such as `.concealed(_:label:)` or a style's shorthand such as `.buttonStyle(.primary)`: avatars, badges,
            // chips, buttons, rows, banners, fields, marks, rings, gauges, swatches, and the price and countdown texts.
            "base.avatar", "base.avatarSymbol", "base.avatarWithoutName", "base.badgeCount", "base.badgeDiscount",
            "base.badgeLabel", "base.badgeMuted", "base.badgeOverflow", "base.banner", "base.bannerPlain", "base.chip",
            "base.chipSelected", "base.chipToggle", "base.chipWithCount", "base.chipWithTokens", "base.chipWithTone",
            "base.destructivePrimaryButton", "base.field", "base.fieldFocused", "base.fieldInvalid",
            "base.floatingButton", "base.floatingButtonOverMedia", "base.iconButtonBorderless",
            "base.iconButtonFloating", "base.iconButtonFloatingDisabled", "base.iconButtonOverMedia",
            "base.iconButtonPrimary", "base.iconButtonSecondaryDestructive", "base.iconButtonWithTokens",
            "base.listRow", "base.listRowPlain", "base.primaryButton", "base.secondaryButton",
            "base.badgeStill",
            "base.iconButtonBadge", "base.iconButtonBadgeOverflow",
            "text.countdown", "text.countdownEnded", "text.countdownEndingSoon", "text.originalPriceText",
            "text.originalPriceTextCaption", "text.priceText", "text.priceTextFree", "text.priceTextProminent",
            "text.priceTextUnitPrice", "text.priceTextRange", "text.priceTextPerPeriod", "text.priceTextRangePerPeriod",
            "text.countdownMinutes", "text.countdownDays",
            "mark.imagePlaceholder", "mark.stepConnector", "mark.stepConnectorVertical", "mark.stepMarker",
            "mark.stepMarkerPlain", "mark.swipeStamp", "mark.verificationBadge", "mark.verificationBadgeCaptioned",
            "control.capacityGauge", "control.concealed", "control.concealedText", "control.flowStack",
            "control.flowStackCentered", "control.ringGauge", "control.ringProgress", "control.ringProgressDisabled",
            "control.ringProgressIndeterminate", "control.ringProgressOnFill", "control.scoreGauge",
            "control.segmentedRing",
            "control.segmentedRingDifferentiated", "control.selectionMarkToggle", "control.selectionMarkToggleDisabled",
            "control.selectionMarkToggleMixed",
            "control.swatch", "control.swatchDisabled", "control.swatchPattern", "control.disabledReason",
            "control.ringGaugeOutOf", "control.buttonLoading", "control.overflowMenu", "display.ratingIndicatorPill",
            "conversation.badgeSymbol", "conversation.codeGroups", "conversation.iconTile", "conversation.typingDots",
            "conversation.watermark", "conversation.waveformBars", "conversation.waveformBarsLive",
            "gesture.holdAction", "gesture.selectableRow", "gesture.selectableRowSelecting",
            "gesture.selectableRowTicked",
            "progress.pageIndicator", "progress.pageIndicatorSegments", "progress.pageIndicatorWindowed",
            "content.expandableText", "content.expandableTextExpanded", "content.ratingPicker",
            "content.ratingPickerDisabled", "content.ratingPickerUnset", "content.sectionHeader",
            "content.sectionHeaderPlain",
            "content.locationLine", "content.locationLineStatuses", "content.ratingPickerLabels",
            "content.disclosureRow", "content.disclosureRowExpanded", "content.disclosureRowStyle",
            "input.holdToConfirmButton", "input.quantityStepper", "input.quantityStepperAtMinimum",
            "input.quantityStepperUpdating", "input.rangeSlider", "input.rangeSliderSingle", "input.sortMenu",
            "display.ratingIndicator", "display.ratingIndicatorCompact", "display.ratingIndicatorEmpty",
            "form.cooldownButtonCooling", "form.cooldownButtonReady", "form.phoneField", "form.phoneFieldInvalid",
            "form.phoneFieldFixedCode",
            "common.bannerBar", "common.footnote", "common.footnoteLearnMore", "common.linkConfirmation",
            "common.sponsoredMark", "common.sponsoredMarkPlain", "common.tipCard", "common.tipCardPlain",
            "entry.copyableText", "entry.copyableTextLabelled", "entry.searchField", "entry.searchFieldSubmitting",
            "entry.searchFieldWithText", "entry.searchSuggestionRow", "entry.searchSuggestionRowCategory",
            "entry.searchFieldAccessories", "entry.searchFieldAccessoryUnavailable", "entry.searchFieldButton",
            "entry.searchFieldPrompts",
            "entry.searchSuggestionRowRecent", "entry.searchSuggestionRowScope",
            "feedback.toast", "feedback.toastWithAction", "feedback.toastWithLeading",
            "chat.inlineNotice", "chat.inlineNoticeAction", "chat.inlineNoticeBand", "chat.inlineNoticeDay",
            "chat.sendButton", "chat.sendButtonDisabled", "chat.sendButtonRecord", "chat.sendButtonSave",
            "chat.timestampLine", "chat.timestampLineFlagged", "chat.timestampLineOnMedia",
            "chat.timestampLineRightToLeft",
            "measure.scaleIndicator", "measure.scaleIndicatorEnds",
            "media.shutterButton", "media.shutterButtonDisabled", "media.shutterButtonRecording"
        ])
        // A score is drawn by the ring gauge style, a molecule, which the sample names only by its shorthand,
        // `.gaugeStyle(.ring)`.
        #expect(entries.first { $0.id == "control.scoreGauge" }?.level == .molecules)
        #expect(entries.first { $0.id == "base.avatar" }?.level == .molecules)
    }

    @Test("A sample that shows an organism is listed at the organisms' level")
    func organismSamplesListed() throws {
        let organisms = Set(try WebsiteGallery.entries().filter { $0.level == .organisms }.map(\.id))
        #expect(organisms == Self.organismSampleIDs)
    }

    @Test("A component's level is the folder it's declared in")
    func componentLevelsFromFolders() throws {
        let levels = try WebsiteGallery.Levels.kit()
        #expect(levels.components["ListRow"] == .molecules)
        #expect(levels.components["QRCodeImage"] == .organisms)
        #expect(levels.components["SecurityCodeCard"] == .organisms, "a card holding the QR code")
        #expect(levels.components["Avatar"] == .molecules)
        #expect(levels.components["Avatar.presence"] == .organisms, "a method its folder adds to another type")
        #expect(levels.components["Avatar.ring"] == .organisms)
        #expect(levels.components["concealed"] == .molecules, "a modifier, at its folder's level")
        #expect(levels.components["gaugeStyle.ring"] == .molecules, "a style's shorthand, at its folder's level")
        #expect(levels.components["labelStyle.caption"] == .atoms)
        #expect(levels.components["MediaBackdrop"] == nil, "the samples' own scaffolding isn't a component")
    }

    @Test("A sample names the types in its case and in the helpers it calls, but not in its words or comments")
    func caseNamesFollowHelpers() {
        let source = """
            struct DemoSampleView: View {
                var body: some View {
                    switch sample {
                    case .plain:
                        Avatar(Self.name) // a Banner in a comment
                    case .row, .rowTicked:
                        row.selectableRow()
                    case .nested:
                        switch size {
                        case .small: Text(verbatim: "Banner")
                        }
                    }
                }

                private var row: some View {
                    tile(ListRow(Text(verbatim: "Ada")))
                }

                private func tile(_ content: some View) -> some View {
                    content.overlay { Badge(count: 1) }
                }
            }
            """
        let names = WebsiteGallery.Levels.caseNames(in: source)
        #expect(Set(names.keys) == ["plain", "row", "rowTicked", "nested"])
        #expect(names["plain"]?.contains("Avatar") == true)
        #expect(names["plain"]?.contains("Banner") == false)
        #expect(names["row"]?.isSuperset(of: ["ListRow", "Badge"]) == true)
        #expect(names["rowTicked"] == names["row"])
        #expect(names["nested"]?.contains("Banner") == false)
        #expect(names["small"] == nil, "a nested switch's cases aren't samples")
    }

    @Test("A method a folder adds to another type counts where a case names both, and a modifier where it's named")
    func extensionMethodsCountWithTheirType() {
        let source = """
            extension Avatar {
                public func presence(_ presence: Presence) -> some View { self }
                func hidden() -> some View { self }
            }

            extension View {
                public func toast() -> some View { self }
            }
            """
        #expect(WebsiteGallery.Levels.extensionMethods(in: source) == ["Avatar.presence", "toast"])
        let components = ["Avatar", "Avatar.presence", "ListRow", "toast"]
        let named = WebsiteGallery.Levels.named(by: ["Avatar", "presence"], among: components)
        #expect(named == ["Avatar", "Avatar.presence"])
        #expect(WebsiteGallery.Levels.named(by: ["ProgressView", "ring", "presence"], among: components).isEmpty)
        #expect(WebsiteGallery.Levels.named(by: ["Text", "toast"], among: components) == ["toast"], "on any view")
    }

    @Test("A style's shorthand counts where a case names both the modifier and the shorthand")
    func styleShorthandsCountWithTheirModifier() {
        let source = """
            extension ButtonStyle where Self == PrimaryButtonStyle {
                public static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
            }

            extension GaugeStyle where Self == RingGaugeStyle {
                public static func ring(tone: Tone) -> RingGaugeStyle { RingGaugeStyle(tone: tone) }
                static var hidden: RingGaugeStyle { RingGaugeStyle() }
            }

            extension Avatar {
                public func presence(_ presence: Presence) -> some View { self }
            }
            """
        #expect(WebsiteGallery.Levels.styleShorthands(in: source) == ["buttonStyle.primary", "gaugeStyle.ring"])
        let components = ["buttonStyle.primary", "gaugeStyle.ring", "progressViewStyle.ring"]
        let gauge = WebsiteGallery.Levels.named(by: ["Gauge", "gaugeStyle", "ring", "tone"], among: components)
        #expect(gauge == ["gaugeStyle.ring"], "a ring progress view's shorthand has the name but not the modifier")
        #expect(WebsiteGallery.Levels.named(by: ["Button", "primary"], among: components).isEmpty)
    }

    @Test(
        "A sample's name reads as words",
        arguments: [
            ("avatar", "Avatar"),
            ("iconButtonFloatingDisabled", "Icon button floating disabled"),
            ("qrCode", "QR code")
        ]
    )
    func nameInWords(name: String, words: String) {
        #expect(WebsiteGallery.words(of: name) == words)
    }

    @Test("A sample's alt text has the labels its components give VoiceOver, and a sample VoiceOver skips has none")
    func altTextFromAccessibility() throws {
        #expect(WebsiteGallery.spoken(.base(.avatar)) == "Anya Lal")
        #expect(WebsiteGallery.spoken(.base(.badgeOverflow)) == "More than 99")
        // 00:53 UTC, wherever the tests run.
        #expect(try #require(WebsiteGallery.spoken(.text(.timestampTime))).contains("12:53"))
        #expect(WebsiteGallery.spoken(.base(.avatarWithoutName)) == nil)
        #expect(WebsiteGallery.spoken(.text(.separator)) == nil)
    }

    @Test("A sample made of several components reads every word it shows, not only the labels its components give")
    func altTextReadsShownWords() throws {
        let banner = try #require(WebsiteGallery.spoken(.base(.banner)))
        for words in ["You're offline", "Messages send when you're back online.", "Settings", "Close"] {
            #expect(banner.contains(words), "\(banner)")
        }
        let row = try #require(WebsiteGallery.spoken(.base(.listRow)))
        #expect(row.hasPrefix("Anya Lal; Online"), "\(row)")
        #expect(WebsiteGallery.shownWords(.base(.primaryButton)) == ["Continue"])
        #expect(WebsiteGallery.shownWords(.base(.avatar)).isEmpty, "an avatar's name is its label, not text it holds")
    }

    @Test("A sample is drawn a phone's width, at twice its points, on the theme's background")
    func drawsAtRetinaScale() throws {
        let view = WebsiteGallery.tile(.base(.badgeCount), family: .solid, appearance: .dark)
        let image = try #require(OffscreenDrawing.image(of: view, scale: WebsiteGallery.scale))
        #expect(image.width == Int(WebsiteGallery.width) * WebsiteGallery.scale)
        let pixels = try #require(Pixels(image))
        let corner = pixels.colour(column: 0, row: 0)
        #expect(corner.alpha == 255, "the background is drawn edge to edge")
    }

    /// Runs only while the website is being built: `Tools/docs/build-site.sh` names the folder.
    @Test(
        "Draws every sample in every built-in theme, light and dark, into the folder the website asks for",
        .enabled(if: WebsiteGallery.requestedOutput != nil, "Only while the website is built")
    )
    func writesTheGallery() throws {
        let folder = try #require(WebsiteGallery.requestedOutput)
        let manifest = try WebsiteGallery.write(to: folder)
        #expect(manifest.images.count == ComponentSample.allCases.count * Theme.Family.allCases.count * 2)
        for image in manifest.images {
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: image.file).path))
        }
    }
}

extension WebsiteGalleryTests {
    /// The samples listed at the organisms' level.
    static let organismSampleIDs: Set<String> = [
        // Built from molecules, with or without atoms, and the samples that show one: empty states, the QR code,
        // step progress, timelines and countdowns, form, code, coupon and number fields, cards, rows, bars and
        // meters, the decorated avatars and stacks, tags, chip groups, and a conversation's and a call's parts.
        "base.emptyState",
        "conversation.qrCode",
        "conversation.qrCodeNotCopyable",
        "progress.countdown", "progress.countdownEnded", "progress.countdownEndingSoon", "progress.statusTimeline",
        "progress.statusTimelineExpandable", "progress.stepProgress", "progress.stepProgressFailed",
        "progress.shipmentTimeline", "progress.shipmentTimelineDelivered",
        "progress.ongoingBar", "progress.ongoingBarStop",
        "progress.statusTimelineCollapsed",
        "content.factList", "content.factListCollapsed", "content.factRow", "content.factRowConcealed",
        "content.factRowEmphasized", "content.tagList", "content.tagListPlain",
        "content.deliveryPromiseLine", "content.deliveryPromiseLineCompact", "content.deliveryPromiseLineUnavailable",
        "content.factListLines",
        "input.chipGroup", "input.chipGroupScrolling", "input.choiceGroup", "input.choiceGroupMultiple",
        "input.chipGroupMarked",
        "input.choiceGroupExpanded",
        "input.facetSectionCounts", "input.facetSectionToggle",
        "input.filterBar", "input.filterBarQuick", "input.filterToken", "input.optionSearchList",
        "input.optionSearchListSingle",
        "input.optionSearchListGrouped", "input.paymentMethodRow", "input.pollOptionRow",
        "input.pollOptionRowResults", "input.suggestionChips", "input.swatchPicker", "input.swatchPickerOverflow",
        "input.tabStrip", "input.tabStripUnderline",
        "input.variantPicker", "input.variantPickerMissing", "input.facetSection", "input.facetSectionRange",
        "input.facetSectionRating", "input.facetSectionSearchable", "input.filterSheet", "input.preferenceForm",
        "display.actionBar", "display.actionBarLoading", "display.actionBarPrimaryDisabled",
        "display.actionBarDisabledReason", "display.categoryTileMarked", "display.actionBarLeading",
        "display.actionBarSystemPrimary",
        "display.emptyStateFailure", "display.loadedImage", "display.loadedImageConcealed",
        "display.priceBreakdown", "display.priceLabel", "display.priceLabelDiscounted",
        "display.priceLabelUnavailable", "display.quotaMeter", "display.quotaMeterRenewsInDays",
        "display.quotaMeterExhausted", "display.quotaMeterUnlimited", "display.quotaMeterRenewsOn",
        "display.quotaMeterValidTill", "display.ratingBreakdown", "display.ratingBreakdownEmpty",
        "display.receiptRow", "display.receiptRowMember", "display.productCard", "display.productCardList",
        "display.productCardCompact", "display.productCardSoldOut", "display.productCardLoading",
        "display.productCardAccessory", "display.productCardInCart", "display.productCardPriceRange",
        "display.productCardPricePerPeriod", "display.productCardPriceRangePerPeriod", "display.cartRow",
        "display.cartRowSaved", "display.cartRowOutOfStock", "display.reviewRow", "display.reviewRowReported",
        "display.promotionTile", "display.promotionTileApplied", "display.promotionTileUnavailable",
        "display.priceLabelRange", "display.priceLabelPerPeriod", "display.priceLabelRangePerPeriod",
        "display.priceLabelDeal",
        "input.swatchPickerTiles",
        "display.emptyStateIllustration", "display.reviewRowVariant",
        "form.formField", "form.formFieldError", "form.formFieldHelp", "form.formFieldMultiline",
        "form.formFieldOverLimit", "form.formFieldSecure", "form.reportForm", "form.deliveryCheck",
        "form.deliveryCheckDeliverable", "form.deliveryCheckUnavailable", "form.checkedField",
        "common.featureRow", "common.featureRowPlain", "common.gatedContentLocked", "common.gatedContentRequested",
        "common.gatedContentUnlocked", "common.notificationRow", "common.notificationRowRead",
        "common.permissionPrompt", "common.permissionPromptDenied",
        "common.generatedAnswerCard", "common.generatedAnswerCardGenerating",
        "entry.codeField", "entry.codeFieldAlphanumeric", "entry.codeFieldInvalid", "entry.codeFieldTyped",
        "entry.searchSuggestionRowPhoto",
        "entry.couponField", "entry.couponFieldApplied", "entry.couponFieldRejected", "entry.numberPad",
        "entry.numberPadLocked", "entry.findBar", "entry.findBarNoResults", "entry.completionList",
        "entry.voiceSearchOverlay",
        "feedback.histogramRow", "feedback.histogramRowEmpty", "feedback.histogramRowSelected",
        "feedback.swipeActionBar", "feedback.swipeActionBarBoosted", "feedback.swipeActionBarCounted",
        "feedback.cardStack", "feedback.cardStackEmpty",
        "people.addressCard", "people.addressCardSelectable", "people.addressCardUnavailable",
        "people.addressCardMenu",
        "people.avatarDecorated", "people.avatarEditable", "people.avatarPhoto", "people.avatarPresence",
        "people.avatarPresenceLarge",
        "people.avatarRingProgress", "people.avatarRingSegments", "people.avatarStack",
        "people.avatarStackOverflow", "people.peoplePicker",
        "chat.jumpButton", "chat.jumpButtonCount", "chat.linkCard", "chat.linkCardCompact", "chat.quoteBlock",
        "chat.quoteBlockPhoto", "chat.quoteBlockUnavailable", "chat.reactionPicker", "chat.reactionPickerChosen",
        "chat.threadRow", "chat.threadRowQuiet", "chat.threadRowSubject",
        "chat.reactionStrip", "chat.reactionStripOverflow", "chat.transferOverlay", "chat.transferOverlayCancelled",
        "chat.transferOverlayFailed", "chat.transferOverlayMoving", "chat.transferOverlayUpload",
        "chat.typingIndicator", "chat.typingIndicatorGroup", "chat.voiceClipPlayer", "chat.voiceClipPlayerEnded",
        "chat.voiceClipPlayerFailed", "chat.voiceClipPlayerLive", "chat.voiceClipPlayerLoading",
        "chat.voiceClipPlayerPaused", "chat.voiceClipPlayerPlaying",
        "chat.quoteBar", "chat.quoteBarEdit", "chat.personTitle", "chat.personTitleComposing",
        "chat.personTitleMarks",
        "chat.recordingBar", "chat.recordingBarPaused", "chat.composer", "chat.composerReadOnly",
        "chat.bubble", "chat.bubbleFailed", "chat.previewMenu",
        "chat.offerCard", "chat.offerCardFromYou", "chat.offerCardCountered", "chat.offerCardAccepted",
        "chat.offerCardDeclined", "chat.offerCardWithdrawn", "chat.offerCardExpired", "chat.offerCardInBubble",
        "chat.offerEntry",
        "conversation.bubbleDeleted", "conversation.bubbleEmoji", "conversation.bubbleMedia",
        "conversation.bubbleTranslated",
        "call.actionTileBadged", "call.actionTileDisabled", "call.actionTilePlain", "call.actionTileProgress",
        "call.actionTileImage",
        "call.actionTileSquare", "call.actionTiles", "call.actionTilesToggled", "call.callHeaderConnected",
        "call.callHeaderEnded", "call.callHeaderRinging", "call.callRowMissed", "call.callRowOutgoing",
        "call.callRowRepeated", "call.participantTile", "call.participantTileVideoOff",
        "call.callControls", "call.callControlsRinging", "call.callControlsOverVideo",
        "call.participantGridOneToOne", "call.participantGrid", "call.participantGridFocused",
        "measure.completenessCard", "measure.completenessCardComplete", "measure.dataTable",
        "measure.dataTableUnits", "measure.thresholdNote", "measure.thresholdNoteReached",
        "share.placeRow", "share.placeRowCurrentLocation", "share.securityCodeCard",
        "share.securityCodeCardChanged", "share.securityCodeCardVerified", "share.sharedContactCard",
        "share.sharedContactCardKnown", "share.sharedContactCardYou", "share.fileCard", "share.fileCardOnDevice",
        "share.pollCard", "share.pollCardResults", "share.locationCard", "share.locationCardLive",
        "share.pollCardInBubble", "share.locationCardCourier",
        "media.carousel", "media.carouselSegments", "media.productGallery", "media.mediaControls",
        "media.mediaControlsFailed", "media.mediaMosaic", "media.mediaMosaicThree",
        "media.mediaThumbnail", "media.mediaThumbnailMoving", "media.mediaThumbnailOpened", "media.mediaThumbnailVideo",
        "media.mediaThumbnailViewOnce", "media.zoomableImage",
        "media.turntable",
        "media.mediaViewer", "media.mediaViewerViewOnce",
        "media.carouselAutoAdvance",
        "media.scanOverlay", "media.scanOverlayFound", "media.scanOverlayNotFound",
        "profile.photoSlotGridVideo",
        "profile.celebrationOverlaySparkle",
        "setting.themePicker", "setting.themePickerDark",
        "setting.themePickerSurfaces",
        "form.addressForm", "form.addressFormErrors", "form.reviewComposer",
        "content.productDeclarations",
        "measure.comparisonTable",
        "profile.requestActionBarNotSent", "profile.requestActionBarReceived", "profile.requestActionBarSent",
        "profile.requestActionBarAccepted", "profile.requestRowReceived", "profile.requestRowSent",
        "profile.profileTile", "profile.profileTileHidden", "profile.safetyMenu",
        "profile.profilePhotoGallery", "profile.profilePhotoGalleryConcealed", "profile.profileSection",
        "profile.profileCard", "profile.profileCardShort",
        "profile.verificationList", "profile.matchBreakdown", "profile.matchBreakdownNoScore",
        "profile.answerCard", "profile.answerCardPoll", "profile.celebrationOverlay",
        "media.mediaGrid", "media.mediaGridSelecting",
        "profile.photoSlotGrid", "profile.photoSlotGridLarge",
        "display.promotionList",
        "input.slotPicker",
        "display.questionAnswerRow",
        "input.installmentPlanPicker",
        "input.bundlePicker",
        "display.categoryTile",
        "media.thumbnailStrip",
        "display.cartRowChoosing",
        "display.collectionCard",
        "people.providerCard",
        "progress.dealCard", "progress.dealCardUpcoming", "progress.dealCardPriceRange",
        "progress.dealCardPricePerPeriod",
        "progress.bidPanel", "progress.bidPanelWon",
        "media.captureControls", "media.captureControlsRecording", "media.storyViewer",
        "display.shelf", "display.shelfLoading", "display.shelfFailed",
        "input.storedBalanceRow", "input.storedBalanceRowUnavailable",
        "display.railSplit",
        "display.listingRow", "display.listingRowOutOfStock",
        "display.cartRowSelectable",
        "display.cartRowDetailed",
        "display.cartRowSummary",
        "display.cartRowExtras",
        "display.orderRow",
        "progress.bidHistory",
        "input.variantPickerPrices", "input.filterSheetPanes", "input.locationPicker", "input.locationPickerTurnedOff",
        "form.formFieldMenu", "form.formFieldMenuChosen", "form.formFieldMoney", "form.formFieldArea",
        "form.formFieldYear", "form.labelledInput", "form.labelledInputError", "form.addressFormKitLabels"
    ]
}
#endif
