// swiftlint:disable file_length - one drive a component that logs, so its dispatch grows with the kit
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Every component that writes to the log, drawn off screen under `.log(_:)` and changed as an app would change it,
/// with its actions run through the seams its views call: each entry at its level, under the component's category,
/// and never with the text the app gave the component. A view that stopped writing an event fails here. Every other
/// component is listed with the reason it writes nothing, and every gallery sample is one or the other.
@MainActor
struct LogCoverageTests {
    /// The words every drive gives its component as the app's own, which no entry may carry.
    static let appText = Written.appText

    @Test(
        "Each event is written at its level, under its component's category, with no text the app gave",
        arguments: LoggedComponent.allCases
    )
    func eachEvent(component: LoggedComponent) {
        let sink = InMemoryLogSink()
        let expected = Self.drive(component, into: Log(category: "app", sink: sink, minimumLevel: .debug))
        // The gallery draws every other component too, so only its own entries are compared.
        #expect(sink.entries.filter { $0.category == component.category }.map(Written.init) == expected)
        for entry in sink.entries {
            #expect(!entry.message.contains(Self.appText))
            #expect(Written.hasEntryShape(entry.message), "\(entry.message)")
        }
    }

    @Test("Every sample in the gallery either writes through a covered component or is listed as silent, with a reason")
    func everySampleIsAccountedFor() {
        let duties = ComponentSample.allCases.map(Self.duty)
        var writers = Set<LoggedComponent>()
        var silent = Set<SilentComponent>()
        for duty in duties {
            switch duty {
            case .writes(let component): writers.insert(component)
            case .silent(let component): silent.insert(component)
            }
        }
        // The theme wraps every sample and the gallery is the page itself: neither is a sample of its own.
        writers.formUnion([.theme, .gallery])
        // The pages' shell draws a page in the gallery's previews, around the samples, and isn't one either.
        writers.insert(.page)
        // The preview menu has no gallery sample yet: the samples batch adds one, with its duty, and drops this line.
        writers.insert(.previewMenu)
        #expect(writers == Set(LoggedComponent.allCases))
        #expect(silent == Set(SilentComponent.allCases))
        for component in SilentComponent.allCases {
            #expect(!component.reason.isEmpty, "\(component)")
        }
    }

    // MARK: - Driving each component

    private static func driveTheme(_ log: Log) -> [Written] {
        func themed(_ theme: Theme) -> some View {
            Text(verbatim: appText).theme(theme).log(log)
        }
        let stage = Stage(themed(.glass))
        stage.show(themed(.outlined))
        // A part of the app that draws its chips its own way, then its icon buttons too.
        func overridden(_ iconButton: IconButtonTokens) -> some View {
            Text(verbatim: appText)
                .componentTokens(\.chip, ChipTokens(shape: .roundedRectangle))
                .componentTokens(\.iconButton, iconButton)
                .log(log)
        }
        let overrides = Stage(overridden(IconButtonTokens()))
        overrides.show(overridden(IconButtonTokens(symbolScale: 0.5)))
        // The icon buttons' override removed again: a change too.
        overrides.show(overridden(IconButtonTokens()))
        return [
            Written(.notice, "installed density=regular motion=standard haptics=standard"),
            Written(.notice, "changed density=comfortable motion=calm haptics=standard"),
            Written(.notice, "overridden component=chip"),
            Written(.notice, "overrideChanged component=iconButton"),
            Written(.notice, "overrideChanged component=iconButton")
        ]
    }

    private static func driveChip(_ log: Log) -> [Written] {
        func chip(isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: appText) }
                .toggleStyle(.chip)
                .log(log)
        }
        let stage = Stage(chip(isOn: false))
        stage.show(chip(isOn: true))
        stage.show(chip(isOn: false))
        ToggleEvents(log: log, category: ChipToggle.category).toggle(.constant(false))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=true")
        ]
    }

    private static func driveIconButton(_ log: Log) -> [Written] {
        let button = IconButton(appText, systemImage: appText, style: .floating(over: .media), role: .destructive) {}
        // Drawing it writes nothing; a tap goes through the seam its action calls.
        _ = Stage(button.log(log))
        button.tap(log: log)
        return [Written(.info, "tapped style=floatingOverMedia role=destructive")]
    }

    private static func driveField(_ log: Log) -> [Written] {
        func field(isFocused: Bool, isInvalid: Bool) -> some View {
            TextField(text: .constant(appText)) { Text(verbatim: appText) }
                .fieldSurface(isFocused: isFocused, isInvalid: isInvalid)
                .log(log)
        }
        let stage = Stage(field(isFocused: false, isInvalid: true))
        stage.show(field(isFocused: false, isInvalid: false))
        stage.show(field(isFocused: true, isInvalid: false))
        stage.show(field(isFocused: true, isInvalid: true))
        stage.show(field(isFocused: false, isInvalid: true))
        return [
            Written(.warning, "invalid"),
            Written(.debug, "valid"),
            Written(.debug, "focusChanged isFocused=true"),
            Written(.warning, "invalid"),
            Written(.debug, "focusChanged isFocused=false")
        ]
    }

    private static func driveBanner(_ log: Log) -> [Written] {
        let presentation = BannerPresented()
        // A new binding each time, as an app's state gives one, so the drawing sees that what it reads changed.
        func isPresented() -> Binding<Bool> {
            Binding(get: { presentation.isPresented }, set: { presentation.isPresented = $0 })
        }
        func banner(tone: Tone, hasMessage: Bool) -> some View {
            Banner(
                appText,
                message: hasMessage ? Text(verbatim: appText) : nil,
                systemImage: appText,
                tone: tone,
                isPresented: isPresented()
            ) {
                Button(appText) {}
            }
            .log(log)
        }
        let stage = Stage(banner(tone: .warning, hasMessage: true))
        stage.show(banner(tone: .success, hasMessage: false))
        BannerCloseButton.close(isPresented(), motion: .standard, events: BannerEvents(log: log))
        stage.show(banner(tone: .success, hasMessage: false))
        presentation.isPresented = true
        stage.show(banner(tone: .success, hasMessage: false))
        presentation.isPresented = false
        stage.show(banner(tone: .success, hasMessage: false))
        return [
            Written(.notice, "appeared tone=warning message=true actions=true closable=true announces=whenPresented"),
            Written(.notice, "changed tone=success message=false actions=true closable=true announces=whenPresented"),
            Written(.info, "closed"),
            Written(.notice, "disappeared"),
            Written(.notice, "appeared tone=success message=false actions=true closable=true announces=whenPresented"),
            Written(.debug, "announced spoken=true"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveEmptyState(_ log: Log) -> [Written] {
        func emptyState(hasDescription: Bool, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                EmptyState(
                    appText,
                    systemImage: appText,
                    description: hasDescription ? Text(verbatim: appText) : nil
                ) {
                    Button(appText) {}
                }
            }
            .log(log)
        }
        let stage = Stage(emptyState(hasDescription: true, isShown: true))
        stage.show(emptyState(hasDescription: false, isShown: true))
        stage.show(emptyState(hasDescription: false, isShown: false))
        // A failure with a retry, drawn on its own.
        _ = Stage(EmptyState(failure: Text(verbatim: appText), description: Text(verbatim: appText)) {}.log(log))
        // The app's illustration or its asset's picture in place of a symbol, which writes nothing of either.
        _ = Stage(EmptyState(appText, illustration: ImageReference(id: appText)).log(log))
        _ = Stage(EmptyState(appText, image: appText).log(log))
        return [
            Written(.notice, "appeared kind=empty description=true actions=true"),
            Written(.notice, "changed kind=empty description=false actions=true"),
            Written(.notice, "disappeared"),
            Written(.notice, "appeared kind=failure description=true actions=true"),
            Written(.notice, "disappeared"),
            Written(.notice, "appeared kind=empty description=false actions=false"),
            Written(.notice, "disappeared"),
            Written(.notice, "appeared kind=empty description=false actions=false"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveGallery(_ log: Log) -> [Written] {
        func gallery(isShown: Bool) -> some View {
            Shown(isShown: isShown) { ComponentGallery() }.log(log)
        }
        let stage = Stage(gallery(isShown: true))
        stage.show(gallery(isShown: false))
        return [
            Written(.notice, "appeared samples=\(ComponentSample.allCases.count)"),
            Written(.notice, "disappeared")
        ]
    }
}

// The switch over every component, apart from the suite so the suite's own body stays short.
extension LogCoverageTests {
    // One case a component, so it grows with the kit.
    // swiftlint:disable cyclomatic_complexity function_body_length
    /// Draws `component` under `log` and changes it, or runs its actions, as an app and a person would, from views
    /// given ``appText`` wherever they take text, and returns the entries it must write, in order.
    static func drive(_ component: LoggedComponent, into log: Log) -> [Written] {
        switch component {
        case .theme: driveTheme(log)
        case .chip: driveChip(log)
        case .iconButton: driveIconButton(log)
        case .field: driveField(log)
        case .banner: driveBanner(log)
        case .emptyState: driveEmptyState(log)
        case .gallery: driveGallery(log)
        case .countdown: driveCountdown(log)
        case .verificationBadge: driveVerificationBadge(log)
        case .concealed: driveConcealed(log)
        case .autoplay: driveAutoplay(log)
        case .symbolToggle: driveSymbolToggle(log)
        case .qrCode: driveQRCode(log)
        case .selectionMarkToggle: driveSelectionMarkToggle(log)
        case .ratingPicker: driveRatingPicker(log)
        case .pageIndicator: drivePageIndicator(log)
        case .stepProgress: driveStepProgress(log)
        case .statusTimeline: driveStatusTimeline(log)
        case .shipmentTimeline: driveShipmentTimeline(log)
        case .sectionHeader: driveSectionHeader(log)
        case .expandableText: driveExpandableText(log)
        case .locationLine: driveLocationLine(log)
        case .disclosureRow: driveDisclosureRow(log)
        case .generatedAnswerCard: driveGeneratedAnswerCard(log)
        case .promotionTile: drivePromotionTile(log)
        case .deliveryPromiseLine: driveDeliveryPromiseLine(log)
        case .quantityStepper: driveQuantityStepper(log)
        case .rangeSlider: driveRangeSlider(log)
        case .chipGroup: driveChipGroup(log)
        case .filterToken: driveFilterToken(log)
        case .sortMenu: driveSortMenu(log)
        case .loadedImage: driveLoadedImage(log)
        case .actionBar: driveActionBar(log)
        case .disabledReason: driveDisabledReason(log)
        case .phoneField: drivePhoneField(log)
        case .formField: driveFormField(log)
        case .cooldownButton: driveCooldownButton(log)
        case .footnote: driveFootnote(log)
        case .gatedContent: driveGatedContent(log)
        case .sponsoredMark: driveSponsoredMark(log)
        case .linkConfirmation: driveLinkConfirmation(log)
        case .histogramRow: driveHistogramRow(log)
        case .swipeActionBar: driveSwipeActionBar(log)
        case .searchField: driveSearchField(log)
        case .searchSuggestionRow: driveSearchSuggestionRow(log)
        case .toast: driveToast(log)
        case .codeField: driveCodeField(log)
        case .copyableText: driveCopyableText(log)
        case .addressCard: driveAddressCard(log)
        case .couponField: driveCouponField(log)
        case .numberPad: driveNumberPad(log)
        case .pollOptionRow: drivePollOptionRow(log)
        case .suggestionChips: driveSuggestionChips(log)
        case .tabStrip: driveTabStrip(log)
        case .holdToConfirmButton: driveHoldToConfirmButton(log)
        case .quotaMeter: driveQuotaMeter(log)
        case .inlineNotice: driveInlineNotice(log)
        case .typingIndicator: driveTypingIndicator(log)
        case .reactionStrip: driveReactionStrip(log)
        case .reactionPicker: driveReactionPicker(log)
        case .previewMenu: drivePreviewMenu(log)
        case .voiceClipPlayer: driveVoiceClipPlayer(log)
        case .transferOverlay: driveTransferOverlay(log)
        case .sendButton: driveSendButton(log)
        case .jumpButton: driveJumpButton(log)
        case .actionTile: driveActionTile(log)
        case .callRow: driveCallRow(log)
        case .thresholdNote: driveThresholdNote(log)
        case .completenessCard: driveCompletenessCard(log)
        case .dataTable: driveDataTable(log)
        case .placeRow: drivePlaceRow(log)
        case .sharedContactCard: driveSharedContactCard(log)
        case .securityCodeCard: driveSecurityCodeCard(log)
        case .shutterButton: driveShutterButton(log)
        case .themePicker: driveThemePicker(log)
        case .choiceGroup: driveChoiceGroup(log)
        case .optionSearchList: driveOptionSearchList(log)
        case .notificationRow: driveNotificationRow(log)
        case .peoplePicker: drivePeoplePicker(log)
        case .threadRow: driveThreadRow(log)
        case .permissionPrompt: drivePermissionPrompt(log)
        case .reportForm: driveReportForm(log)
        case .factList: driveFactList(log)
        case .priceBreakdown: drivePriceBreakdown(log)
        case .ratingBreakdown: driveRatingBreakdown(log)
        case .swatchPicker: driveSwatchPicker(log)
        case .filterBar: driveFilterBar(log)
        case .facetSection: driveFacetSection(log)
        case .carousel: driveCarousel(log)
        case .quoteBlock: driveQuoteBlock(log)
        case .linkCard: driveLinkCard(log)
        case .mediaThumbnail: driveMediaThumbnail(log)
        case .mediaControls: driveMediaControls(log)
        case .zoomableImage: driveZoomableImage(log)
        case .productCard: driveProductCard(log)
        case .cartRow: driveCartRow(log)
        case .variantPicker: driveVariantPicker(log)
        case .deliveryCheck: driveDeliveryCheck(log)
        case .checkedField: driveCheckedField(log)
        case .productGallery: driveProductGallery(log)
        case .turntable: driveTurntable(log)
        case .reviewRow: driveReviewRow(log)
        case .cardStack: driveCardStack(log)
        case .quoteBar: driveQuoteBar(log)
        case .ongoingBar: driveOngoingBar(log)
        case .personTitle: drivePersonTitle(log)
        case .requestActionBar: driveRequestActionBar(log)
        case .requestRow: driveRequestRow(log)
        case .profileTile: driveProfileTile(log)
        case .safetyMenu: driveSafetyMenu(log)
        case .overflowMenu: driveOverflowMenu(log)
        case .filterSheet: driveFilterSheet(log)
        case .preferenceForm: drivePreferenceForm(log)
        case .profilePhotoGallery: driveProfilePhotoGallery(log)
        case .profileSection: driveProfileSection(log)
        case .callControls: driveCallControls(log)
        case .participantGrid: driveParticipantGrid(log)
        case .profileCard: driveProfileCard(log)
        case .recordingBar: driveRecordingBar(log)
        case .composer: driveComposer(log)
        case .bubble: driveBubble(log)
        case .fileCard: driveFileCard(log)
        case .mediaMosaic: driveMediaMosaic(log)
        case .pollCard: drivePollCard(log)
        case .locationCard: driveLocationCard(log)
        case .mediaViewer: driveMediaViewer(log)
        case .verificationList: driveVerificationList(log)
        case .findBar: driveFindBar(log)
        case .voiceSearchOverlay: driveVoiceSearchOverlay(log)
        case .matchBreakdown: driveMatchBreakdown(log)
        case .answerCard: driveAnswerCard(log)
        case .celebrationOverlay: driveCelebrationOverlay(log)
        case .completionList: driveCompletionList(log)
        case .mediaGrid: driveMediaGrid(log)
        case .photoSlotGrid: drivePhotoSlotGrid(log)
        case .scanOverlay: driveScanOverlay(log)
        case .promotionList: drivePromotionList(log)
        case .slotPicker: driveSlotPicker(log)
        case .questionAnswerRow: driveQuestionAnswerRow(log)
        case .installmentPlanPicker: driveInstallmentPlanPicker(log)
        case .bundlePicker: driveBundlePicker(log)
        case .categoryTile: driveCategoryTile(log)
        case .thumbnailStrip: driveThumbnailStrip(log)
        case .collectionCard: driveCollectionCard(log)
        case .orderRow: driveOrderRow(log)
        case .bidHistoryList: driveBidHistoryList(log)
        case .addressForm: driveAddressForm(log)
        case .reviewComposer: driveReviewComposer(log)
        case .providerCard: driveProviderCard(log)
        case .dealCard: driveDealCard(log)
        case .bidPanel: driveBidPanel(log)
        case .captureControls: driveCaptureControls(log)
        case .storyViewer: driveStoryViewer(log)
        case .shelf: driveShelf(log)
        case .storedBalanceRow: driveStoredBalanceRow(log)
        case .railSplit: driveRailSplit(log)
        case .listingRow: driveListingRow(log)
        case .locationPicker: driveLocationPicker(log)
        case .listTemplate: driveListTemplate(log)
        case .gridTemplate: driveGridTemplate(log)
        case .detailTemplate: driveDetailTemplate(log)
        case .stepFlowTemplate: driveStepFlowTemplate(log)
        case .infoTemplate: driveInfoTemplate(log)
        case .settingsTemplate: driveSettingsTemplate(log)
        case .formTemplate: driveFormTemplate(log)
        case .searchTemplate: driveSearchTemplate(log)
        case .outcomeTemplate: driveOutcomeTemplate(log)
        case .signInTemplate: driveSignInTemplate(log)
        case .callTemplate: driveCallTemplate(log)
        case .discoveryTemplate: driveDiscoveryTemplate(log)
        case .conversationTemplate: driveConversationTemplate(log)
        case .onboardingTemplate: driveOnboardingTemplate(log)
        case .lockTemplate: driveLockTemplate(log)
        case .shareCodeTemplate: driveShareCodeTemplate(log)
        case .mediaSendTemplate: driveMediaSendTemplate(log)
        case .placePickerTemplate: drivePlacePickerTemplate(log)
        case .tabbedTemplate: driveTabbedTemplate(log)
        case .pagedFeedTemplate: drivePagedFeedTemplate(log)
        case .sheetTemplate: driveSheetTemplate(log)
        case .categoryBrowserTemplate: driveCategoryBrowserTemplate(log)
        case .cameraTemplate: driveCameraTemplate(log)
        case .liveStreamTemplate: driveLiveStreamTemplate(log)
        case .page: drivePage(log)
        case .tip: driveTip(log)
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length
}

/// Where the banner's log test keeps its `isPresented`, which its close button sets and the test sets again.
@MainActor
private final class BannerPresented {
    var isPresented = true
}

/// An app's item, known by its identifier, as the drives hand one to a component that lists things.
struct CoverageItem: Identifiable {
    let id: String
}

/// Why a drive's stand-in for the app's work failed, as an app's network or service would: the log writes its type
/// and case.
enum CoverageFailure: Error {
    case offline
    case declined
    case unavailable
}
