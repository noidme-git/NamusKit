import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A person's whole profile: where a request between them and the person viewing stands, the photos and details each
/// request lets through, contact details behind acceptance and a monthly allowance, blocking and hiding, what it
/// writes, and its drawing in both directions and at the largest text size.
@MainActor
struct ProfileDetailPageTests {
    private static let day: TimeInterval = 86_400
    private let now = SamplePeople.moment

    @Test("Sending interest starts a request that runs out in six days; withdrawing it takes it back")
    func send() {
        var connection = ProfileConnection(.notSent, now: now)
        #expect(connection.status == .notSent)
        #expect(connection.expiresAt == nil)
        connection.perform(.send)
        #expect(connection.status == .sent)
        #expect(connection.expiresAt == now.addingTimeInterval(6 * Self.day))
        connection.perform(.remind)
        #expect(connection.status == .sent, "a reminder leaves the request waiting")
        #expect(connection.expiresAt == now.addingTimeInterval(6 * Self.day))
        connection.perform(.withdraw)
        #expect(connection.status == .notSent)
        #expect(connection.expiresAt == nil)
    }

    @Test("Accepting her interest shows her photos, family and horoscope, and offers her contact for one of the views")
    func accept() {
        var connection = ProfileConnection(.received, now: now)
        #expect(connection.status == .received)
        #expect(connection.expiresAt == now.addingTimeInterval(5 * Self.day))
        #expect(connection.photoAccess == .locked)
        #expect(connection.contactAccess == .afterAcceptance)
        connection.perform(.accept)
        #expect(connection.status == .accepted)
        #expect(connection.expiresAt == nil)
        #expect(connection.photoAccess == .unlocked)
        #expect(connection.detailsAccess == .unlocked)
        #expect(connection.horoscopeAccess == .unlocked)
        #expect(connection.contactAccess == .viewable)
    }

    @Test("Declining her interest ends the request and lets nothing through")
    func decline() {
        var connection = ProfileConnection(.received, now: now)
        connection.perform(.decline)
        #expect(connection.status == .declined)
        #expect(connection.expiresAt == nil)
        #expect(connection.photoAccess == .locked)
        #expect(connection.detailsAccess == .locked)
        #expect(connection.contactAccess == .afterAcceptance)
    }

    @Test("Her photos, her family's details and her horoscope are each asked for on their own")
    func requests() {
        var connection = ProfileConnection(.notSent, now: now)
        connection.requestPhotos()
        #expect(connection.photoAccess == .requested)
        #expect(connection.detailsAccess == .locked)
        #expect(connection.horoscopeAccess == .locked)
        connection.requestDetails()
        #expect(connection.detailsAccess == .requested)
        #expect(connection.horoscopeAccess == .locked)
        connection.requestHoroscope()
        #expect(connection.horoscopeAccess == .requested)
        #expect(ProfileConnection(.sent, now: now).photoAccess == .requested, "the sent state has asked for photos")
    }

    @Test("Photos and details she keeps back never reach the screen until she lets them")
    func privacy() {
        let meera = SamplePeople.featured
        let locked = meera.photos(access: .locked)
        #expect(locked.count == 4)
        #expect(locked.filter { if case .concealed(_, .none) = $0 { true } else { false } }.count == 3)
        #expect(meera.photos(access: .requested).filter { if case .visible = $0 { true } else { false } }.count == 1)
        #expect(meera.photos(access: .unlocked).allSatisfy { if case .visible = $0 { true } else { false } })
        let hidden = SamplePeople.family(access: .locked).filter { $0.value == .concealed }.map(\.id)
        #expect(hidden == ["siblings", "hometown"])
        #expect(SamplePeople.family(access: .unlocked).allSatisfy { $0.value != .concealed })
        let horoscope = SamplePeople.horoscope(access: .requested).filter { $0.value == .concealed }.map(\.id)
        #expect(horoscope == ["birthTime", "birthPlace"])
        #expect(meera.contact(isShown: false).allSatisfy { $0.value == .concealed })
        #expect(meera.contact(isShown: true).allSatisfy { $0.value != .concealed })
    }

    @Test("Viewing her contact spends one of the month's views, once, and none before she's connected")
    func contactViews() {
        let renewal = now.addingTimeInterval(9 * Self.day)
        var waiting = ProfileConnection(.notSent, now: now)
        waiting.viewContact()
        #expect(waiting.contactAccess == .afterAcceptance)
        #expect(waiting.contactViews == .limited(remaining: 18, total: 30, renewalDate: renewal))

        var connected = ProfileConnection(.accepted, now: now)
        #expect(connected.contactAccess == .viewable)
        connected.viewContact()
        #expect(connected.contactAccess == .shown)
        #expect(connected.contactViews == .limited(remaining: 17, total: 30, renewalDate: renewal))
        connected.viewContact()
        #expect(connected.contactViews == .limited(remaining: 17, total: 30, renewalDate: renewal))

        var spent = ProfileConnection(.noContactViews, now: now)
        #expect(spent.contactAccess == .exhausted)
        spent.viewContact()
        #expect(spent.contactAccess == .exhausted)
        #expect(spent.contactViews == .limited(remaining: 0, total: 30, renewalDate: renewal))
    }

    @Test("Blocking or hiding her empties the page until it's undone; a failed load loads again")
    func removal() {
        var connection = ProfileConnection(.accepted, now: now)
        connection.block()
        #expect(connection.removal == .blocked)
        #expect(connection.phase == .empty)
        connection.restore()
        #expect(connection.phase == .loaded)
        connection.hide()
        #expect(connection.removal == .hidden)
        #expect(connection.phase == .empty)
        #expect(ProfileConnection(.blocked, now: now).removal == .blocked)
        var failed = ProfileConnection(.failed, now: now)
        #expect(failed.phase == .failed)
        failed.reload()
        #expect(failed.phase == .loaded)
    }

    @Test("The horoscopes' match lists its eight areas, then the total, which it highlights")
    func compatibility() {
        let rows = SamplePeople.compatibilityRows
        #expect(rows.map(\.id) == [
            "Varna", "Vashya", "Tara", "Yoni", "Graha Maitri", "Gana", "Bhakoot", "Nadi", "total"
        ])
        #expect(SamplePeople.compatibilityTotalRow == 8)
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries a person's words", arguments: [
        (ProfileDetailState.notSent, "appeared phase=loaded"),
        (.sent, "appeared phase=loaded"),
        (.received, "appeared phase=loaded"),
        (.accepted, "appeared phase=loaded"),
        (.noContactViews, "appeared phase=loaded"),
        (.declined, "appeared phase=loaded"),
        (.expired, "appeared phase=loaded"),
        (.blocked, "appeared phase=empty"),
        (.failed, "appeared phase=failed"),
        (.loading, "appeared phase=loading")
    ])
    func states(state: ProfileDetailState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { ProfileDetailPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: DetailTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.peopleWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProfileDetailState.allCases
    )
    func draws(state: ProfileDetailState) throws {
        try PageChecks.expectDraws(ProfileDetailPage(state: state, now: now))
    }

    @Test("At the largest text size the profile still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            ProfileDetailPage(state: .accepted, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container, with the request's bar and the horoscopes' table")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProfileDetailPage(state: .notSent, now: now)
                .frame(width: PageChecks.width, height: PageChecks.wholeHeight)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(RequestActionBarLook.summaryAccessibility))
        #expect(applied.contains(DataTableLook.accessibility(rows: SamplePeople.compatibilityRows.count)))
    }

    @Test("Once connected, the page says how many of the month's contact views are left")
    func connectedAccessibility() {
        let connection = ProfileConnection(.accepted, now: now)
        let applied = AppliedAccessibilityReading.values(
            in: ProfileDetailPage(state: .accepted, now: now)
                .frame(width: PageChecks.width, height: PageChecks.wholeHeight)
        )
        let meter = QuotaMeterLook.accessibility(connection.contactViews, noun: Text(verbatim: "contact views"))
        #expect(applied.contains(meter))
    }
}
