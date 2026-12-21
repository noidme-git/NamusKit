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

/// Which offer the app works on, and which failed: one at a time, so offers that change each other, as two coupons
/// can, never cross.
struct PromotionListWork: Hashable {
    /// The offer the app works on; nil while it works on none.
    private(set) var working: Promotion.ID?
    /// The offer whose last action failed: until another starts, or the offer changes.
    private(set) var failed: Promotion.ID?

    /// Whether the app works on an offer.
    var isWorking: Bool {
        working != nil
    }

    /// Starts work on the offer `id` where the app works on none, and whether it did: while it works on one, nothing
    /// changes.
    mutating func start(_ id: Promotion.ID) -> Bool {
        guard working == nil else { return false }
        working = id
        failed = nil
        return true
    }

    /// The work on the offer `id` ended: it went through, or it failed.
    mutating func end(_ id: Promotion.ID, went: Bool) {
        working = nil
        failed = went ? nil : id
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

    /// Performs `action` on the offer `id`, at `index` among the list's, through the app, and whether it went: an
    /// Apply that throws didn't, and is written to `events` at error with its place and the error, unless the app
    /// cancelled it, which isn't a failure and says nothing. Remove can't fail.
    @MainActor
    func perform(
        _ action: PromotionListAction,
        of id: Promotion.ID,
        index: Int,
        events: PromotionListEvents
    ) async -> Bool {
        switch action {
        case .apply:
            do {
                try await apply?(id)
                return true
            } catch {
                guard !AwaitedWork.wasCancelled(error) else { return true }
                events.applyFailed(index: index, error: error)
                return false
            }
        case .remove:
            await remove?(id)
            return true
        }
    }
}

extension PromotionListLook {
    /// What VoiceOver hears of `promotion`'s `action`: Apply by its words, `applyTitle`, and Remove named by the offer,
    /// such as "Remove 10% off with select bank cards", each a button Voice Control also answers to by its word, with
    /// "In progress" as its value while the app works on it (`isWorking`). Activating it runs the action, as a tap
    /// does.
    static func actionAccessibility(
        _ action: PromotionListAction,
        of promotion: Promotion,
        applyTitle: Text,
        isWorking: Bool
    ) -> ViewAccessibility {
        let name = switch action {
        case .apply: applyTitle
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
        guard let index = promotions.firstIndex(where: { $0.id == id }), work.start(id) else { return false }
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
