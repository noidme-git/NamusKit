import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Deleting the account, each step: why, which nobody has to say; details over the limit, which stop it; the deletion
/// pending until the server says it's done, done, or failed and tried again; what each state writes (never the reason
/// or what was typed); and its drawing in both directions and at the largest text size.
@MainActor
struct DeleteAccountPageTests {
    /// The moment the page is looked at.
    private static let moment = SamplePeople.moment

    /// What a log must never hold: what the person typed, the reasons, and the deletion's reference.
    private static var hidden: [String] {
        [
            AccountDeletion(.reasonGiven, now: moment).details,
            AccountDeletion(.detailsTooLong, now: moment).details,
            AccountDeletion.reference
        ] + AccountDeletion.reasons.map(\.title)
    }

    @Test("Saying why is up to the person: the account is deleted with no reason given")
    func noReason() {
        var deletion = AccountDeletion(.reason, now: Self.moment)
        #expect(deletion.status == nil)
        #expect(deletion.reason == nil)
        #expect(deletion.problems.isEmpty)
        deletion.delete()
        #expect(deletion.status == .pending)
        #expect(AccountDeletion(.reasonGiven, now: Self.moment).reason == "break")
    }

    @Test("Details over the limit stop the deletion until they're shortened")
    func detailsTooLong() {
        var deletion = AccountDeletion(.detailsTooLong, now: Self.moment)
        #expect(deletion.details.count > AccountDeletion.detailsLimit)
        #expect(deletion.problems.map(\.field) == [DeletionField.details])
        #expect(deletion.detailsError?.reason == .tooLong)
        deletion.delete()
        #expect(deletion.status == nil)
        deletion.details = String(deletion.details.prefix(AccountDeletion.detailsLimit))
        #expect(deletion.problems.isEmpty)
        deletion.delete()
        #expect(deletion.status == .pending)
    }

    @Test("A deletion is pending until the server says it's done, and never shows as done before")
    func pending() {
        var deletion = AccountDeletion(.deleting, now: Self.moment)
        #expect(deletion.status == .pending)
        #expect(deletion.refreshes)
        deletion.checked()
        #expect(deletion.status == .pending)
        deletion.checked()
        #expect(deletion.status == .success)
        #expect(!deletion.refreshes)
        deletion.checked()
        #expect(deletion.status == .success)
    }

    @Test("A failed deletion can be tried again: pending, then done; a done one isn't tried again")
    func retry() {
        var deletion = AccountDeletion(.failed, now: Self.moment)
        #expect(deletion.status == .failure)
        #expect(!deletion.refreshes)
        deletion.retry()
        #expect(deletion.status == .pending)
        deletion.checked()
        deletion.checked()
        #expect(deletion.status == .success)
        var done = AccountDeletion(.deleted, now: Self.moment)
        done.retry()
        #expect(done.status == .success)
    }

    @Test(
        "The form's states are drawn under the form template, and nothing written carries what was typed",
        arguments: [DeleteAccountState.reason, .reasonGiven, .detailsTooLong]
    )
    func formWritten(state: DeleteAccountState) {
        let entries = PageChecks.entries(of: NavigationStack { DeleteAccountPage(state: state, now: Self.moment) })
        let written = PageChecks.written(entries, in: FormTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test(
        "The deletion's states are drawn under the outcome template with their status, and never its reference",
        arguments: [
            (DeleteAccountState.deleting, "outcome status=pending"),
            (.deleted, "outcome status=success"),
            (.failed, "outcome status=failure")
        ]
    )
    func outcomeWritten(state: DeleteAccountState, outcome: String) {
        let entries = PageChecks.entries(of: NavigationStack { DeleteAccountPage(state: state, now: Self.moment) })
        let written = PageChecks.written(entries, in: OutcomeTemplateEvents.category)
        #expect(written.contains(LogCoverageTests.Written(.notice, outcome)))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: DeleteAccountState.allCases)
    func draws(state: DeleteAccountState) throws {
        try PageChecks.expectDraws(NavigationStack { DeleteAccountPage(state: state, now: Self.moment) })
    }

    @Test(
        "At the largest text size the page still draws inside a phone's screen, in both directions",
        arguments: [DeleteAccountState.detailsTooLong, .deleted]
    )
    func largestText(state: DeleteAccountState) throws {
        try PageChecks.expectDraws(
            NavigationStack { DeleteAccountPage(state: state, now: Self.moment) }
                .environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the form as its template's container, and Delete Account as a button that asks first")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: DeleteAccountPage(state: .reason, now: Self.moment)
                .frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains { $0.spokenGivenLabel == "Delete Account" && $0.englishHint == "Asks you to confirm" })
    }
}
