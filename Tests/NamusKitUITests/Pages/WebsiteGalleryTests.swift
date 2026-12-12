#if os(macOS)
import Foundation
import Testing
@testable import NamusKitUI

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
        let molecules = Set(entries.filter { $0.level == .molecules }.map(\.id))
        #expect(molecules == [
            // Two or more atoms as one unit, and the samples that show them: avatars, badges, chips, icon buttons
            // and tiles, swatches, marks, rings, and the price and countdown texts.
            "base.avatar", "base.avatarSymbol", "base.avatarWithoutName", "base.badgeCount", "base.badgeDiscount",
            "base.badgeLabel", "base.badgeMuted", "base.badgeOverflow", "base.chip", "base.chipSelected",
            "base.chipWithCount", "base.chipWithTokens", "base.chipWithTone", "base.iconButtonBorderless",
            "base.iconButtonFloating", "base.iconButtonFloatingDisabled", "base.iconButtonOverMedia",
            "base.iconButtonPrimary", "base.iconButtonSecondaryDestructive", "base.iconButtonWithTokens",
            "control.flowStack", "control.flowStackCentered", "control.segmentedRing",
            "control.segmentedRingDifferentiated", "control.swatch", "control.swatchDisabled", "control.swatchPattern",
            "conversation.badgeSymbol", "conversation.codeGroups", "conversation.iconFilled", "conversation.typingDots",
            "conversation.waveformBars", "conversation.waveformBarsLive",
            "mark.imagePlaceholder", "mark.stepConnector", "mark.stepConnectorVertical", "mark.stepMarker",
            "mark.stepMarkerPlain", "mark.swipeStamp", "mark.verificationBadge", "mark.verificationBadgeCaptioned",
            "text.countdown", "text.countdownEnded", "text.countdownEndingSoon", "text.originalPriceText",
            "text.originalPriceTextCaption", "text.priceText", "text.priceTextFree", "text.priceTextProminent",
            "text.priceTextUnitPrice",
            "base.listRow", "base.listRowPlain", "base.banner", "base.bannerPlain", "base.emptyState",
            "conversation.qrCode", "gesture.selectableRow", "gesture.selectableRowSelecting",
            "gesture.selectableRowTicked",
            "progress.pageIndicator", "progress.pageIndicatorWindowed", "progress.pageIndicatorSegments",
            "progress.countdown", "progress.countdownEndingSoon", "progress.countdownEnded", "progress.stepProgress",
            "progress.stepProgressFailed", "progress.statusTimeline", "progress.statusTimelineExpandable",
            "content.ratingPicker", "content.ratingPickerUnset", "content.ratingPickerDisabled", "content.tagList",
            "content.tagListPlain", "content.sectionHeader", "content.sectionHeaderPlain", "content.expandableText",
            "content.expandableTextExpanded", "content.factRow", "content.factRowConcealed",
            "content.factRowEmphasized",
            "input.quantityStepper", "input.quantityStepperAtMinimum", "input.quantityStepperUpdating",
            "input.rangeSlider", "input.rangeSliderSingle", "input.chipGroup", "input.chipGroupScrolling",
            "input.filterToken", "input.sortMenu",
            "display.priceLabel", "display.priceLabelDiscounted", "display.priceLabelUnavailable",
            "display.ratingIndicator", "display.ratingIndicatorCompact", "display.ratingIndicatorEmpty",
            "display.loadedImage", "display.loadedImageConcealed", "display.emptyStateFailure", "display.actionBar",
            "display.actionBarLoading", "display.actionBarPrimaryDisabled",
            "form.phoneField", "form.phoneFieldInvalid", "form.formField", "form.formFieldHelp", "form.formFieldError",
            "form.formFieldOverLimit", "form.formFieldSecure", "form.formFieldMultiline", "form.cooldownButtonCooling",
            "form.cooldownButtonReady",
            "common.footnote", "common.footnoteLearnMore", "common.featureRow", "common.featureRowPlain",
            "common.gatedContentLocked", "common.gatedContentRequested", "common.gatedContentUnlocked",
            "common.sponsoredMark", "common.sponsoredMarkPlain", "common.bannerBar", "common.linkConfirmation",
            "entry.searchField", "entry.searchFieldWithText", "entry.searchFieldSubmitting",
            "entry.searchSuggestionRow", "entry.searchSuggestionRowRecent", "entry.searchSuggestionRowCategory",
            "entry.codeField", "entry.codeFieldTyped", "entry.codeFieldInvalid", "entry.codeFieldAlphanumeric",
            "entry.copyableText", "entry.copyableTextLabelled",
            "feedback.toast", "feedback.toastWithAction", "feedback.toastWithLeading", "feedback.swipeActionBar",
            "feedback.swipeActionBarCounted", "feedback.histogramRow", "feedback.histogramRowSelected",
            "feedback.histogramRowEmpty",
            "people.avatarPresence", "people.avatarPresenceLarge", "people.avatarEditable",
            "people.avatarRingSegments", "people.avatarRingProgress", "people.avatarDecorated",
            "people.addressCard",
            "people.addressCardSelectable", "people.addressCardUnavailable",
            "people.avatarStack", "people.avatarStackOverflow",
            "entry.couponField", "entry.couponFieldApplied", "entry.couponFieldRejected", "entry.numberPad",
            "entry.numberPadLocked",
            "input.pollOptionRow", "input.pollOptionRowResults", "input.suggestionChips", "input.holdToConfirmButton",
            "display.quotaMeter", "display.quotaMeterExhausted", "display.quotaMeterUnlimited", "display.receiptRow",
            "display.receiptRowMember",
            "chat.timestampLine", "chat.timestampLineFlagged", "chat.timestampLineOnMedia",
            "chat.timestampLineRightToLeft", "chat.inlineNotice", "chat.inlineNoticeBand", "chat.inlineNoticeDay",
            "chat.inlineNoticeAction", "chat.typingIndicator", "chat.typingIndicatorGroup", "chat.reactionStrip",
            "chat.reactionStripOverflow", "chat.reactionPicker", "chat.reactionPickerChosen", "chat.voiceClipPlayer",
            "chat.voiceClipPlayerPlaying", "chat.voiceClipPlayerFailed", "chat.voiceClipPlayerLive",
            "chat.voiceClipPlayerLoading", "chat.voiceClipPlayerPaused", "chat.voiceClipPlayerEnded",
            "chat.transferOverlay", "chat.transferOverlayUpload", "chat.transferOverlayMoving",
            "chat.transferOverlayFailed", "chat.transferOverlayCancelled", "chat.sendButton", "chat.sendButtonRecord",
            "chat.sendButtonSave", "chat.sendButtonDisabled", "chat.jumpButton", "chat.jumpButtonCount",
            "call.actionTiles", "call.actionTilesToggled", "call.actionTileSquare", "call.actionTilePlain",
            "call.actionTileBadged", "call.actionTileProgress", "call.actionTileDisabled", "call.callHeaderRinging",
            "call.callHeaderConnected", "call.callHeaderEnded", "call.callRowMissed", "call.callRowOutgoing",
            "call.callRowRepeated",
            "feedback.swipeActionBarBoosted",
            "measure.scaleIndicator", "measure.scaleIndicatorEnds", "measure.thresholdNote",
            "measure.thresholdNoteReached", "measure.completenessCard", "measure.completenessCardComplete",
            "measure.dataTable", "measure.dataTableUnits",
            "share.placeRow", "share.placeRowCurrentLocation", "share.sharedContactCard",
            "share.sharedContactCardKnown", "share.sharedContactCardYou",
            "media.shutterButton", "media.shutterButtonRecording", "media.shutterButtonDisabled",
            "setting.themePicker", "setting.themePickerDark"
        ])
        // A score is drawn by the ring gauge style, a molecule, but a sample's level is read from the types it
        // names, and a style named by its shorthand, `.gaugeStyle(.ring)`, names none: until the reader reads
        // shorthands, such a sample lists with the atoms, as the button, ring and toggle styles' samples do.
        #expect(entries.first { $0.id == "control.scoreGauge" }?.level == .atoms)
        #expect(entries.first { $0.id == "base.avatar" }?.level == .molecules)
        #expect(entries.contains { $0.id == "control.slider" })
    }

    @Test("A sample that shows an organism is listed at the organisms' level")
    func organismSamplesListed() throws {
        let organisms = Set(try WebsiteGallery.entries().filter { $0.level == .organisms }.map(\.id))
        #expect(organisms == [
            "share.securityCodeCard", "share.securityCodeCardVerified", "share.securityCodeCardChanged"
        ])
    }

    @Test("A component's level is the folder it's declared in")
    func componentLevelsFromFolders() throws {
        let levels = try WebsiteGallery.Levels.kit()
        #expect(levels.components["ListRow"] == .molecules)
        #expect(levels.components["QRCodeImage"] == .molecules)
        #expect(levels.components["SecurityCodeCard"] == .organisms, "a card holding the QR code molecule")
        #expect(levels.components["Avatar"] == .molecules)
        #expect(levels.components["Avatar.presence"] == .molecules, "a method its folder adds to another type")
        #expect(levels.components["Avatar.ring"] == .molecules)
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

    @Test("A method a folder adds to another type counts where a case names both the type and the method")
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
        #expect(WebsiteGallery.Levels.extensionMethods(in: source) == ["Avatar.presence", "View.toast"])
        let components = ["Avatar", "Avatar.presence", "ListRow"]
        let named = WebsiteGallery.Levels.named(by: ["Avatar", "presence"], among: components)
        #expect(named == ["Avatar", "Avatar.presence"])
        #expect(WebsiteGallery.Levels.named(by: ["ProgressView", "ring", "presence"], among: components).isEmpty)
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
        #expect(WebsiteGallery.spoken(.base(.avatar)) == "Ada Lovelace")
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
        #expect(row.hasPrefix("Ada Lovelace; Online"), "\(row)")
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
#endif
