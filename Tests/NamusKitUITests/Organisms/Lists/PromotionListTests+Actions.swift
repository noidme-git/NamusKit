import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The app's Apply and Remove, as the offer list tests stand in for them: each notes the offer it's asked about, then
/// waits until the test lets it finish, as it went or with a failure.
@MainActor
final class PromotionWorkGate {
    /// The offers the app was asked to apply, first first.
    private(set) var applied: [Promotion.ID] = []
    /// The offers the app was asked to remove, first first.
    private(set) var removed: [Promotion.ID] = []
    private var waiting: [CheckedContinuation<Void, any Error>] = []

    /// The app's Apply: what a list runs as its `onApply`.
    func apply(_ id: Promotion.ID) async throws {
        applied.append(id)
        try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
        }
    }

    /// The app's Remove: what a list runs as its `onRemove`.
    func remove(_ id: Promotion.ID) async {
        removed.append(id)
        try? await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
        }
    }

    /// Lets every action waiting finish: as it went, or, with `failure`, thrown.
    func finish(failing failure: (any Error)? = nil) {
        let resumed = waiting
        waiting = []
        for continuation in resumed {
            if let failure {
                continuation.resume(throwing: failure)
            } else {
                continuation.resume()
            }
        }
    }
}

/// Why the app, as the offer list tests stand in for it, couldn't apply an offer.
enum PromotionApplyFailure: Error {
    case declined
}

/// The offers an app holds, which a test changes as the app does once an offer's status moves on.
@MainActor
@Observable
final class HeldOffers {
    /// The offers, in the order they show.
    var promotions: [Promotion]
    /// Whether the app shows the list, which it stops doing as the person leaves it.
    var isShown = true

    /// Holds `promotions`.
    init(_ promotions: [Promotion]) {
        self.promotions = promotions
    }
}

/// A list of the offers `offers` holds as they stand, all shown, where `gate` applies and removes them, as wide as a
/// phone.
struct HeldOfferList: View {
    let offers: HeldOffers
    let gate: PromotionWorkGate

    var body: some View {
        Shown(isShown: offers.isShown) {
            PromotionList(
                String("Offers"),
                promotions: offers.promotions,
                collapsedCount: nil,
                onApply: { try await gate.apply($0) },
                onRemove: { await gate.remove($0) }
            )
        }
        .frame(width: 360)
    }
}

/// Apply and Remove: the app's own async work, on one offer at a time, each button waiting while it works, and an
/// Apply that may fail, which says so under the offer until another starts or the app changes the offer.
extension PromotionListTests {
    /// `promotions`, all shown, where `gate` applies and removes them, as wide as a phone.
    static func working(
        _ promotions: [Promotion] = offers,
        through gate: PromotionWorkGate,
        applyTitle: Text? = nil
    ) -> some View {
        PromotionList(
            String("Offers"),
            promotions: promotions,
            collapsedCount: nil,
            applyTitle: applyTitle,
            onApply: { try await gate.apply($0) },
            onRemove: { await gate.remove($0) }
        )
        .frame(width: 360)
    }

    /// The words of the elements in `values` that run an action of their own, such as buttons, in order.
    static func buttons(in values: [ViewAccessibility]) -> [AccessibilityWords] {
        values.filter { $0.activation != nil }.map(AccessibilityWords.init)
    }

    /// Remove's name on the bank card offer, which is in use.
    static let removeBank = "Remove 10% off with select bank cards"

    /// Apply's name on the first order's coupon, which can be used.
    static let applyFirst = "Apply, ₹100 off your first order"

    // MARK: - Apply and Remove (X74)

    @Test("Apply shows on an offer that can be used, and Remove on one in use, where the app does each; else neither")
    func actionShown() {
        let offers = Self.offers + Self.ended
        let both = PromotionListActions(apply: { _ in }, remove: { _ in })
        let applies = PromotionListActions(apply: { _ in }, remove: nil)
        let removes = PromotionListActions(apply: nil, remove: { _ in })
        let neither = PromotionListActions(apply: nil, remove: nil)
        #expect(offers.map { both.action(for: $0) } == [.remove, .apply, nil, nil, nil], "not yet usable, or ended")
        #expect(offers.map { applies.action(for: $0) } == [nil, .apply, nil, nil, nil])
        #expect(offers.map { removes.action(for: $0) } == [.remove, nil, nil, nil, nil])
        #expect(offers.allSatisfy { neither.action(for: $0) == nil })
    }

    /// Apply read by its word alone made a list of offers read "Apply, Apply, Apply" in the Buttons rotor.
    @Test("VoiceOver names Apply and Remove by their word and the offer, after the code; Voice Control, by the word")
    func actionReading() throws {
        let values = AppliedAccessibilityReading.values(in: Self.working(through: PromotionWorkGate()))
        let buttons = Self.buttons(in: values).filter { [Self.applyFirst, Self.removeBank].contains($0.label) }
        #expect(buttons.map(\.label) == [Self.removeBank, Self.applyFirst], "in the offers' order")
        #expect(buttons.map(\.inputLabels) == [[Self.removeBank, "Remove"], ["Apply"]], "the word shown, for Apply")
        #expect(buttons.allSatisfy { $0.value == nil }, "nothing in progress")
        let offers = values.indices.filter { values[$0] == PromotionListLook.offerAccessibility }
        let apply = try #require(values.indices.first { index in
            values[index].activation != nil && AccessibilityWords(values[index]).label == Self.applyFirst
        })
        #expect(offers.count == 3 && apply > offers[1] && apply < offers[2], "under its offer's words, before the next")
        let own = AppliedAccessibilityReading.values(
            in: Self.working(through: PromotionWorkGate(), applyTitle: Text(verbatim: "Clip"))
        )
        let clip = Self.buttons(in: own).first { $0.inputLabels == ["Clip"] }
        #expect(clip?.label == "Clip, ₹100 off your first order", "the app's word, then the offer")
        let plain = AppliedAccessibilityReading.values(
            in: PromotionList(String("Offers"), promotions: Self.offers, collapsedCount: nil).frame(width: 360)
        )
        #expect(!Self.buttons(in: plain).contains { $0.label == Self.applyFirst || $0.label == Self.removeBank })
    }

    @Test("While the app works, Apply's or Remove's value is In progress; activating either runs it, as a tap does")
    func actionAccessibility() {
        let clip = Text(verbatim: "Clip")
        let applying = PromotionListLook.actionAccessibility(
            .apply,
            of: Self.offers[1],
            applyTitle: clip,
            isWorking: true
        )
        #expect(AccessibilityWords(applying).label == "Clip, ₹100 off your first order")
        #expect(AccessibilityWords(applying).value == "In progress")
        #expect(applying.activation == ViewAccessibility.ActionValue(PromotionListAction.apply))
        let removing = PromotionListLook.actionAccessibility(
            .remove,
            of: Self.offers[0],
            applyTitle: clip,
            isWorking: false
        )
        #expect(AccessibilityWords(removing).label == Self.removeBank && AccessibilityWords(removing).value == nil)
        #expect(removing.activation == ViewAccessibility.ActionValue(PromotionListAction.remove))
    }

    /// Apply was something an app couldn't hand the kit: now it's the app's async work, shown while under way.
    @Test("Apply asks the app once, waits with In progress said and announced once, and no other button asks anything")
    func applying() async throws {
        let gate = PromotionWorkGate()
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Self.working(through: gate).log(log.log).environment(\.announcer, Announcer { heard.announce($0) })
        )
        func apply() -> AccessibilityWords? {
            Self.buttons(in: drawn.applied).first { $0.label == Self.applyFirst }
        }
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<20 where gate.applied.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        drawn.redraw()
        #expect(gate.applied == ["save-100"])
        #expect(apply()?.value == "In progress")
        #expect(heard.words == ["In progress"], "announced once")
        try drawn.activate(named: Self.removeBank)
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<5 {
            await Task.yield()
        }
        #expect(gate.removed.isEmpty && gate.applied == ["save-100"], "one offer at a time")
        gate.finish()
        for _ in 0..<20 where apply()?.value != nil {
            await Task.yield()
            drawn.redraw()
        }
        #expect(apply()?.value == nil, "it waits no more once the app is done")
        #expect(heard.words == ["In progress"], "nothing more once it went")
        let own = log.sink.entries.filter { $0.category == PromotionListEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "applyTapped index=1")], "the offer's place")
        #expect(!log.written.contains { entry in
            ["save-100", "FIRST100", "₹100"].contains { entry.message.contains($0) }
        })
    }

    @Test("Remove asks the app once and waits with In progress, then the offer's buttons work again")
    func removing() async throws {
        let gate = PromotionWorkGate()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.working(through: gate).log(log.log))
        func remove() -> AccessibilityWords? {
            Self.buttons(in: drawn.applied).first { $0.label == Self.removeBank }
        }
        try drawn.activate(named: Self.removeBank)
        for _ in 0..<20 where gate.removed.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        drawn.redraw()
        #expect(gate.removed == ["bank"])
        #expect(remove()?.value == "In progress")
        gate.finish()
        for _ in 0..<20 where remove()?.value != nil {
            await Task.yield()
            drawn.redraw()
        }
        #expect(remove()?.value == nil)
        let own = log.sink.entries.filter { $0.category == PromotionListEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "removed index=0")])
    }

    @Test("An Apply that fails is announced once and written at error with its place; Apply can be tried again")
    func applyFails() async throws {
        let gate = PromotionWorkGate()
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Self.working(through: gate).log(log.log).environment(\.announcer, Announcer { heard.announce($0) })
        )
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<20 where gate.applied.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        gate.finish(failing: PromotionApplyFailure.declined)
        for _ in 0..<20 where heard.words.count < 2 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(heard.words == ["In progress", "Couldn't do that. Try again."])
        let own = log.sink.entries.filter { $0.category == PromotionListEvents.category }.map(Written.init)
        #expect(own == [
            Written(.info, "applyTapped index=1"),
            Written(.error, "applyFailed index=1 error=PromotionApplyFailure.declined")
        ])
        drawn.redraw()
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<20 where gate.applied.count < 2 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(gate.applied == ["save-100", "save-100"], "tried again")
        gate.finish()
    }

    @Test("The app works on one offer at a time; a failure stands until another starts")
    func work() {
        var work = PromotionListWork()
        let first = work.start(.apply, of: "save-100", at: 1)
        #expect(first && work.working == "save-100" && work.isWorking)
        #expect(work.pending == PromotionListWork.Pending(id: "save-100", index: 1, action: .apply))
        let second = work.start(.remove, of: "bank", at: 0)
        #expect(!second && work.working == "save-100", "one at a time")
        work.end(.failed)
        #expect(work.working == nil && work.failed == "save-100")
        let another = work.start(.remove, of: "bank", at: 0)
        #expect(another && work.failed == nil, "another starting clears it")
        work.end(.went)
        #expect(work.failed == nil && !work.isWorking)
        _ = work.start(.apply, of: "save-100", at: 1)
        work.end(.cancelled)
        #expect(work.failed == nil && !work.isWorking, "a cancelled wait isn't a failure")
    }

    /// The failure is the only sign on screen that an Apply didn't go through: it has to clear once the app moves on.
    @Test("A failure stands until the app changes that offer or stops giving it; a change to another leaves it")
    func failureCleared() {
        var work = PromotionListWork()
        func fail() {
            _ = work.start(.apply, of: "save-100", at: 1)
            work.end(.failed)
        }
        fail()
        work.promotionsChanged(from: Self.offers, to: Self.offers)
        #expect(work.failed == "save-100", "nothing changed")
        var other = Self.offers
        other[0].detail = Text(verbatim: "Up to ₹2,000 on orders over ₹5,000")
        work.promotionsChanged(from: Self.offers, to: other)
        #expect(work.failed == "save-100", "another offer changed")
        var moved = Self.offers
        moved[1].status = .applied
        work.promotionsChanged(from: Self.offers, to: moved)
        #expect(work.failed == nil, "the app moved the failed offer on")
        fail()
        let gone = Self.offers.filter { $0.id != "save-100" }
        work.promotionsChanged(from: Self.offers, to: gone)
        #expect(work.failed == nil, "the app no longer gives the offer")
        work.promotionsChanged(from: gone, to: Self.offers)
        #expect(work.failed == nil, "back, with nothing failed")
    }

    /// The words under the offer are the one sign on screen that Apply failed; the announcement is VoiceOver's alone.
    @Test("A failed Apply draws its words in the danger tone under the offer, until the app changes that offer")
    func failureDrawn() async throws {
        let gate = PromotionWorkGate()
        let held = HeldOffers(Self.offers)
        let drawn = DrawnAccessibility(
            HeldOfferList(offers: held, gate: gate).environment(\.colorScheme, .light),
            theme: Theme.Family.solid.theme
        )
        let danger = Theme.Family.solid.theme.palette(for: .light).danger.text
        func inDanger() throws -> Int {
            let pixels = try #require(drawn.draw().flatMap(Pixels.init))
            return pixels.count(of: danger, inColumns: 0..<pixels.width)
        }
        #expect(try inDanger() == 0, "nothing failed yet")
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<20 where gate.applied.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        gate.finish(failing: PromotionApplyFailure.declined)
        var settled = 0
        while try inDanger() == 0, settled < 20 {
            await Task.yield()
            settled += 1
        }
        #expect(try inDanger() > 0, "the failure, drawn under the offer")
        held.promotions[0].detail = Text(verbatim: "Up to ₹2,000 on orders over ₹5,000")
        for _ in 0..<3 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(try inDanger() > 0, "another offer's change leaves it")
        held.promotions[1].terms = Text(verbatim: "Valid twice for each account, until 31 December.")
        for _ in 0..<3 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(try inDanger() == 0, "the app changed the offer, so it no longer stands")
    }

    @Test("Apply and Remove write the offer's place as they start; nothing while another works, or for an offer gone")
    func starting() {
        let log = ComponentLog()
        let events = PromotionListEvents(log: log.log)
        var work = PromotionListWork()
        let apply = PromotionListLook.start(.apply, of: "save-100", in: Self.offers, work: &work, events: events)
        let meanwhile = PromotionListLook.start(.remove, of: "bank", in: Self.offers, work: &work, events: events)
        #expect(apply && !meanwhile)
        #expect(work.pending == PromotionListWork.Pending(id: "save-100", index: 1, action: .apply), "its place")
        work.end(.went)
        let gone = PromotionListLook.start(.apply, of: "gone", in: Self.offers, work: &work, events: events)
        let remove = PromotionListLook.start(.remove, of: "bank", in: Self.offers, work: &work, events: events)
        #expect(!gone && remove)
        #expect(log.written == [Written(.info, "applyTapped index=1"), Written(.info, "removed index=0")])
    }

    @Test("The app's Apply goes, or fails, written at error, or is cancelled, which isn't a failure; Remove can't fail")
    func performing() async {
        let log = ComponentLog()
        let events = PromotionListEvents(log: log.log)
        let asked = HeldValue<[Promotion.ID]>([])
        let apply = PromotionListWork.Pending(id: "save-100", index: 1, action: .apply)
        let remove = PromotionListWork.Pending(id: "bank", index: 0, action: .remove)
        let going = PromotionListActions(apply: { asked.value.append($0) }, remove: { asked.value.append($0) })
        #expect(await going.perform(apply, events: events) == .went)
        #expect(await going.perform(remove, events: events) == .went)
        #expect(asked.value == ["save-100", "bank"])
        #expect(log.written.isEmpty, "a start writes, not the work")
        let failing = PromotionListActions(apply: { _ in throw PromotionApplyFailure.declined }, remove: nil)
        #expect(await failing.perform(apply, events: events) == .failed)
        #expect(log.written == [Written(.error, "applyFailed index=1 error=PromotionApplyFailure.declined")])
        let cancelled = PromotionListActions(apply: { _ in throw CancellationError() }, remove: nil)
        #expect(await cancelled.perform(apply, events: events) == .cancelled)
        #expect(log.written.count == 1, "a cancel writes nothing")
    }

    /// A wait in a task of its own outlived the list: the failure was written at error and announced over the screen
    /// the person had gone back to.
    @Test("Leaving the list while the app applies an offer cancels the wait: what the app throws after says nothing")
    func leavingCancels() async throws {
        let gate = PromotionWorkGate()
        let held = HeldOffers(Self.offers)
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            HeldOfferList(offers: held, gate: gate)
                .log(log.log)
                .environment(\.announcer, Announcer { heard.announce($0) })
        )
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<20 where gate.applied.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        #expect(gate.applied == ["save-100"])
        held.isShown = false
        for _ in 0..<5 {
            await Task.yield()
            drawn.redraw()
        }
        gate.finish(failing: PromotionApplyFailure.declined)
        for _ in 0..<20 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(heard.words == ["In progress"], "no failure announced over the screen the person went back to")
        let own = log.sink.entries.filter { $0.category == PromotionListEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "applyTapped index=1")], "nothing written at error")
    }

    @Test(
        "The app's word for Apply, in Hindi, Tamil and Telugu, shows whole at every text size on a narrow phone",
        arguments: ScriptSample.all
    )
    func applyTitleScripts(sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
                PromotionList(String("Offers"), promotions: [Self.offers[1]], applyTitle: title, onApply: { _ in })
            }
        }
    }
}
