import NamusKitCore
import SwiftUI

/// What an offer in a list does where the app applies offers and removes them: Apply on one that can be used, and
/// Remove on one in use, each the app's async work, one at a time, which may fail.
enum PromotionListAction: Hashable, Sendable {
    /// Apply the offer to the order.
    case apply
    /// Take the offer, in use, off the order.
    case remove
}

/// How the app's work on an offer ended: it went through, it failed, or it was cancelled, as when the list went away
/// while it waited, which isn't a failure and tells no one.
enum PromotionListOutcome: Hashable, Sendable {
    /// The app did it.
    case went
    /// The app couldn't apply the offer.
    case failed
    /// The wait was cancelled.
    case cancelled
}

/// Which offer the app works on, and which failed: one at a time, so offers that change each other, as two coupons
/// can, never cross.
struct PromotionListWork: Hashable {
    /// The work the app is asked to do on one offer: which offer, at which place among the list's, what to do, and
    /// which start it is, so trying an offer again is new work, never the same as the last.
    struct Pending: Hashable {
        /// The offer.
        let id: Promotion.ID
        /// Its place among the list's offers, which the log writes.
        let index: Int
        /// What the app does to it.
        let action: PromotionListAction
        /// Which start it is, counted from 1.
        let number: Int
    }

    /// The work the app is doing; nil while it works on none. The list awaits it in a task of its own, which a new
    /// piece of work starts, so leaving the list cancels the wait.
    private(set) var pending: Pending?
    /// How many pieces of work have started.
    private var starts = 0
    /// The offer whose last action failed: until another starts, or the offer changes.
    private(set) var failed: Promotion.ID?

    /// The offer the app works on; nil while it works on none.
    var working: Promotion.ID? {
        pending?.id
    }

    /// Whether the app works on an offer.
    var isWorking: Bool {
        pending != nil
    }

    /// Starts `action` on the offer `id`, at `index` among the list's, where the app works on none, and whether it
    /// did: while it works on one, nothing changes.
    mutating func start(_ action: PromotionListAction, of id: Promotion.ID, at index: Int) -> Bool {
        guard pending == nil else { return false }
        starts += 1
        pending = Pending(id: id, index: index, action: action, number: starts)
        failed = nil
        return true
    }

    /// The work ended with `outcome`: only a failure stands, on the offer the app worked on.
    mutating func end(_ outcome: PromotionListOutcome) {
        failed = outcome == .failed ? working : nil
        pending = nil
    }

    /// The app's offers went from `old` to `new`: a failure of an offer the app changed, as its status moved on, or no
    /// longer gives, no longer stands; a change to another offer leaves it.
    mutating func promotionsChanged(from old: [Promotion], to new: [Promotion]) {
        guard let failed, old.first(where: { $0.id == failed }) != new.first(where: { $0.id == failed }) else { return }
        self.failed = nil
    }
}

/// What the app does to its offers, as a list of them runs it: how it applies one, which may fail, and how it removes
/// one in use; nil for what it doesn't do, whose button never shows.
struct PromotionListActions {
    /// How the app applies the offer with an identifier; it throws to say it couldn't.
    let apply: (@MainActor (Promotion.ID) async throws -> Void)?
    /// How the app takes the offer with an identifier, in use, off the order.
    let remove: (@MainActor (Promotion.ID) async -> Void)?

    /// What `promotion` offers: Apply where it can be used and the app applies offers, Remove where it's in use and the
    /// app removes them, and nothing otherwise, as for one that can't be used yet or that ended.
    func action(for promotion: Promotion) -> PromotionListAction? {
        switch promotion.status {
        case .applicable: apply == nil ? nil : .apply
        case .applied: remove == nil ? nil : .remove
        case .ineligible, .used, .expired: nil
        }
    }

    /// Performs `pending` through the app, in the task that awaits it, and how it ended: an Apply that throws failed,
    /// and is written to `events` at error with its place and the error, unless the wait was cancelled, as when the
    /// list went away, however the app reports it (``AwaitedWork/wasCancelled(_:)``), which says nothing. Remove can't
    /// fail.
    @MainActor
    func perform(_ pending: PromotionListWork.Pending, events: PromotionListEvents) async -> PromotionListOutcome {
        switch pending.action {
        case .apply:
            do {
                try await apply?(pending.id)
                return .went
            } catch {
                guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
                events.applyFailed(index: pending.index, error: error)
                return .failed
            }
        case .remove:
            await remove?(pending.id)
            return .went
        }
    }
}

extension PromotionListLook {
    /// What VoiceOver hears of `promotion`'s `action`: each a button named by its word, then the offer, so a list of
    /// several reads apart, Apply by `applyTitle`, such as "Apply, ₹100 off your first order", and Remove as "Remove
    /// 10% off with select bank cards". Voice Control also answers to the word shown alone. Its value is "In progress"
    /// while the app works on it (`isWorking`). Activating it runs the action, as a tap does.
    static func actionAccessibility(
        _ action: PromotionListAction,
        of promotion: Promotion,
        applyTitle: Text,
        isWorking: Bool
    ) -> ViewAccessibility {
        let name = switch action {
        case .apply: SpokenList.joined([applyTitle, promotion.title]) ?? applyTitle
        case .remove: KitWords.remove(promotion.title)
        }
        let word: ViewAccessibility.Words = switch action {
        case .apply: .given(applyTitle)
        case .remove: .kit(KitWords.removeOffer)
        }
        return ViewAccessibility(
            label: .words(.given(name)),
            value: isWorking ? InProgressAnnouncement.value : nil,
            activation: ViewAccessibility.ActionValue(action),
            inputLabels: action == .apply ? [.given(applyTitle)] : [.given(name), word]
        )
    }

    /// Whether `action` on the offer `id` starts, as the app works on no other: written to `events` with the offer's
    /// place among `promotions`; nothing for an offer the list no longer holds.
    static func start(
        _ action: PromotionListAction,
        of id: Promotion.ID,
        in promotions: [Promotion],
        work: inout PromotionListWork,
        events: PromotionListEvents
    ) -> Bool {
        guard let index = promotions.firstIndex(where: { $0.id == id }), work.start(action, of: id, at: index) else {
            return false
        }
        switch action {
        case .apply: events.applyTapped(index: index)
        case .remove: events.removed(index: index)
        }
        return true
    }
}

/// An offer's Apply or Remove, in the text style: its word, or the app's for Apply, which waits, with a spinner in its
/// word's place, while the app works on it, and waits as well while the app works on another offer.
struct PromotionActionButton: View {
    /// What the button does.
    let action: PromotionListAction
    /// The offer it acts on.
    let promotion: Promotion
    /// Apply's words: the kit's "Apply" or the app's.
    let applyTitle: Text
    /// Whether the app works on this offer.
    let isWorking: Bool
    /// Whether the app works on any offer, this one or another.
    let isBusy: Bool
    /// What a tap, or VoiceOver's activation, does.
    let run: (PromotionListAction) -> Void

    var body: some View {
        let title = switch action {
        case .apply: applyTitle
        case .remove: Text(KitWords.removeOffer)
        }
        Button {
            run(action)
        } label: {
            WorkingLabel(title: title, isWorking: isWorking)
        }
        .buttonStyle(TextButtonStyle())
        .disabled(isBusy)
        .viewAccessibility(
            PromotionListLook.actionAccessibility(
                action,
                of: promotion,
                applyTitle: applyTitle,
                isWorking: isWorking
            )
        ) { (chosen: PromotionListAction) in
            run(chosen)
        }
    }
}
