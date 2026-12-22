import SwiftUI

/// What a coupon field says, what VoiceOver hears of it, and what its buttons and the app's check do.
enum CouponFieldLook {
    /// The symbol before an applied code and its message, unless the tokens give another.
    static let appliedSymbol = "checkmark.circle.fill"
    /// The symbol before why a code was refused, or that the check failed, unless the tokens give another.
    static let rejectedSymbol = "exclamationmark.circle.fill"

    /// What the line under the field says: the words, whether they're good news, and what VoiceOver hears of it.
    struct Outcome {
        /// The words.
        let words: Text
        /// Whether a code applied, rather than was refused or couldn't be checked.
        let isSuccess: Bool
        /// What VoiceOver hears of the line: its words, or where they're the app's own, the kit's words for the
        /// outcome with the app's message after them.
        var accessibility = ViewAccessibility(element: .combined)

        /// The tone of the line's symbol and words: success for an applied code, else danger.
        var tone: Tone {
            isSuccess ? .success : .danger
        }

        /// How the line's words look: a footnote in the tone's text colour.
        var look: TextLook {
            TextLook(.footnote, coloring: .tone(tone))
        }
    }

    /// Where a field stands for telling its outcome: the app's status, and how many checks have ended.
    struct Moment: Equatable {
        /// The app's status.
        let status: CouponField.Status
        /// How many checks have ended without throwing.
        let finishedChecks: Int
    }

    /// `code` less the spaces and line breaks at either end, as the app's `apply` is given it.
    static func trimmed(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether `status` is a refused code.
    static func isRejected(_ status: CouponField.Status) -> Bool {
        if case .rejected = status { true } else { false }
    }

    /// The line under the field for `status`, or that the check failed (`didFail`), which a refusal outranks; nil for
    /// none. Once the person has edited the code (`isEdited`), a refusal or failure no longer shows.
    static func outcome(status: CouponField.Status, didFail: Bool, isEdited: Bool) -> Outcome? {
        switch status {
        case .applied(let message?):
            Outcome(words: message, isSuccess: true, accessibility: spoken(codeAppliedWords, message: message))
        case .rejected(let reason, let message) where !isEdited:
            Outcome(
                words: message ?? Text(words(for: reason)),
                isSuccess: false,
                accessibility: message.map { spoken(words(for: reason), message: $0) }
                    ?? ViewAccessibility(element: .combined)
            )
        case .applied(nil), .unapplied, .rejected:
            didFail && !isEdited ? Outcome(words: Text(failedWords), isSuccess: false) : nil
        }
    }

    /// What VoiceOver hears of a line that shows the app's `message`: the kit's `words` for the outcome, then the
    /// message.
    static func spoken(_ words: LocalizedStringResource, message: Text) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(.kit(words)), value: .given(message))
    }

    /// Whether the field tells its outcome as it goes from `previous` to `current`: once each check ends, whatever
    /// the status, so a second refusal like the first is told too; and as the app changes the status outside a
    /// check (`isChecking`), where nothing else will.
    static func tells(from previous: Moment, to current: Moment, isChecking: Bool) -> Bool {
        if current.finishedChecks != previous.finishedChecks {
            return true
        }
        return current.status != previous.status && !isChecking
    }

    /// What a tap on Apply, or Return, does: nothing while a check runs or with no code typed; else writes the tap,
    /// and that the check starts, and announces "In progress" in `locale` through `announcer`. Returns whether the
    /// check starts.
    @MainActor
    static func tapApply(
        code: String,
        isChecking: Bool,
        events: CouponFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) -> Bool {
        guard !isChecking, !trimmed(code).isEmpty else { return false }
        events.applyTapped()
        events.status(.checking)
        InProgressAnnouncement.announce(in: locale, through: announcer)
        return true
    }

    /// Runs the app's `apply` with `code`, and whether it failed: where it throws, writes the failure to `events`; a
    /// check the app cancelled is no failure, and writes nothing, however the check reports it
    /// (``AwaitedWork/wasCancelled(_:)``). The field tells the outcome once the check ends, while it's there.
    @MainActor
    static func run(
        _ apply: @MainActor (String) async throws -> Void,
        code: String,
        events: CouponFieldEvents
    ) async -> Bool {
        do {
            try await apply(code)
            return false
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return false }
            events.applyFailed(error)
            return true
        }
    }

    /// Tells that the app's `apply` threw, as the line under the field says it: "Couldn't apply the code", announced
    /// in `locale` through `announcer`.
    @MainActor
    static func tellFailure(locale: Locale, announcer: Announcer) {
        announcer.announce(failedWords, in: locale)
    }

    /// Tells the outcome `status` says: an applied code is written, and a refused one written at warning with its
    /// reason. Where the app gave no message, the kit's words for it are announced in `locale` through `announcer`;
    /// where it gave one, which the kit can't read back, returns true, for VoiceOver to move to the line that shows it.
    @MainActor
    static func tell(
        _ status: CouponField.Status,
        events: CouponFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) -> Bool {
        let words: LocalizedStringResource
        let message: Text?
        switch status {
        case .applied(let applied):
            events.status(.applied)
            words = codeAppliedWords
            message = applied
        case .rejected(let reason, let refused):
            events.rejected(reason)
            words = Self.words(for: reason)
            message = refused
        case .unapplied:
            return false
        }
        guard message == nil else { return true }
        announcer.announce(words, in: locale)
        return false
    }

    /// Writes the tap on Remove to `events`, then removes the code.
    static func remove(events: CouponFieldEvents, remove: () -> Void) {
        events.removeTapped()
        remove()
    }

    /// What VoiceOver hears of the text field: the system's reading, by the app's label or "Coupon code"; Voice
    /// Control answers to it.
    static func fieldAccessibility(label: Text?) -> ViewAccessibility {
        let name = label.map(ViewAccessibility.Words.given) ?? .kit(couponCodeWords)
        return ViewAccessibility(inputLabels: [name])
    }

    /// What VoiceOver hears of an applied code: one element, the field's label, with the code and "Applied" as its
    /// value.
    static func appliedAccessibility(code: String, label: Text?) -> ViewAccessibility {
        let name = label.map(ViewAccessibility.Words.given) ?? .kit(couponCodeWords)
        let value = SpokenList.joined([Text(verbatim: code), Text(KitWords.applied)]) ?? Text(KitWords.applied)
        return ViewAccessibility(element: .ignoringParts, label: .words(name), value: .given(value))
    }

    /// What VoiceOver hears of Apply: its title, as the system reads a button, with "In progress" as its value while
    /// the app checks the code.
    static func applyAccessibility(isChecking: Bool) -> ViewAccessibility {
        ViewAccessibility(value: isChecking ? InProgressAnnouncement.value : nil)
    }
}
