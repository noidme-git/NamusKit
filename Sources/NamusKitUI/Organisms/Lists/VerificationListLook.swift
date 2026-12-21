import NamusKitCore
import SwiftUI

/// How a list of checks says where each stands, what a row that acts offers, and what a tap on it does.
enum VerificationListLook {
    /// What activating a row that acts asks of it.
    enum Action: Hashable, Sendable {
        /// Start the check, or try it again, as a tap on the row does.
        case verify
    }

    /// How many of a list's checks are verified, out of how many.
    struct Counts: Hashable, Sendable {
        /// The checks that passed.
        let verified: Int
        /// Every check in the list.
        let total: Int
    }

    /// How many of `items` are verified, out of how many.
    static func counts(_ items: [VerificationList.Item]) -> Counts {
        Counts(verified: items.count(where: { $0.status == .verified }), total: items.count)
    }

    /// The words that say where a check stands, which the row shows and VoiceOver reads.
    static func statusWords(_ status: VerificationList.Status) -> LocalizedStringResource {
        switch status {
        case .verified:
            LocalizedStringResource(
                "verification-status.verified",
                defaultValue: "Verified",
                bundle: #bundle,
                comment: "Beside a check in a list of a person's own checks, such as their phone number: it passed."
            )
        case .pending:
            LocalizedStringResource(
                "verification-status.pending",
                defaultValue: "In review",
                bundle: #bundle,
                comment: """
                    Beside a check in a list of a person's own checks, such as their ID: it was started and is waiting \
                    to be reviewed.
                    """
            )
        case .notStarted:
            LocalizedStringResource(
                "verification-status.not-started",
                defaultValue: "Not verified",
                bundle: #bundle,
                comment: """
                    Beside a check in a list of a person's own checks, such as their email address: they haven't \
                    started it yet.
                    """
            )
        case .failed:
            LocalizedStringResource(
                "verification-status.failed",
                defaultValue: "Couldn't verify",
                bundle: #bundle,
                comment: """
                    Beside a check in a list of a person's own checks, such as their photos: it didn't pass, and they \
                    can try again.
                    """
            )
        }
    }

    /// The symbol beside the words: a check mark for verified, a clock for in review, a dashed circle for not started,
    /// and an exclamation mark for failed, so each status has a shape as well as a colour.
    static func statusSymbol(_ status: VerificationList.Status) -> String {
        switch status {
        case .verified: "checkmark.circle.fill"
        case .pending: "clock"
        case .notStarted: "circle.dashed"
        case .failed: "exclamationmark.circle.fill"
        }
    }

    /// The tone where a check stands is drawn in: success once verified, danger once failed, and the caption's quieter
    /// colour while it waits or hasn't started.
    static func statusTone(_ status: VerificationList.Status) -> Tone? {
        switch status {
        case .verified: .success
        case .failed: .danger
        case .pending, .notStarted: nil
        }
    }

    /// The colour of the kind's symbol at the row's leading edge: the accent once verified, as a verification badge
    /// draws it, and the neutral colour of a row's symbol before.
    static func symbolColoring(_ status: VerificationList.Status) -> Icon.Coloring {
        status == .verified ? .accent : .neutral
    }

    /// The action a row offers, which makes it a button: Verify for a check not started, Try Again for one that
    /// failed; nil for a check verified or in review, which has nothing to do.
    static func actionWords(_ status: VerificationList.Status) -> LocalizedStringResource? {
        switch status {
        case .notStarted: verifyWords
        case .failed: KitWords.tryAgain
        case .verified, .pending: nil
        }
    }

    /// The words of a row that starts a check.
    static let verifyWords = LocalizedStringResource(
        "Verify",
        bundle: #bundle,
        comment: """
            At the end of a row in a list of a person's own checks, such as their phone number, that they haven't \
            started: a tap starts the check.
            """
    )

    /// How the action's words look: a text button's, in the control-label look at the subheadline size, in the
    /// accent's text colour, since the whole row is the button.
    static let actionLook = TextLook(.label, textStyle: .subheadline, coloring: .tone(.accent))

    /// What VoiceOver hears of where a check stands: its words, with the symbol skipped, since it says the same.
    static func statusAccessibility(_ status: VerificationList.Status) -> ViewAccessibility {
        .reading(.kit(statusWords(status)))
    }

    /// What a row that acts adds to the button VoiceOver reads from its parts: activating it starts the check, as a
    /// tap does; Voice Control answers to the check's name first, which it shows over the row, then to the action's
    /// words, such as "Verify".
    static func actionAccessibility(title: Text, action: LocalizedStringResource) -> ViewAccessibility {
        ViewAccessibility(
            activation: ViewAccessibility.ActionValue(Action.verify),
            inputLabels: [.given(title), .kit(action)]
        )
    }

    /// What a tap on a row that acts does: writes it, with the kind, then runs the app's `onVerify` with it.
    static func verify(
        _ kind: VerificationKind,
        events: VerificationListEvents,
        onVerify: (VerificationKind) -> Void
    ) {
        events.verifyTapped(kind)
        onVerify(kind)
    }
}

/// What a list of checks writes to the log, under "ui.verification-list": how many are verified as it appears and as
/// that changes, and each tap to verify, with the kind. Never the app's words.
struct VerificationListEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.verification-list"

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The list appeared, with `counts` of its checks verified.
    func appeared(_ counts: VerificationListLook.Counts) {
        shown(counts)
    }

    /// How many of its checks are verified, or how many there are, changed to `counts`.
    func changed(_ counts: VerificationListLook.Counts) {
        shown(counts)
    }

    /// The list went; nothing to write, since what it showed was written as it appeared.
    func disappeared() {}

    /// Writes how many checks are verified, out of how many.
    private func shown(_ counts: VerificationListLook.Counts) {
        log.debug("shown verified=\(counts.verified) total=\(counts.total)")
    }

    /// A person tapped Verify or Try Again on the check of `kind`: the kit's name of its own kinds, and only the
    /// redacted identifier of the app's, which the app chose.
    func verifyTapped(_ kind: VerificationKind) {
        if case .custom(let id, _, _) = kind {
            log.info("verifyTapped kind=custom id=\(redacted: id)")
        } else {
            log.info("verifyTapped kind=\(public: kind.id)")
        }
    }
}
