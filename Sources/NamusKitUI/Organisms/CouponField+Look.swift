import SwiftUI

/// What a coupon field makes of the app's status: the refusal its field shows, how an applied code is told and read,
/// and what Remove does.
enum CouponFieldLook {
    /// The check before an applied code; a ``PromotionTile`` shows it for an offer in use, so the two read alike.
    static let appliedSymbol = "checkmark.circle.fill"

    /// The refusal the field shows for `status`, as the app holds it: the app's message, or the kit's words for the
    /// reason; nil while the code isn't refused.
    static func refusal(_ status: CouponField.Status) -> ValidationMessage? {
        guard case .rejected(let rejection, let message) = status else { return nil }
        let kind = reason(for: rejection)
        guard let message else { return ValidationMessage(words(for: rejection), reason: kind) }
        return ValidationMessage(message, reason: kind)
    }

    /// The kind of problem a refusal is, as its field writes it: a code that exists but can't be used now is
    /// unavailable; no such code is another problem. The field's own log keeps the coupon's reason.
    static func reason(for rejection: CouponField.Rejection) -> ValidationMessage.Reason {
        switch rejection {
        case .invalid: .other
        case .expired, .notEligible, .alreadyUsed: .unavailable
        }
    }

    /// Whether `status` is a code applied, which the field for a code gives way to.
    static func isApplied(_ status: CouponField.Status) -> Bool {
        if case .applied = status { true } else { false }
    }

    /// Tells the app's new `status`: an applied code is written, and announced as "Code applied" in `locale` through
    /// `announcer`, or where the app gave its message, which the kit can't read back, returns true, for VoiceOver to
    /// move to the line that shows it; a refused code is written at warning with its reason, and the field for a code
    /// tells it, as it changes and as it replaces an applied code.
    @MainActor
    static func tell(
        _ status: CouponField.Status,
        events: CouponFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) -> Bool {
        switch status {
        case .applied(let message):
            events.applied()
            guard message == nil else { return true }
            announcer.announce(codeAppliedWords, in: locale)
            return false
        case .rejected(let rejection, _):
            events.rejected(rejection)
            return false
        case .unapplied:
            return false
        }
    }

    /// Writes the tap on Remove to `events`, then removes the code.
    static func remove(events: CouponFieldEvents, remove: () -> Void) {
        events.removeTapped()
        remove()
    }

    /// What VoiceOver hears of an applied code: one element, the field's label, with the code and "Applied" as its
    /// value.
    static func appliedAccessibility(code: String, label: Text?) -> ViewAccessibility {
        let name = label.map(ViewAccessibility.Words.given) ?? .kit(couponCodeWords)
        let value = SpokenList.joined([Text(verbatim: code), Text(KitWords.applied)]) ?? Text(KitWords.applied)
        return ViewAccessibility(element: .ignoringParts, label: .words(name), value: .given(value))
    }
}
