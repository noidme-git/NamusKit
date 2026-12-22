import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A delivery check as a person uses it: checks drawn from Check to the estimate and Change, the codes they answer,
/// and the steps its progress takes.
extension DeliveryCheckTests {
    /// The view told the app's estimate whenever it changed while no check ran, so one the app changed on its own was
    /// announced, and the test of it ran no check at all.
    @Test("Drawn, each check that ends announces the app's estimate, even the same as the last; the app's own don't")
    func announcesEachCheck() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let page = DeliveryPage(postalCode: Self.code, answer: Self.deliverable)
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .frame(width: 360)
                .log(log.log)
        )
        let check = CheckedFieldLook.actionAccessibility(isChecking: false)
        let checked = DeliveryCheckLook.deliverToAccessibility(Self.code)
        try drawn.activate { $0 == check }
        await Self.settle(drawn) { drawn.applied.contains(checked) }
        try #require(drawn.applied.contains(checked), "the first check ended")
        try drawn.activate { $0 == DeliveryCheckLook.changeAccessibility }
        await Self.settle(drawn) { !drawn.applied.contains(checked) }
        try #require(!drawn.applied.contains(checked), "Change brings the field back")
        try drawn.activate { $0 == check }
        await Self.settle(drawn) { drawn.applied.contains(checked) }
        try #require(drawn.applied.contains(checked), "the second check ended")
        page.estimate = Self.notDeliverable
        await Self.settle(drawn) { !drawn.applied.contains(FactRowLook.accessibility) }
        #expect(!drawn.applied.contains(FactRowLook.accessibility), "the app's own estimate shows, with no facts")
        #expect(page.checked == [Self.code, Self.code])
        #expect(heard.words == ["In progress", "Delivery available", "In progress", "Delivery available"])
        let own = log.sink.entries.filter { $0.category == DeliveryCheckEvents.category }.map(Written.init)
        let result = Written(.info, "result deliverable=true payOnDelivery=true")
        #expect(own.filter { $0.message.hasPrefix("result") } == [result, result], "\(own)")
    }

    /// The checked line showed the code as the app set it last, "Deliver to 110001", over the estimate for 560001.
    @Test("Drawn, an estimate the app passes shows unannounced; a code set after it brings the field back in its place")
    func staleCode() async {
        let heard = HeardAnnouncements()
        let fee = Price(amount: 40, currencyCode: "INR")
        var paid = Self.deliverable
        paid.fee = fee
        let page = DeliveryPage(postalCode: Self.code, estimate: paid, answer: paid)
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .frame(width: 360)
        )
        #expect(drawn.applied.contains(DeliveryCheckLook.deliverToAccessibility(Self.code)), "the code it answers")
        #expect(drawn.applied.contains(PriceFormat.amountAccessibility(fee)))
        page.postalCode = "110001"
        let check = CheckedFieldLook.actionAccessibility(isChecking: false)
        await Self.settle(drawn) { drawn.applied.contains(check) }
        #expect(drawn.applied.contains(check), "the field is back")
        #expect(!drawn.applied.contains(DeliveryCheckLook.deliverToAccessibility("110001")))
        #expect(!drawn.applied.contains(PriceFormat.amountAccessibility(fee)), "the estimate answers another code")
        #expect(heard.words.isEmpty)
    }

    /// The view took the code an estimate answers only as the first estimate showed, so an app that switched to a saved
    /// address, its code and the estimate it kept for it in one update, had the new estimate hidden as the old code's.
    @Test("Drawn, a code and an estimate the app passes together show together, unannounced, with no check")
    func savedAddress() async {
        let heard = HeardAnnouncements()
        let fee = Price(amount: 40, currencyCode: "INR")
        var paid = Self.deliverable
        paid.fee = fee
        let page = DeliveryPage(postalCode: Self.code, estimate: Self.deliverable, answer: Self.deliverable)
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .frame(width: 360)
        )
        #expect(drawn.applied.contains(DeliveryCheckLook.deliverToAccessibility(Self.code)), "the first address")
        page.postalCode = "110001"
        page.estimate = paid
        let other = DeliveryCheckLook.deliverToAccessibility("110001")
        await Self.settle(drawn) { drawn.applied.contains(other) }
        #expect(drawn.applied.contains(other), "the code the estimate came with")
        #expect(drawn.applied.contains(PriceFormat.amountAccessibility(fee)), "the estimate kept for it")
        #expect(!drawn.applied.contains(CheckedFieldLook.actionAccessibility(isChecking: false)), "no field and Check")
        #expect(page.checked.isEmpty)
        #expect(heard.words.isEmpty)
    }

    /// The check flow moved onto the checked field: its rule's words and its failure words must stay its own.
    @Test("Drawn, a code the app's rule refuses says why with no check; a check that throws says so in its own words")
    func refusedAndFailed() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let page = DeliveryPage(postalCode: "56", answer: Self.deliverable)
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page, isValid: Self.sixDigits)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .frame(width: 360)
                .log(log.log)
        )
        let check = CheckedFieldLook.actionAccessibility(isChecking: false)
        let invalid = ViewAccessibility.reading(.given(Text(DeliveryCheckLook.invalidWords)))
        try drawn.activate { $0 == check }
        await Self.settle(drawn) { drawn.applied.contains(invalid) }
        #expect(drawn.applied.contains(invalid), "the rule's words, under the field")
        #expect(page.checked.isEmpty, "no check for a code the rule refuses")
        page.postalCode = Self.code
        page.fails = true
        await Self.settle(drawn) { !drawn.applied.contains(invalid) }
        let failed = ViewAccessibility.reading(.kit(DeliveryCheckLook.failedWords))
        try drawn.activate { $0 == check }
        await Self.settle(drawn) { drawn.applied.contains(failed) }
        #expect(drawn.applied.contains(failed), "its own words for a check that threw")
        #expect(page.checked == [Self.code])
        #expect(heard.words == ["Enter a valid postal code", "In progress", "Couldn't check delivery. Try again."])
        let field = log.sink.entries.filter { $0.category == CheckedFieldEvents.category }.map(Written.init)
        #expect(field.map(\.level) == [.info, .warning, .info, .error], "\(field)")
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(Self.code) })
    }

    @Test("A check that finishes answers its code and counts; one that stops, thrown or cancelled, only stops")
    func ends() {
        var progress = DeliveryCheckProgress()
        progress.began(Self.code)
        #expect(progress.checking == Self.code)
        progress.stopped()
        #expect(progress.checking == nil)
        #expect(progress.finishedChecks == 0)
        #expect(progress.answered == nil)
        progress.change()
        progress.began(Self.code)
        progress.finished(Self.code)
        #expect(progress.checking == nil)
        #expect(!progress.isEditing)
        #expect(progress.finishedChecks == 1)
        #expect(progress.answered == Self.code)
    }

    @Test("An estimate answers the code it came with: another shows the field and Check in its place")
    func answers() {
        var progress = DeliveryCheckProgress()
        #expect(progress.showsEntry(hasEstimate: false, code: Self.code))
        #expect(!progress.showsEntry(hasEstimate: true, code: Self.code), "the code it answers isn't known")
        progress.estimateShown(for: Self.code)
        #expect(!progress.showsEntry(hasEstimate: true, code: Self.code))
        #expect(progress.showsEstimate(code: Self.code))
        #expect(progress.showsEntry(hasEstimate: true, code: "110001"))
        #expect(!progress.showsEstimate(code: "110001"))
        progress.began("110001")
        progress.estimateShown(for: "110001")
        #expect(progress.answered == Self.code, "an estimate shown while a check runs answers it as it ends")
        progress.finished("110001")
        #expect(!progress.showsEntry(hasEstimate: true, code: "110001"))
        #expect(progress.showsEstimate(code: "110001"))
    }

    /// Draws `drawn` again until `isDone`, each time after letting the main actor run what the last change scheduled,
    /// such as the view's task or the update a change of state asks for, as a screen's next updates would: at most 20
    /// turns, so a change that never shows fails the test rather than holding it.
    private static func settle(_ drawn: DrawnAccessibility, until isDone: () -> Bool) async {
        for _ in 0..<20 where !isDone() {
            await Task.yield()
            drawn.redraw()
        }
    }
}

/// An app's page around a delivery check, as its model holds it: the code, the estimate its check sets, and the codes
/// it checked.
@Observable
private final class DeliveryPage {
    /// The code typed, or set by the app.
    var postalCode: String
    /// The app's estimate for the code; nil before one.
    var estimate: DeliveryEstimate?
    /// Whether its check throws, as a network failing would.
    var fails = false
    /// The codes checked, in order.
    private(set) var checked: [String] = []
    /// What each check answers.
    private let answer: DeliveryEstimate

    /// A page showing `postalCode` and `estimate`, whose check answers `answer`.
    init(postalCode: String, estimate: DeliveryEstimate? = nil, answer: DeliveryEstimate) {
        self.postalCode = postalCode
        self.estimate = estimate
        self.answer = answer
    }

    /// Checks `code`, as an app's model does: the estimate becomes the answer, unless the check fails.
    func check(_ code: String) throws {
        checked.append(code)
        if fails {
            throw DeliveryCheckTests.Offline()
        }
        estimate = answer
    }
}

/// The page drawn: its delivery check, over the page's code and estimate.
private struct DeliveryPageView: View {
    let page: DeliveryPage
    var isValid: (String) -> Bool = { _ in true }

    var body: some View {
        DeliveryCheck(
            postalCode: Binding(get: { page.postalCode }, set: { page.postalCode = $0 }),
            estimate: page.estimate,
            isValid: isValid
        ) { code in
            try page.check(code)
        }
    }
}
