import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A delivery check as a person uses it: checks drawn from Check to the estimate and Change, the codes the app's
/// answers are for, and the steps its progress takes.
extension DeliveryCheckTests {
    /// The view told the app's estimate whenever it changed while no check ran, so one the app changed on its own was
    /// announced, and the test of it ran no check at all.
    @Test("Drawn, each check that ends announces the app's estimate, even the same as the last; the app's own don't")
    func announcesEachCheck() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let page = DeliveryPage(postalCode: Self.code, estimate: Self.deliverable)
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
        page.answer = DeliveryCheck.Answer(postalCode: Self.code, estimate: Self.notDeliverable)
        await Self.settle(drawn) { !drawn.applied.contains(FactRowLook.accessibility) }
        #expect(!drawn.applied.contains(FactRowLook.accessibility), "the app's own answer shows, with no facts")
        #expect(page.checked == [Self.code, Self.code])
        #expect(heard.words == ["In progress", "Delivery available", "In progress", "Delivery available"])
        let own = log.sink.entries.filter { $0.category == DeliveryCheckEvents.category }.map(Written.init)
        let result = Written(.info, "result deliverable=true payOnDelivery=true")
        #expect(own.filter { $0.message.hasPrefix("result") } == [result, result], "\(own)")
    }

    /// The checked line showed the code as the app set it last, "Deliver to 110001", over the estimate for 560001; and
    /// the view, guessing an estimate's code from changes in its value, took an old code's answer the app made again
    /// with another value for the new code's.
    @Test("Drawn, a code set after the app's answer brings the field back, even as the app passes that answer anew")
    func staleCode() async {
        let heard = HeardAnnouncements()
        let fee = Price(amount: 40, currencyCode: "INR")
        var paid = Self.deliverable
        paid.fee = fee
        let page = DeliveryPage(
            postalCode: Self.code,
            answer: DeliveryCheck.Answer(postalCode: Self.code, estimate: Self.deliverable),
            estimate: Self.deliverable
        )
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .frame(width: 360)
        )
        #expect(drawn.applied.contains(DeliveryCheckLook.deliverToAccessibility(Self.code)), "the code it's for")
        #expect(drawn.applied.contains(FactRowLook.accessibility), "its estimate")
        page.postalCode = "110001"
        page.answer = DeliveryCheck.Answer(postalCode: Self.code, estimate: paid)
        let check = CheckedFieldLook.actionAccessibility(isChecking: false)
        await Self.settle(drawn) { drawn.applied.contains(check) }
        #expect(drawn.applied.contains(check), "the field is back")
        #expect(!drawn.applied.contains(DeliveryCheckLook.deliverToAccessibility("110001")))
        #expect(!drawn.applied.contains(FactRowLook.accessibility), "the answer is for another code")
        #expect(!drawn.applied.contains(PriceFormat.amountAccessibility(fee)))
        #expect(page.checked.isEmpty)
        #expect(heard.words.isEmpty)
    }

    /// The view took the code an estimate answers from changes in the estimate's value, so a saved address whose kept
    /// estimate equals the last one, as the sample shop's home and work do, was hidden as the old code's behind the
    /// field and Check.
    @Test("Drawn, a saved address's code and the answer kept for it show at once, even one equal to the last")
    func savedAddress() async {
        let heard = HeardAnnouncements()
        let home = "560034", work = "411014"
        #expect(SampleShop.estimate(for: home) == SampleShop.estimate(for: work), "equal by value")
        let page = DeliveryPage(
            postalCode: home,
            answer: DeliveryCheck.Answer(postalCode: home, estimate: SampleShop.estimate(for: home)),
            estimate: Self.deliverable
        )
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .frame(width: 360)
        )
        #expect(drawn.applied.contains(DeliveryCheckLook.deliverToAccessibility(home)), "the first address")
        page.postalCode = work
        page.answer = DeliveryCheck.Answer(postalCode: work, estimate: SampleShop.estimate(for: work))
        let other = DeliveryCheckLook.deliverToAccessibility(work)
        await Self.settle(drawn) { drawn.applied.contains(other) }
        #expect(drawn.applied.contains(other), "the code the answer is for")
        #expect(drawn.applied.contains(FactRowLook.accessibility), "the estimate kept for it")
        #expect(!drawn.applied.contains(CheckedFieldLook.actionAccessibility(isChecking: false)), "no field and Check")
        #expect(page.checked.isEmpty)
        #expect(heard.words.isEmpty)
    }

    /// Change held the field open until a check ended, so a saved address the app switched to after it, with the
    /// answer it kept, was still hidden behind the field and Check; and once the field closed over another code, the
    /// Change outlived it, so going back to the changed code hid its kept answer again.
    @Test(
        "Drawn, a saved address the app switches to after Change shows its answer at once, and so does the code changed"
    )
    func savedAddressAfterChange() async throws {
        let heard = HeardAnnouncements()
        let home = "560034", work = "411014"
        let page = DeliveryPage(
            postalCode: home,
            answer: DeliveryCheck.Answer(postalCode: home, estimate: SampleShop.estimate(for: home)),
            estimate: Self.deliverable
        )
        let drawn = DrawnAccessibility(
            DeliveryPageView(page: page)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .frame(width: 360)
        )
        let check = CheckedFieldLook.actionAccessibility(isChecking: false)
        try drawn.activate { $0 == DeliveryCheckLook.changeAccessibility }
        await Self.settle(drawn) { drawn.applied.contains(check) }
        try #require(drawn.applied.contains(check), "Change brings the field back")
        #expect(!drawn.applied.contains(FactRowLook.accessibility), "and hides the estimate it changes")
        page.answer = DeliveryCheck.Answer(postalCode: home, estimate: SampleShop.estimate(for: home))
        drawn.redraw()
        #expect(drawn.applied.contains(check), "the code being changed stays open, whatever the app passes for it")
        page.postalCode = work
        page.answer = DeliveryCheck.Answer(postalCode: work, estimate: SampleShop.estimate(for: work))
        let other = DeliveryCheckLook.deliverToAccessibility(work)
        await Self.settle(drawn) { drawn.applied.contains(other) }
        #expect(drawn.applied.contains(other), "the saved address's code")
        #expect(drawn.applied.contains(FactRowLook.accessibility), "the answer kept for it")
        #expect(!drawn.applied.contains(check), "no field and Check")
        // Back to the code Change was tapped on, with its kept answer: the Change ended as the field closed.
        page.postalCode = home
        page.answer = DeliveryCheck.Answer(postalCode: home, estimate: SampleShop.estimate(for: home))
        let back = DeliveryCheckLook.deliverToAccessibility(home)
        await Self.settle(drawn) { drawn.applied.contains(back) }
        #expect(drawn.applied.contains(back), "the first code again, with its kept answer")
        #expect(drawn.applied.contains(FactRowLook.accessibility), "and its estimate")
        #expect(!drawn.applied.contains(check), "no field and Check")
        #expect(page.checked.isEmpty)
        #expect(heard.words.isEmpty)
    }

    /// The check flow moved onto the checked field: its rule's words and its failure words must stay its own.
    @Test("Drawn, a code the app's rule refuses says why with no check; a check that throws says so in its own words")
    func refusedAndFailed() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let page = DeliveryPage(postalCode: "56", estimate: Self.deliverable)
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

    @Test("A check that finishes closes the field and counts; one that stops only stops; a field closing ends a Change")
    func ends() {
        var progress = DeliveryCheckProgress()
        progress.began()
        #expect(progress.isChecking)
        progress.stopped()
        #expect(!progress.isChecking)
        #expect(progress.finishedChecks == 0)
        progress.change(Self.code)
        progress.began()
        progress.finished()
        #expect(!progress.isChecking)
        #expect(progress.changing == nil)
        #expect(progress.finishedChecks == 1)
        progress.change(Self.code)
        progress.closed()
        #expect(progress.changing == nil, "the field closed over another code's answer: the Change is over")
        #expect(progress.finishedChecks == 1, "no check ended")
    }

    @Test("The app's answer shows for the code it's for, trimmed; the field shows without one, checking or changing")
    func answers() {
        let answer = DeliveryCheck.Answer(postalCode: " \(Self.code) ", estimate: Self.deliverable)
        #expect(DeliveryCheckLook.estimate(of: answer, for: Self.code) == Self.deliverable)
        #expect(DeliveryCheckLook.estimate(of: answer, for: "110001") == nil, "another code")
        #expect(DeliveryCheckLook.estimate(of: nil, for: Self.code) == nil)
        var progress = DeliveryCheckProgress()
        #expect(progress.showsEntry(for: Self.code, isAnswered: false))
        #expect(!progress.showsEntry(for: Self.code, isAnswered: true))
        #expect(progress.showsEstimate(for: Self.code))
        progress.change(Self.code)
        #expect(progress.showsEntry(for: Self.code, isAnswered: true), "the code being changed")
        #expect(!progress.showsEstimate(for: Self.code))
        #expect(!progress.showsEntry(for: "110001", isAnswered: true), "an answer for another code the app sets")
        #expect(progress.showsEstimate(for: "110001"))
        progress.began()
        #expect(progress.showsEntry(for: "110001", isAnswered: true), "a check runs")
        progress.finished()
        #expect(!progress.showsEntry(for: Self.code, isAnswered: true))
        #expect(progress.showsEstimate(for: Self.code))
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

/// An app's page around a delivery check, as its model holds it: the code, the answer its check passes, and the codes
/// it checked.
@Observable
private final class DeliveryPage {
    /// The code typed, or set by the app.
    var postalCode: String
    /// The app's answer for a code; nil before one.
    var answer: DeliveryCheck.Answer?
    /// Whether its check throws, as a network failing would.
    var fails = false
    /// The codes checked, in order.
    private(set) var checked: [String] = []
    /// The estimate each check gives.
    private let estimate: DeliveryEstimate

    /// A page showing `postalCode` and `answer`, whose check gives `estimate` for the code it checks.
    init(postalCode: String, answer: DeliveryCheck.Answer? = nil, estimate: DeliveryEstimate) {
        self.postalCode = postalCode
        self.answer = answer
        self.estimate = estimate
    }

    /// Checks `code`, as an app's model does: the answer becomes the estimate for `code`, unless the check fails.
    func check(_ code: String) throws {
        checked.append(code)
        if fails {
            throw DeliveryCheckTests.Offline()
        }
        answer = DeliveryCheck.Answer(postalCode: code, estimate: estimate)
    }
}

/// The page drawn: its delivery check, over the page's code and answer.
private struct DeliveryPageView: View {
    let page: DeliveryPage
    var isValid: (String) -> Bool = { _ in true }

    var body: some View {
        DeliveryCheck(
            postalCode: Binding(get: { page.postalCode }, set: { page.postalCode = $0 }),
            answer: page.answer,
            isValid: isValid
        ) { code in
            try page.check(code)
        }
    }
}
