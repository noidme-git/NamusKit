import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the progress samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ProgressSampleView`.
    static func progressDuty(of sample: ProgressSample) -> Duty {
        switch sample {
        case .pageIndicator, .pageIndicatorWindowed, .pageIndicatorSegments:
            .writes(.pageIndicator)
        case .countdown, .countdownEndingSoon, .countdownEnded:
            .writes(.countdown)
        case .stepProgress, .stepProgressFailed:
            .writes(.stepProgress)
        case .statusTimeline, .statusTimelineExpandable:
            .writes(.statusTimeline)
        case .statusTimelineCollapsed:
            .writes(.statusTimeline)
        case .shipmentTimeline, .shipmentTimelineDelivered:
            .writes(.shipmentTimeline)
        case .ongoingBar, .ongoingBarStop:
            .writes(.ongoingBar)
        case .dealCard, .dealCardUpcoming, .dealCardPriceRange, .dealCardPricePerPeriod:
            .writes(.dealCard)
        case .bidPanel, .bidPanelWon:
            .writes(.bidPanel)
        case .bidHistory:
            .writes(.bidHistoryList)
        }
    }

    /// What one of the content samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ContentSampleView`.
    static func contentDuty(of sample: ContentSample) -> Duty {
        switch sample {
        case .ratingPicker, .ratingPickerUnset, .ratingPickerDisabled:
            .writes(.ratingPicker)
        case .tagList, .tagListPlain:
            .silent(.tagList)
        case .sectionHeader, .sectionHeaderPlain:
            .writes(.sectionHeader)
        case .expandableText, .expandableTextExpanded:
            .writes(.expandableText)
        case .factRow, .factRowConcealed, .factRowEmphasized:
            // The row only draws; the concealment over a hidden value writes as it's hidden or shown.
            .writes(.concealed)
        case .factList, .factListCollapsed, .factListLines, .productDeclarations:
            .writes(.factList)
        case .locationLine, .locationLineStatuses: .writes(.locationLine)
        case .disclosureRow, .disclosureRowExpanded, .disclosureRowStyle: .writes(.disclosureRow)
        case .ratingPickerLabels: .writes(.ratingPicker)
        case .deliveryPromiseLine, .deliveryPromiseLineCompact, .deliveryPromiseLineUnavailable:
            .writes(.deliveryPromiseLine)
        }
    }

    /// Draws a ``RatingPicker`` the app changes, then rates and clears it through the seam its gestures and actions
    /// call, and returns what it writes.
    static func driveRatingPicker(_ log: Log) -> [Written] {
        func picker(_ rating: Int) -> some View {
            RatingPicker(appText, selection: .constant(rating), systemImage: appText).log(log)
        }
        let stage = Stage(picker(0))
        stage.show(picker(3))
        let events = RatingPickerEvents(log: log)
        events.personRated(4, from: 3, source: .tap)
        events.personRated(4, from: 4, source: .drag)
        events.personRated(0, from: 4, source: .accessibility)
        return [
            Written(.debug, "valueChanged value=3"),
            Written(.info, "rated value=4 source=tap"),
            Written(.info, "cleared source=accessibility")
        ]
    }

    /// Draws a ``PageIndicator`` the app moves, then goes to pages through the seam its gestures and actions call, and
    /// returns what it writes.
    static func drivePageIndicator(_ log: Log) -> [Written] {
        func indicator(_ page: Int) -> some View {
            PageIndicator(count: 5, selection: .constant(page)).log(log)
        }
        let stage = Stage(indicator(0))
        stage.show(indicator(2))
        let events = PageIndicatorEvents(log: log)
        var moves = PositionMoves()
        PageIndicator.go(.constant(2), to: 3, source: .tap, events: events, moves: &moves)
        PageIndicator.go(.constant(3), to: 4, source: .scrub, events: events, moves: &moves)
        PageIndicator.go(.constant(4), to: 1, source: .keyboard, events: events, moves: &moves)
        return [
            Written(.debug, "pageChanged page=2"),
            Written(.info, "dotTapped page=3"),
            Written(.info, "scrubbed page=4"),
            Written(.info, "adjusted page=1 source=keyboard")
        ]
    }

    /// Steps titled with ``appText``: the first `done` complete, the next in `status`, the rest upcoming.
    static func appSteps(done: Int, next status: ProgressStep.Status, count: Int = 4) -> [ProgressStep] {
        (0..<count).map { index in
            let stepStatus: ProgressStep.Status = index < done ? .complete : index == done ? status : .upcoming
            return ProgressStep(
                id: "\(appText) \(index)",
                title: Text(verbatim: appText),
                detail: Text(verbatim: appText),
                date: AccessibilityCoverageTests.moment,
                status: stepStatus
            )
        }
    }

    /// Draws a ``StepProgress`` as its task moves on and fails, then goes back to a step through the seam its buttons
    /// call, and returns what it writes.
    static func driveStepProgress(_ log: Log) -> [Written] {
        func bar(_ steps: [ProgressStep]) -> some View {
            StepProgress(steps) { _ in }.log(log)
        }
        let stage = Stage(bar(appSteps(done: 1, next: .current)))
        stage.show(bar(appSteps(done: 2, next: .current)))
        stage.show(bar(appSteps(done: 2, next: .failed)))
        let steps = appSteps(done: 2, next: .failed)
        StepProgress.select(steps[0], at: 0, events: StepProgressEvents(log: log)) { _ in }
        return [
            Written(.debug, "currentChanged step=3 status=current"),
            Written(.debug, "currentChanged step=3 status=failed"),
            Written(.info, "stepTapped step=1")
        ]
    }

    /// Draws a ``StatusTimeline`` as its process moves on, then shows and hides a step's detail through the seam its
    /// buttons call, and returns what it writes.
    static func driveStatusTimeline(_ log: Log) -> [Written] {
        func timeline(_ steps: [ProgressStep]) -> some View {
            StatusTimeline(steps).log(log)
        }
        let stage = Stage(timeline(appSteps(done: 0, next: .current)))
        stage.show(timeline(appSteps(done: 1, next: .current)))
        let expanded = HeldValue<Set<ProgressStep.ID>>([])
        let events = StatusTimelineEvents(log: log)
        StatusTimeline.toggle(appText, at: 1, in: expanded.binding, events: events)
        StatusTimeline.toggle(appText, at: 1, in: expanded.binding, events: events)
        // Collapsed to its newest step, it writes nothing until a person shows all, through the seam its button calls.
        _ = Stage(StatusTimeline(appSteps(done: 1, next: .current), collapsedCount: 1).log(log))
        StatusTimelineLook.showAll(
            HeldValue(false).binding,
            revealing: 1,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: events
        )
        return [
            Written(.debug, "currentChanged step=2 status=current"),
            Written(.info, "expanded step=2"),
            Written(.info, "collapsed step=2"),
            Written(.info, "showAll"),
            Written(.debug, "revealed count=1")
        ]
    }

    /// Draws a ``ShipmentTimeline`` at its second stage, then with a problem the carrier reported there, then taps
    /// help through the seam its button calls, and returns what it writes under its own category.
    static func driveShipmentTimeline(_ log: Log) -> [Written] {
        let item = ImageReference(id: appText, accessibilityLabel: Text(verbatim: appText))
        func timeline(_ exception: Text?) -> some View {
            let reached = ProgressStep(id: appText, title: Text(verbatim: appText), status: .complete)
            let next = ProgressStep(id: "next", title: Text(verbatim: appText), status: .current)
            let stages = [ShipmentStage(reached), ShipmentStage(next, exception: exception)]
            return ShipmentTimeline(stages, arrival: Text(verbatim: appText), items: [item]) {}
                .frame(width: 360)
                .log(log)
        }
        Stage(timeline(nil)).show(timeline(Text(verbatim: appText)))
        ShipmentTimelineLook.help(events: ShipmentTimelineEvents(log: log)) {}
        return [
            Written(.notice, "shown stage=2 status=current"),
            Written(.warning, "problemShown stage=2"),
            Written(.info, "helpTapped")
        ]
    }

    /// Draws a ``SectionHeader`` and taps its action through the seam its button calls, and returns what it writes.
    static func driveSectionHeader(_ log: Log) -> [Written] {
        // Drawing it writes nothing; a tap goes through the seam its action calls.
        _ = Stage(SectionHeader(appText, count: 3, actionTitle: appText) {}.log(log))
        SectionHeader.perform({}, events: SectionHeaderEvents(log: log))
        return [Written(.info, "actionTapped")]
    }

    /// Draws ``ExpandableText`` and shows its words whole and cuts them again through the seam its button calls, and
    /// returns what it writes.
    static func driveExpandableText(_ log: Log) -> [Written] {
        _ = Stage(ExpandableText(appText, collapsedLines: 1).log(log))
        let isExpanded = HeldValue(false)
        let events = ExpandableTextEvents(log: log)
        ExpandableText.toggle(isExpanded.binding, motion: .standard, events: events)
        ExpandableText.toggle(isExpanded.binding, motion: .standard, events: events)
        return [
            Written(.info, "expanded"),
            Written(.info, "collapsed")
        ]
    }

    /// What one of the input samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `InputSampleView`.
    static func inputDuty(of sample: InputSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .quantityStepper, .quantityStepperAtMinimum, .quantityStepperUpdating:
            .writes(.quantityStepper)
        case .rangeSlider, .rangeSliderSingle:
            .writes(.rangeSlider)
        case .chipGroup, .chipGroupScrolling:
            .writes(.chipGroup)
        case .chipGroupMarked:
            .writes(.chipGroup)
        case .filterToken:
            .writes(.filterToken)
        case .sortMenu:
            .writes(.sortMenu)
        case .pollOptionRow, .pollOptionRowResults:
            .writes(.pollOptionRow)
        case .suggestionChips:
            .writes(.suggestionChips)
        case .tabStrip, .tabStripUnderline:
            .writes(.tabStrip)
        case .holdToConfirmButton:
            .writes(.holdToConfirmButton)
        case .choiceGroup, .choiceGroupMultiple, .choiceGroupExpanded, .paymentMethodRow:
            // A payment method's row only draws; the group around it writes the choice.
            .writes(.choiceGroup)
        case .swatchPicker, .swatchPickerOverflow, .swatchPickerTiles:
            .writes(.swatchPicker)
        case .filterBar, .filterBarQuick:
            .writes(.filterBar)
        case .optionSearchList, .optionSearchListSingle, .optionSearchListGrouped:
            .writes(.optionSearchList)
        case .variantPicker, .variantPickerMissing:
            .writes(.variantPicker)
        case .bundlePicker: .writes(.bundlePicker)
        case .facetSection, .facetSectionCounts, .facetSectionToggle, .facetSectionRange, .facetSectionRating,
             .facetSectionSearchable:
            .writes(.facetSection)
        case .filterSheet: .writes(.filterSheet)
        case .preferenceForm: .writes(.preferenceForm)
        case .slotPicker: .writes(.slotPicker)
        case .installmentPlanPicker: .writes(.installmentPlanPicker)
        case .storedBalanceRow, .storedBalanceRowUnavailable: .writes(.storedBalanceRow)
        case .variantPickerPrices: .writes(.variantPicker)
        case .filterSheetPanes: .writes(.filterSheet)
        case .locationPicker, .locationPickerTurnedOff: .writes(.locationPicker)
        }
    }

    /// What one of the display samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `DisplaySampleView`.
    static func displayDuty(of sample: DisplaySample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .priceLabel, .priceLabelDiscounted, .priceLabelUnavailable, .priceLabelRange, .priceLabelPerPeriod,
             .priceLabelRangePerPeriod, .priceLabelDeal:
            .silent(.priceLabel)
        case .ratingIndicator, .ratingIndicatorCompact, .ratingIndicatorEmpty, .ratingIndicatorPill:
            .silent(.ratingIndicator)
        case .loadedImage, .loadedImageConcealed:
            .writes(.loadedImage)
        case .emptyStateFailure:
            .writes(.emptyState)
        case .emptyStateIllustration:
            .writes(.emptyState)
        case .actionBar, .actionBarLoading, .actionBarPrimaryDisabled, .actionBarDisabledReason, .actionBarLeading,
             .actionBarSystemPrimary:
            .writes(.actionBar)
        case .categoryTileMarked:
            .writes(.categoryTile)
        case .quotaMeter, .quotaMeterRenewsInDays, .quotaMeterExhausted, .quotaMeterUnlimited, .quotaMeterRenewsOn,
             .quotaMeterValidTill:
            .writes(.quotaMeter)
        case .receiptRow, .receiptRowMember:
            .silent(.receiptRow)
        case .priceBreakdown:
            .writes(.priceBreakdown)
        case .ratingBreakdown, .ratingBreakdownEmpty:
            .writes(.ratingBreakdown)
        case .productCard, .productCardList, .productCardCompact, .productCardSoldOut, .productCardLoading,
             .productCardAccessory, .productCardInCart, .productCardPriceRange, .productCardPricePerPeriod,
             .productCardPriceRangePerPeriod:
            .writes(.productCard)
        case .cartRow, .cartRowSaved, .cartRowOutOfStock, .cartRowSelectable, .cartRowDetailed, .cartRowSummary,
             .cartRowExtras:
            .writes(.cartRow)
        case .cartRowChoosing: .writes(.choiceGroup) // An order's lines only draw; their group writes the choice.
        case .reviewRow, .reviewRowReported:
            .writes(.reviewRow)
        case .reviewRowVariant:
            .writes(.reviewRow)
        case .promotionTile, .promotionTileApplied, .promotionTileUnavailable: .writes(.promotionTile)
        case .promotionList: .writes(.promotionList)
        case .questionAnswerRow: .writes(.questionAnswerRow)
        case .categoryTile: .writes(.categoryTile)
        case .collectionCard: .writes(.collectionCard)
        case .orderRow: .writes(.orderRow)
        case .shelf, .shelfLoading, .shelfFailed: .writes(.shelf)
        case .railSplit: .writes(.railSplit)
        case .listingRow, .listingRowOutOfStock: .writes(.listingRow)
        }
    }
}

extension LogCoverageTests {
    // MARK: - Driving the components, as ``drive(_:into:)`` asks

    static func driveQuantityStepper(_ log: Log) -> [Written] {
        func stepper(_ value: Int, isUpdating: Bool = false) -> some View {
            QuantityStepper(value: .constant(value), in: 1...10, isUpdating: isUpdating) {}.log(log)
        }
        // The app changing the quantity, then updating it.
        let stage = Stage(stepper(2))
        stage.show(stepper(3))
        stage.show(stepper(3, isUpdating: true))
        stage.show(stepper(3))
        // VoiceOver's swipes and its Remove action, run on the drawn number as VoiceOver runs them. The minus, plus
        // and trash can are system buttons, which nothing off screen can tap; they call the same rules, with
        // `source: .button`, which QuantityStepperTests checks.
        try? DrawnAccessibility(stepper(3)).adjust(.increment)
        try? DrawnAccessibility(stepper(10)).adjust(.increment)
        try? DrawnAccessibility(stepper(5)).adjust(.decrement)
        try? DrawnAccessibility(stepper(1)).adjust(.decrement)
        try? DrawnAccessibility(stepper(1)).performAction(named: "Remove")
        try? DrawnAccessibility(stepper(4, isUpdating: true)).adjust(.increment)
        return [
            Written(.debug, "value n=3"),
            Written(.debug, "updating isOn=true"),
            Written(.debug, "updating isOn=false"),
            Written(.info, "incremented source=accessibility"),
            Written(.warning, "atMaximum"),
            Written(.info, "decremented source=accessibility"),
            Written(.warning, "atMinimum"),
            Written(.info, "removeTapped source=accessibility"),
            Written(.warning, "refused reason=updating")
        ]
    }

    static func driveRangeSlider(_ log: Log) -> [Written] {
        func slider(_ range: ClosedRange<Double>) -> some View {
            RangeSlider(appText, value: .constant(range), in: 0...10_000, step: 100, format: .number).log(log)
        }
        // Drawing it, and the app changing its range, writes nothing: only a person moving a thumb.
        let stage = Stage(slider(1_000...5_000))
        stage.show(slider(2_000...5_000))
        // VoiceOver's swipes, run on the drawn thumbs as VoiceOver runs them. A drag and the arrow keys need a screen;
        // RangeSliderTests checks the pure steps they take, the drag's in both directions, and a cancelled drag's end.
        // They write only what moved, so the thumbs move an app's state; a swipe at a bound is refused.
        let range = HeldValue(1_000.0...5_000.0)
        try? DrawnAccessibility(
            RangeSlider(appText, value: range.binding, in: 0...10_000, step: 100, format: .number).log(log)
        ).adjust(.increment) {
            AccessibilityWords($0).label?.hasSuffix("minimum") == true
        }
        let single = HeldValue(25.0)
        let singleSlider = DrawnAccessibility(
            RangeSlider(appText, value: single.binding, in: 1...100, format: .number).log(log)
        )
        try? singleSlider.adjust(.decrement)
        single.value = 1
        try? singleSlider.adjust(.decrement)
        return [
            Written(.info, "adjusted thumb=lower source=accessibility"),
            Written(.debug, "settled lowerBand=1 upperBand=3"),
            Written(.info, "adjusted thumb=value source=accessibility"),
            Written(.debug, "settled band=1"),
            Written(.warning, "atMinimum thumb=value")
        ]
    }

    static func driveChipGroup(_ log: Log) -> [Written] {
        let options = ["Hiking", "Jazz", "Travel"].map { FilterFacet.Option(id: $0, title: Text(verbatim: appText)) }
        func group(_ chosen: Set<String>) -> some View {
            ChipGroup(appText, options: options, selection: .constant(chosen), limit: 2).log(log)
        }
        let stage = Stage(group(["Jazz"]))
        stage.show(group(["Jazz", "Travel"]))
        // An option the app marks draws its mark, and writes nothing of it.
        let mark = FilterFacet.OptionMark(
            systemImage: appText,
            tone: .success,
            accessibilityLabel: Text(verbatim: appText)
        )
        let marked = [FilterFacet.Option(id: "Marked", title: Text(verbatim: appText), mark: mark)]
        _ = Stage(ChipGroup(appText, options: marked, selection: .constant(Set<String>())).log(log))
        // Each chip is a system toggle, which nothing off screen can toggle: its binding sets the selection through
        // toggleChip, run here as the binding runs it.
        let chosen = HeldValue<Set<String>>(["Jazz", "Travel"])
        let selection = OptionSelection.multiple(chosen.binding, limit: 2)
        let events = ChipGroupEvents(log: log)
        selection.toggleChip("Hiking", at: 0, isOn: true, options: options, events: events)
        selection.toggleChip("Jazz", at: 1, isOn: false, options: options, events: events)
        return [
            Written(.debug, "selectionCount count=2"),
            Written(.warning, "limitReached limit=2"),
            Written(.info, "chipToggled index=1 isOn=false")
        ]
    }

    static func driveFilterToken(_ log: Log) -> [Written] {
        _ = Stage(FilterToken(appText, id: appText) {}.log(log))
        // Its remove button is a system button, which nothing off screen can tap: it removes through
        // FilterTokenLook, run here as the button runs it.
        let events = FilterTokenEvents(log: log)
        FilterTokenLook.remove(id: appText, events: events) {}
        FilterTokenLook.remove(id: nil, events: events) {}
        return [
            Written(.info, "removed facet=<redacted>"),
            Written(.info, "removed")
        ]
    }

    static func driveSortMenu(_ log: Log) -> [Written] {
        let options = ["relevance", "newest"].map { SortMenu.Option(id: $0, title: Text(verbatim: appText)) }
        func menu(_ chosen: String) -> some View {
            SortMenu(options: options, selection: .constant(chosen)).log(log)
        }
        let stage = Stage(menu("relevance"))
        stage.show(menu("newest"))
        // Its `opened` entry is written as the platform builds the open menu, which a drawing off screen never does:
        // no test here can open it, so `opened` goes untested off screen. Its picker is a system control, which
        // nothing off screen can choose in: its binding chooses through SortMenuLook, run here as the binding runs it.
        SortMenuLook.choose(
            "relevance",
            in: options,
            selection: HeldValue("newest").binding,
            events: SortMenuEvents(log: log)
        )
        return [
            Written(.debug, "selection index=1"),
            Written(.info, "chosen index=0")
        ]
    }

    static func driveLoadedImage(_ log: Log) -> [Written] {
        // Its loads run in a task, which a drawing off screen may or may not start, and start again as its frame
        // settles: drawn hidden, it loads nothing and writes nothing either way. LoadedImageTests drives the loads.
        // Its retry is a system button, which nothing off screen can tap: it retries through LoadedImageLook, run here
        // as the button runs it.
        _ = Stage(LoadedImage(nil).log(log))
        LoadedImageLook.retry(attempt: HeldValue(0).binding, events: LoadedImageEvents(log: log))
        return [Written(.info, "retryTapped")]
    }

    static func driveActionBar(_ log: Log) -> [Written] {
        func bar(isLoading: Bool) -> some View {
            ActionBar(isLoading: isLoading, primary: BarAction(appText) {}) {
                Text(verbatim: appText)
            }
            .log(log)
        }
        let stage = Stage(bar(isLoading: false))
        stage.show(bar(isLoading: true))
        stage.show(bar(isLoading: false))
        // Its actions are system buttons, which nothing off screen can tap: they tap through ActionBarLook, run here as
        // the buttons run it.
        let events = ActionBarEvents(log: log)
        ActionBarLook.tap(BarAction(appText) {}, kind: .primary, events: events)
        ActionBarLook.tap(BarAction(appText) {}, kind: .secondary, events: events)
        return [
            Written(.debug, "loading isOn=true"),
            Written(.debug, "loading isOn=false"),
            Written(.info, "primaryTapped"),
            Written(.info, "secondaryTapped")
        ] + driveActionBarDisabled(log) + driveActionBarLeading(log)
    }
}
