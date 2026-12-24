import NamusKitUI
import SwiftUI

/// The states deleting the account is shown in, step by step: the form with nothing chosen; a reason chosen and a few
/// words typed; words over the limit; the deletion waiting for the server; done; and failed.
enum DeleteAccountState: PageState {
    case reason
    case reasonGiven
    case detailsTooLong
    case deleting
    case deleted
    case failed

    static let gallery = DeleteAccountState.reason
}

/// The fields people type in on the deletion's form.
enum DeletionField: Hashable, CaseIterable {
    case details

    /// The field's name as people see it: its label.
    var title: String {
        switch self {
        case .details: "Anything else?"
        }
    }
}

/// Deleting the person's account, step by step: why they're leaving, which nobody has to say, and anything else they'd
/// like to say, within a limit; then the deletion, pending until the server says it's done and never shown as done
/// before, and tried again where it failed. A value the page keeps; every change goes through it.
struct AccountDeletion: Equatable {
    /// Where the deletion stands.
    enum Step: Equatable {
        /// The form, before the person confirms.
        case form
        /// Confirmed, and waiting for the server.
        case deleting
        /// The server deleted the account.
        case deleted
        /// The server couldn't, and nothing was deleted.
        case failed
    }

    /// One of the reasons for leaving the form offers.
    struct Reason: Identifiable, Equatable {
        /// The reason's identifier.
        let id: String
        /// The reason in the app's words.
        let title: String
    }

    /// The reasons the form offers, the last for anything else.
    static let reasons = [
        Reason(id: "met", title: "I met someone"),
        Reason(id: "break", title: "I'm taking a break"),
        Reason(id: "people", title: "I'm not finding the right people"),
        Reason(id: "notifications", title: "Too many notifications"),
        Reason(id: "other", title: "Something else")
    ]
    /// The most characters the details take.
    static let detailsLimit = 300
    /// How many of the server's checks a deletion takes to finish, in the sample.
    static let checksToFinish = 2
    /// The deletion's reference, which support finds it by.
    static let reference = "D-74120"
    /// Details longer than the limit, for the state that shows them.
    private static let longDetails = """
        I am moving to a new city for work next month, and I will not have time for anything else for a while. I \
        liked the people I talked to here, and I want to thank the two who were kind to me when I was new. If I come \
        back, I would like an easier way to find people who enjoy music and long walks, and fewer notifications late \
        at night.
        """

    /// The reason chosen, by identifier; nil until one is.
    var reason: String?
    /// Anything else the person typed.
    var details = ""
    /// The moment the page is looked at: the day a deletion is done on.
    let now: Date
    private var step: Step
    private var checks = 0

    /// The deletion in `state`, looked at `now`.
    init(_ state: DeleteAccountState, now: Date) {
        self.now = now
        step = switch state {
        case .reason, .reasonGiven, .detailsTooLong: .form
        case .deleting: .deleting
        case .deleted: .deleted
        case .failed: .failed
        }
        if state == .reasonGiven {
            reason = "break"
            details = "Taking time off while I study for my exams."
        } else if state == .detailsTooLong {
            reason = "other"
            details = Self.longDetails
        }
    }

    /// What the deletion's outcome shows: nil while the form shows, then pending until the server says it's done.
    var status: OutcomeStatus? {
        switch step {
        case .form: nil
        case .deleting: .pending
        case .deleted: .success
        case .failed: .failure
        }
    }

    /// Whether the outcome asks the server again while it shows: only while the deletion is pending.
    var refreshes: Bool {
        step == .deleting
    }

    /// What's wrong with the details; nil while they're within the limit.
    var detailsError: ValidationMessage? {
        guard details.count > Self.detailsLimit else { return nil }
        return ValidationMessage(String("Use \(Self.detailsLimit) characters or fewer."), reason: .tooLong)
    }

    /// The fields in error, with what's wrong with each.
    var problems: [FormProblem<DeletionField>] {
        detailsError.map { message in
            [FormProblem(DeletionField.details, name: Text(verbatim: DeletionField.details.title), message)]
        } ?? []
    }

    /// Asks the server to delete the account, once the person has confirmed and the form has nothing to fix.
    mutating func delete() {
        guard step == .form, problems.isEmpty else { return }
        step = .deleting
        checks = 0
    }

    /// Takes in one of the server's checks of a pending deletion, which is done after ``checksToFinish``.
    mutating func checked() {
        guard step == .deleting else { return }
        checks += 1
        if checks >= Self.checksToFinish {
            step = .deleted
        }
    }

    /// Asks again after a deletion failed: it's pending until the server checks it.
    mutating func retry() {
        guard step == .failed else { return }
        step = .deleting
        checks = 0
    }
}

/// Deleting the account inside the app, as App Review asks: what goes, why the person is leaving, which they needn't
/// say, and Delete Account, held to confirm; then whether it went, never done before the server says so, with the
/// date and a reference once it has, and Try Again where it failed.
///
/// It fills the form template with ``ListRow``s of what's deleted, a ``ChoiceGroup`` of reasons, which writes nothing
/// to the log, a ``FormField`` for anything else, within its limit, and a ``HoldToConfirmButton`` in its bar that saves
/// the form; people who don't hold, with VoiceOver or a keyboard, are asked to confirm instead. Then it fills the
/// outcome template, which asks the server again while the deletion is pending, with a ``FactRow`` of the date and a
/// ``CopyableText`` of the reference over an ``ActionBar``, which offers Close while the deletion is pending, as it
/// carries on without the page. Once confirmed, there's no way back to the form.
struct DeleteAccountPage: View {
    @State private var deletion: AccountDeletion
    @FocusState private var focus: DeletionField?
    @Environment(\.dismiss) private var dismiss

    /// The deletion in `state`, looked at `now`. The state sets the page up once, as it opens; the shell draws a state
    /// it switches to afresh, with `.id(state)`.
    init(state: DeleteAccountState, now: Date = .now) {
        _deletion = State(initialValue: AccountDeletion(state, now: now))
    }

    var body: some View {
        if let status = deletion.status {
            outcome(status)
                .navigationBarBackButtonHidden()
        } else {
            form
                .navigationTitle(Text(verbatim: "Delete Account"))
        }
    }

    /// The form: what's deleted, why the person is leaving, anything else, and Delete Account.
    private var form: some View {
        FormTemplate(focus: $focus, fields: DeletionField.allCases, problems: deletion.problems) {
            Section {
                ListRow(String("Your profile and photos")) {
                    Icon(systemImage: "person.crop.square")
                }
                ListRow(String("Your matches and conversations")) {
                    Icon(systemImage: "bubble.left.and.bubble.right")
                }
                ListRow(String("Your likes and requests")) {
                    Icon(systemImage: "heart")
                }
            } header: {
                Text(verbatim: "What's deleted")
            } footer: {
                Text(verbatim: Self.notice)
            }
            Section {
                // The reasons are a fixed list, so the position of the one chosen, which the group writes, says why the
                // person is leaving: the group writes nothing here.
                ChoiceGroup(
                    Text(verbatim: "Why are you leaving?"),
                    options: AccountDeletion.reasons,
                    selection: $deletion.reason
                ) { reason in
                    Text(verbatim: reason.title)
                }
                .log(.disabled)
                FormField(
                    Text(verbatim: DeletionField.details.title),
                    text: $deletion.details,
                    help: Text(verbatim: "Optional, like the reason. It helps us make the app better."),
                    error: deletion.detailsError,
                    limit: AccountDeletion.detailsLimit,
                    axis: .vertical
                )
                .formField(DeletionField.details, focus: $focus)
            }
        } bar: { form in
            DeleteAccountBar {
                form.save()
            }
        } save: {
            deletion.delete()
        }
    }

    /// The deletion's outcome: pending, done with its date and reference, or failed with Try Again.
    private func outcome(_ status: OutcomeStatus) -> some View {
        OutcomeTemplate(
            Text(verbatim: Self.title(of: status)),
            status: status,
            detail: Text(verbatim: Self.detail(of: status)),
            facts: {
                if status == .success {
                    FactRow(Fact(
                        id: "date",
                        label: Text(verbatim: "Deleted on"),
                        value: .shown(Text(deletion.now, format: .dateTime.day().month(.wide).year()))
                    ))
                    CopyableText(AccountDeletion.reference, label: Text(verbatim: "Reference"))
                }
            },
            bar: {
                switch status {
                case .success:
                    ActionBar(primary: BarAction(String("Done")) { dismiss() })
                case .failure:
                    ActionBar(
                        primary: BarAction(String("Try Again")) { deletion.retry() },
                        secondary: BarAction(String("Keep My Account")) { dismiss() }
                    )
                case .pending:
                    ActionBar(primary: BarAction(String("Close")) { dismiss() })
                }
            },
            refresh: refresh
        )
    }

    /// What the outcome template runs while the deletion is pending: one more of the server's checks; nil otherwise.
    private var refresh: (@MainActor () async -> Void)? {
        guard deletion.refreshes else { return nil }
        return { deletion.checked() }
    }

    /// What deleting can't undo, and what it leaves for the person to do.
    private static let notice = """
        This can't be undone. Deleting your account doesn't cancel a subscription: cancel it in your device's \
        settings.
        """

    /// What the outcome is called, as the deletion stands.
    private static func title(of status: OutcomeStatus) -> String {
        switch status {
        case .pending: "Deleting your account"
        case .success: "Account deleted"
        case .failure: "Couldn't delete your account"
        }
    }

    /// What happens next, or what went wrong and what to do about it.
    private static func detail(of status: OutcomeStatus) -> String {
        switch status {
        case .pending:
            "No one can see your profile while it's deleted. This takes a moment, and carries on if you close this."
        case .success: "Your profile, photos, matches and conversations are gone. Thank you for being here."
        case .failure: "Nothing was deleted. Check your connection, then try again."
        }
    }
}

/// The form's bar: Delete Account in the danger tone, held to confirm, across the bar, with an ``ActionBar``'s space
/// around it, on the bar's surface down to the screen's bottom edge, so the form never shows through below it.
struct DeleteAccountBar: View {
    let delete: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let metrics = ActionBarMetrics(theme.components.actionBar, in: theme)
        HoldToConfirmButton(
            String("Delete Account"),
            tone: .danger,
            confirmationTitle: Text(verbatim: "Delete your account? This can't be undone.")
        ) {
            delete()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, metrics.padding.vertical)
        .padding(.horizontal, metrics.padding.horizontal)
        .surface(.bar, extendingInto: .bottom)
    }
}

#Preview("Delete account") {
    PagePreview(.deleteAccount) { (state: DeleteAccountState) in
        DeleteAccountPage(state: state)
    }
}
