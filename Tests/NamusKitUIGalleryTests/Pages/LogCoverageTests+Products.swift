import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``ProductCard`` for a product named and identified with the app's text, then opens, saves, adds, asks
    /// why it shows, adds one through its stepper and chooses one of the app's items through the seams its button, its
    /// heart, its plus button, its stepper, its menu and VoiceOver's actions call, and returns what it writes.
    static func driveProductCard(_ log: Log) -> [Written] {
        let product = ProductSummary(
            id: appText,
            title: Text(verbatim: appText),
            subtitle: Text(verbatim: appText),
            price: Pricing(amount: 499, currencyCode: "INR"),
            highlights: [Highlight(Text(verbatim: appText))],
            stock: .limited(remaining: 2),
            isSponsored: true
        )
        _ = Stage(ProductCard(product, isSaved: .constant(false), onAdd: {}, onOpen: {}).frame(width: 180).log(log))
        let events = ProductCardEvents(log: log)
        let isSaved = HeldValue(false)
        ProductCardLook.open(appText, events: events) {}
        let heart = ProductCardLook.saved(isSaved.binding, events: events)
        heart.wrappedValue = true
        ProductCardLook.perform(.add, from: .control, with: .init(onAdd: {}), events: events)
        ProductCardLook.perform(.unsave, from: .menu, with: .init(isSaved: isSaved.binding), events: events)
        ProductCardLook.perform(.explain, from: .accessibility, with: .init(onExplain: {}), events: events)
        let quantity = ProductCardLook.cartQuantity(HeldValue(1).binding, events: events)
        quantity.wrappedValue = 2
        let items = [MenuAction(id: appText, String(appText)) {}]
        ProductCardLook.run(menuItem: appText, in: items, events: events)
        return [
            Written(.debug, "appeared item=<redacted>"),
            Written(.info, "opened item=<redacted>"),
            Written(.info, "saveToggled isOn=true source=control"),
            Written(.info, "quickAdded source=control"),
            Written(.info, "saveToggled isOn=false source=menu"),
            Written(.info, "explainTapped source=accessibility"),
            Written(.info, "quantityChanged direction=up source=control"),
            Written(.info, "menuItemChosen index=0")
        ]
    }

    /// Draws a ``CartRow`` for a sold-out line named and identified with the app's text, which says everything else a
    /// line can in the app's text too, then a line whose price went up, then one that the app's text says can't be
    /// ordered as it is, then one at its limit, which the app's text explains, then saves, moves and removes through
    /// the seam its buttons and its stepper's trash call, asks to change its options through its chip's, chooses it
    /// through its checkbox's, runs an action of the app's, identified and titled with the app's text, through the
    /// seam its buttons call, removes an extra identified and titled with it through its Remove's, and returns what it
    /// writes.
    static func driveCartRow(_ log: Log) -> [Written] {
        var line = CartLine(
            id: appText,
            title: Text(verbatim: appText),
            details: Text(verbatim: appText),
            provider: Text(verbatim: appText),
            highlights: [Highlight(Text(verbatim: appText))],
            price: Price(amount: 499, currencyCode: "INR"),
            originalPrice: Price(amount: 999, currencyCode: "INR"),
            originalCaption: Text(verbatim: appText),
            offersNote: Text(verbatim: appText),
            stock: .outOfStock,
            delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: appText), cutoff: .distantFuture)
        )
        func row(_ line: CartLine) -> some View {
            CartRow(line, quantity: .constant(1), onSaveForLater: {}, onRemove: {}).frame(width: 360).log(log)
        }
        let stage = Stage(row(line))
        line.stock = .inStock
        line.previousPrice = Price(amount: 399, currencyCode: "INR")
        stage.show(row(line))
        line.issue = Text(verbatim: appText)
        stage.show(row(line))
        line.maximumQuantity = 1
        line.limitNote = Text(verbatim: appText)
        stage.show(row(line))
        let events = CartRowEvents(log: log)
        CartRowLook.run(.saveForLater, id: appText, events: events) {}
        CartRowLook.run(.moveToCart, id: appText, events: events) {}
        CartRowLook.run(.remove, id: appText, events: events) {}
        CartRowLook.changeVariant(id: appText, events: events) {}
        CartRowLook.choose(true, id: appText, events: events, isSelected: .constant(false))
        let action = MenuAction(id: appText, Text(verbatim: appText)) {}
        CartRowLook.runAction(appText, in: [action], lineID: appText, events: events)
        let extra = CartLine.AddOn(id: appText, title: Text(verbatim: appText), price: nil, isAttached: true)
        _ = CartRowLook.removeAddOn(appText, in: [extra], lineID: appText, removing: [], events: events)
        return [
            Written(.warning, "outOfStockShown status=outOfStock"),
            Written(.debug, "priceChangedShown direction=up"),
            Written(.debug, "issueShown"),
            Written(.debug, "limitShown"),
            Written(.info, "savedForLater item=<redacted>"),
            Written(.info, "movedToCart item=<redacted>"),
            Written(.info, "removed item=<redacted>"),
            Written(.info, "variantTapped item=<redacted>"),
            Written(.info, "chosen isOn=true item=<redacted>"),
            Written(.info, "actionTapped index=0 item=<redacted>"),
            Written(.info, "addOnRemoved index=0 item=<redacted>")
        ]
    }

    /// Draws a ``VariantPicker`` whose dimensions are named with the app's text, asked to show what's missing, then
    /// chooses, clears and opens the size chart through the seams its pickers and its button call, and returns what it
    /// writes.
    static func driveVariantPicker(_ log: Log) -> [Written] {
        let dimension = VariantDimension(
            id: appText,
            title: Text(verbatim: appText),
            options: [
                .init(id: appText, name: Text(verbatim: appText)),
                .init(id: "b", name: Text(verbatim: appText), stock: .outOfStock)
            ],
            offersSizeChart: true
        )
        _ = Stage(
            VariantPicker([dimension], selection: .constant([:]), showsMissing: true) { _ in }
                .environment(\.announcer, Announcer { _ in })
                .frame(width: 360)
                .log(log)
        )
        let events = VariantPickerEvents(log: log)
        let selection = HeldValue<[String: String]>([:])
        VariantPickerLook.choose("b", in: dimension, at: 0, selection: selection.binding, events: events)
        VariantPickerLook.choose(nil, in: dimension, at: 0, selection: selection.binding, events: events)
        let sizeChart = VariantPickerLook.sizeChart(of: dimension, at: 0, events: events, open: { _ in })
        sizeChart?()
        return [
            Written(.warning, "missingRequired dimension=0"),
            Written(.info, "chosen dimension=0 option=1"),
            Written(.warning, "unavailableChosen dimension=0"),
            Written(.info, "cleared dimension=0"),
            Written(.info, "sizeChartTapped dimension=0")
        ]
    }

    /// Draws a ``DeliveryCheck`` for a code given as the app's text, without an answer and with the app's, which
    /// shows untold, then tells the app's estimate as a check ends and taps Change, through the seams its check and its
    /// Change button call, and returns what it writes. Its field writes the check itself.
    static func driveDeliveryCheck(_ log: Log) -> [Written] {
        let estimate = DeliveryEstimate(isDeliverable: true, acceptsPaymentOnDelivery: true)
        func check(_ answer: DeliveryCheck.Answer?) -> some View {
            DeliveryCheck(postalCode: .constant(appText), answer: answer) { _ in }
                .environment(\.announcer, Announcer { _ in })
                .frame(width: 360)
                .log(log)
        }
        let stage = Stage(check(nil))
        stage.show(check(DeliveryCheck.Answer(postalCode: appText, estimate: estimate)))
        let events = DeliveryCheckEvents(log: log)
        let quiet = Announcer { _ in }
        DeliveryCheckLook.tell(estimate, events: events, locale: Locale(identifier: "en"), announcer: quiet)
        DeliveryCheckLook.change(events: events)
        return [
            Written(.info, "result deliverable=true payOnDelivery=true"),
            Written(.info, "changeTapped")
        ]
    }

    /// Draws a ``ReviewRow`` whose review is identified, titled, written and signed with the app's text, then turns
    /// Helpful on, opens a photo, asks for a video and reports the review through the seams its toggle, its photos and
    /// its button call, and returns what it writes.
    static func driveReviewRow(_ log: Log) -> [Written] {
        let review = ReviewSummary(
            id: appText,
            rating: 4,
            title: Text(verbatim: appText),
            body: Text(verbatim: appText),
            author: Text(verbatim: appText),
            date: Date(timeIntervalSince1970: 1_765_000_000),
            verification: .purchase,
            variant: Text(verbatim: appText),
            photos: [
                GalleryItem(id: appText, image: ImageReference(id: appText)),
                GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(5)))
            ],
            otherHelpfulCount: 3
        )
        _ = Stage(ReviewRow(review, isHelpful: .constant(false)) {}.frame(width: 360).log(log))
        let events = ReviewRowEvents(log: log)
        let isHelpful = HeldValue(false)
        ReviewRowLook.helpful(isHelpful.binding, id: appText, events: events).wrappedValue = true
        ReviewRowLook.open(0, of: review, onPlayVideo: nil, events: events) { _ in }
        ReviewRowLook.open(1, of: review, onPlayVideo: { _ in }, events: events, showPhotos: { _ in })
        ReviewRowLook.report(id: appText, events: events) {}
        return [
            Written(.info, "helpfulToggled review=<redacted> isOn=true"),
            Written(.info, "photoOpened review=<redacted> index=0"),
            Written(.info, "videoTapped review=<redacted> index=1"),
            Written(.info, "reportTapped review=<redacted>")
        ]
    }

    /// Draws offers in the app's text, in a group, with a last day, in use and ended, then shows every offer, opens an
    /// offer's terms, applies one, which fails, and removes one through the seams Show all, View terms, Apply and
    /// Remove call, and returns what they write. A code's copy writes its own, and so does the section of offers that
    /// ended.
    static func drivePromotionList(_ log: Log) -> [Written] {
        let offers = [
            Promotion(
                id: appText,
                title: Text(verbatim: appText),
                code: appText,
                terms: Text(verbatim: appText),
                validUntil: Date(timeIntervalSince1970: 1_798_747_200),
                group: Text(verbatim: appText)
            ),
            Promotion(id: "second", title: Text(verbatim: appText), terms: Text(verbatim: appText), status: .applied),
            Promotion(id: "third", title: Text(verbatim: appText), code: appText, status: .used)
        ]
        _ = Stage(
            PromotionList(
                Text(verbatim: appText),
                promotions: offers,
                collapsedCount: 1,
                endedTitle: Text(verbatim: appText),
                applyTitle: Text(verbatim: appText),
                onApply: { _ in },
                onRemove: { _ in }
            )
            .frame(width: 360)
            .log(log)
        )
        let events = PromotionListEvents(log: log)
        let motion = ResolvedTheme(theme: .solid, settings: .standard).motion
        PromotionListLook.showAll(HeldValue(false).binding, revealing: 1, motion: motion, events: events)
        let opened = HeldValue<Set<Promotion.ID>>([])
        PromotionListLook.openTerms(of: "second", in: offers, opened: opened.binding, motion: motion, events: events)
        var work = PromotionListWork()
        _ = PromotionListLook.start(.apply, of: appText, in: offers, work: &work, events: events)
        work.end(.failed)
        events.applyFailed(index: 0, error: CoverageFailure.declined)
        _ = PromotionListLook.start(.remove, of: "second", in: offers, work: &work, events: events)
        return [
            Written(.info, "expanded revealing=1"),
            Written(.info, "termsOpened index=1"),
            Written(.info, "applyTapped index=0"),
            Written(.error, "applyFailed index=0 error=CoverageFailure.declined"),
            Written(.info, "removed index=1")
        ]
    }

    /// Draws a ``SlotPicker`` titled with the app's text whose chosen window, identified with the app's text, is full,
    /// then shows a day and chooses a window, and a full one, through the seams its chip groups call, and returns
    /// what it writes.
    static func driveSlotPicker(_ log: Log) -> [Written] {
        let start = Date(timeIntervalSince1970: 1_766_000_000)
        let slots = [
            TimeSlot(id: appText, interval: DateInterval(start: start, duration: 3_600), availability: .full),
            TimeSlot(id: "open", interval: DateInterval(start: start.addingTimeInterval(86_400), duration: 3_600))
        ]
        _ = Stage(
            SlotPicker(Text(verbatim: appText), slots: slots, selection: .constant(appText)).frame(width: 360).log(log)
        )
        let events = SlotPickerEvents(log: log)
        let days = SlotPickerLook.days(of: slots, calendar: .current)
        SlotPickerLook.chooseDay(days[1].id, in: days, shown: HeldValue<Date?>(nil).binding, events: events)
        let selection = HeldValue<TimeSlot.ID?>(nil)
        SlotPickerLook.choose("open", in: slots, selection: selection.binding, events: events)
        SlotPickerLook.choose(appText, in: slots, selection: selection.binding, events: events)
        return [
            Written(.warning, "fullChosen index=0"),
            Written(.info, "dayChosen index=1"),
            Written(.info, "slotChosen index=1"),
            Written(.warning, "fullChosen index=0")
        ]
    }

    /// Draws a ``QuestionAnswerRow`` whose question is identified, asked and answered with the app's text, then turns
    /// Helpful on and taps See all, Answer and Report through the seams its toggle and its buttons call, and returns
    /// what it writes.
    static func driveQuestionAnswerRow(_ log: Log) -> [Written] {
        let question = QuestionSummary(
            id: appText,
            question: Text(verbatim: appText),
            topAnswer: Text(verbatim: appText),
            answerCount: 3,
            otherHelpfulCount: 2,
            date: Date(timeIntervalSince1970: 1_765_000_000),
            answeredBy: .purchase
        )
        _ = Stage(
            QuestionAnswerRow(question, isHelpful: .constant(false), onSeeAllAnswers: {}, onAnswer: {}, onReport: {})
                .frame(width: 360)
                .log(log)
        )
        let events = QuestionAnswerRowEvents(log: log)
        QuestionAnswerRowLook.helpful(HeldValue(false).binding, id: appText, events: events).wrappedValue = true
        for action in QuestionAnswerRowLook.Action.allCases {
            QuestionAnswerRowLook.run(action, id: appText, events: events) {}
        }
        return [
            Written(.info, "helpfulToggled question=<redacted> isOn=true"),
            Written(.info, "allAnswersTapped question=<redacted>"),
            Written(.info, "answerTapped question=<redacted>"),
            Written(.info, "reportTapped question=<redacted>")
        ]
    }

    /// Draws an ``InstallmentPlanPicker`` titled with the app's text, with a plan identified with the app's text that
    /// isn't open to this purchase, then chooses a plan through the seam its choice group calls, and returns what it
    /// writes.
    static func driveInstallmentPlanPicker(_ log: Log) -> [Written] {
        let price = Price(amount: 1_000, currencyCode: "INR")
        let plans = [
            InstallmentPlan(id: "open", paymentCount: 3, payment: price, interest: price, total: price),
            InstallmentPlan(
                id: appText,
                paymentCount: 6,
                payment: price,
                interest: price,
                total: price,
                isEligible: false
            )
        ]
        _ = Stage(
            InstallmentPlanPicker(Text(verbatim: appText), plans: plans, selection: .constant(nil))
                .frame(width: 360)
                .log(log)
        )
        let selection = HeldValue<InstallmentPlan.ID?>(nil)
        let events = InstallmentPlanPickerEvents(log: log)
        InstallmentPlanPickerLook.choose("open", in: plans, selection: selection.binding, events: events)
        return [Written(.debug, "ineligibleShown count=1"), Written(.info, "planChosen payments=3")]
    }

    /// Draws a ``StoredBalanceRow`` with the app's text in every line, which can't be used for the app's reason, then
    /// turns it on through the seam its toggle calls, and returns what it writes. Its toggle writes its own taps.
    static func driveStoredBalanceRow(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        _ = Stage(
            StoredBalanceRow(
                words,
                available: words,
                applied: words,
                remainder: words,
                isOn: .constant(false),
                unavailableReason: words
            )
            .frame(width: 360)
            .log(log)
        )
        let isOn = HeldValue(false)
        StoredBalanceRowLook.isOn(isOn.binding, events: StoredBalanceRowEvents(log: log)).wrappedValue = true
        return [Written(.debug, "unavailable"), Written(.info, "toggled isOn=true")]
    }

    /// Draws a ``ListingRow`` with the app's text in every line, then opens its provider and adds it through the
    /// seam its buttons and VoiceOver's actions call, and returns what it writes. Its delivery line writes its own.
    static func driveListingRow(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        _ = Stage(
            ListingRow(
                price: Price(amount: 499, currencyCode: "INR"),
                delivery: DeliveryEstimate(isDeliverable: true, title: words),
                provider: words,
                rating: RatingSummary(average: 4.3, count: 12),
                highlight: Highlight(words),
                addTitle: words,
                index: 3,
                onAdd: {},
                onOpenProvider: {}
            )
            .frame(width: 360)
            .log(log)
        )
        let events = ListingRowEvents(log: log)
        ListingRowLook.run(.openProvider, index: 3, canAdd: true, events: events) { _ in }
        ListingRowLook.run(.add, index: 3, canAdd: true, events: events) { _ in }
        return [Written(.info, "providerOpened index=3"), Written(.info, "addTapped index=3")]
    }

    /// Draws a ``CategoryTile`` titled and badged with the app's text, unavailable, then opens one that's available and
    /// one that isn't through the seam its button calls, and returns what it writes.
    static func driveCategoryTile(_ log: Log) -> [Written] {
        _ = Stage(
            CategoryTile(
                Text(verbatim: appText),
                image: ImageReference(id: appText),
                badge: Text(verbatim: appText),
                isAvailable: false
            ) {}
            .frame(width: 120)
            .log(log)
        )
        let events = CategoryTileEvents(log: log)
        CategoryTileLook.open(isAvailable: true, events: events) {}
        CategoryTileLook.open(isAvailable: false, events: events) {}
        return [Written(.info, "opened isAvailable=true"), Written(.info, "opened isAvailable=false")]
    }

    /// Draws a ``CollectionCard`` named with the app's text, then opens it and shares it through the seams its buttons
    /// call, and returns what it writes.
    static func driveCollectionCard(_ log: Log) -> [Written] {
        let card = CollectionCard(Text(verbatim: appText), count: 3, covers: [], onOpen: {}, onShare: {})
        _ = Stage(card.frame(width: 160).log(log))
        let events = CollectionCardEvents(log: log)
        CollectionCardLook.open(events: events) {}
        CollectionCardLook.share(events: events) {}
        return [Written(.info, "opened"), Written(.info, "shareTapped")]
    }

    /// Draws a ``Shelf`` loading, then with three cards, then failed; runs See all and Try Again through the seams its
    /// buttons call, and a scroll that brings its last card into view through the seam its scroll view calls; and
    /// returns what it writes: what it shows, with a band of how many cards, the failure at warning, each of those,
    /// and, as the drawing goes, that it went. Never its title, a card's words or an item's identifier; its heading
    /// writes its own action.
    static func driveShelf(_ log: Log) -> [Written] {
        let items = (0..<3).map { CoverageItem(id: "\(appText)-\($0)") }
        func shelf(_ phase: ContentPhase) -> some View {
            Shelf(Text(verbatim: appText), items: items, phase: phase, failure: Text(verbatim: appText)) { _ in
                Text(verbatim: appText)
            } onRetry: {} onSeeAll: {}
            .frame(width: 360)
            .log(log)
        }
        let stage = Stage(shelf(.loading))
        stage.show(shelf(.loaded))
        stage.show(shelf(.failed))
        let events = ShelfEvents(log: log)
        ShelfLook.seeAll(events: events) {}
        ShelfLook.retry(events: events) {}
        var scroll = ShelfScroll()
        ShelfLook.lastCard(isShown: false, scroll: &scroll, events: events)
        scroll.step(.interacting)
        ShelfLook.lastCard(isShown: true, scroll: &scroll, events: events)
        return [
            Written(.debug, "appeared shown=loading count=none"),
            Written(.debug, "changed shown=cards count=few"),
            Written(.debug, "changed shown=failed count=none"),
            Written(.warning, "failedShown"),
            Written(.info, "seeAllTapped"),
            Written(.info, "retryTapped"),
            Written(.debug, "scrolledToEnd"),
            Written(.debug, "disappeared")
        ]
    }
}
