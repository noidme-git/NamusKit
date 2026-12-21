import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Deleting the account, each step: why, which nobody has to say; details over the limit, which stop it; the deletion
/// pending until the server says it's done, which the person may close, done, or failed and tried again; the form's
/// bar on its surface; what each state writes (never the reason, its position, or what was typed); and its drawing in
/// both directions and at the largest text size.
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

    /// A pending deletion drew no bar, so the person could only wait for the server, with no word that leaving was
    /// safe.
    @Test("While the deletion is pending its bar offers Close, and the page says the deletion carries on without it")
    func pendingClose() {
        let words = WebsiteGallery.shownWords(in: DeleteAccountPage(state: .deleting, now: Self.moment).body)
        #expect(words.contains("Close"))
        #expect(words.contains { $0.contains("carries on if you close this") })
    }

    /// The bar had no surface of its own, so the form scrolled under Delete Account showed through around it and
    /// below it, above the home indicator.
    @Test("The form's bar is drawn on the bar's surface, down to the screen's bottom edge, as an action bar is")
    func barSurface() throws {
        let screen = try SurfaceSafeAreaTests.screen(with: DeleteAccountBar {})
        let bottom = screen.height - 1
        #expect(screen.colour(column: screen.width / 2, row: bottom).alpha == 255, "under the home indicator")
        let actionBar = try SurfaceSafeAreaTests.screen(with: ActionBar(primary: BarAction(String("Delete")) {}))
        func bottomRow(of screen: Pixels) -> [UInt8] {
            (0..<screen.width).map { screen.colour(column: $0, row: bottom).alpha }
        }
        #expect(bottomRow(of: screen) == bottomRow(of: actionBar), "edge to edge, as an action bar's")
    }

    /// The reasons' group wrote the position of the reason chosen, and the reasons are a fixed list, so the position
    /// said why the person was leaving.
    @Test("Choosing why writes nothing of the reason, not even its position, while the form writes as it shows")
    func reasonUnwritten() async throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            DeleteAccountPage(state: .reason, now: Self.moment)
                .frame(width: PageChecks.width, height: PageChecks.wholeHeight)
                .log(log.log)
        )
        try drawn.activate { $0 == ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true) }
        let chosen = ChoiceRowLook.accessibility(isSelected: true, index: 1, isTakingTaps: true)
        await PageChecks.settle(drawn) { drawn.applied.contains(chosen) }
        #expect(drawn.applied.contains(chosen), "the reason was chosen")
        #expect(PageChecks.written(log.sink.entries, in: ChoiceGroupEvents.category).isEmpty)
        #expect(!PageChecks.written(log.sink.entries, in: FormTemplateEvents.category).isEmpty)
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
