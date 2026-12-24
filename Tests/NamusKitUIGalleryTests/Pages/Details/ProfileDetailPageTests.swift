import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A person's whole profile: where a request between them and the person viewing stands, the photos and details each
/// request lets through, contact details behind acceptance and a monthly allowance, blocking and hiding, what it
/// writes, and its drawing in both directions and at the largest text size.
@MainActor
struct ProfileDetailPageTests {
    private static let day: TimeInterval = 86_400
    /// The moment the profile is drawn at.
    let now = SamplePeople.moment

    /// The interest between the person viewing and the featured profile in `state`, as the page opened on its own
    /// keeps it.
    private func interest(_ state: ProfileDetailState) -> SampleRequest {
        SampleRequest.interest(state, with: SamplePeople.featured.id, at: now)
    }

    @Test("Sending interest starts a request that runs out in six days; withdrawing it takes it back")
    func send() {
        let connection = ProfileConnection(now: now)
        var interest = interest(.notSent)
        #expect(interest.status == .notSent)
        #expect(interest.expiresAt == nil)
        connection.perform(.send, on: &interest)
        #expect(interest.status == .sent)
        #expect(interest.expiresAt == now.addingTimeInterval(6 * Self.day))
        connection.perform(.remind, on: &interest)
        #expect(interest.status == .sent, "a reminder leaves the request waiting")
        #expect(interest.expiresAt == now.addingTimeInterval(6 * Self.day))
        connection.perform(.cancel, on: &interest)
        #expect(interest.status == .notSent)
        #expect(interest.expiresAt == nil)
    }

    @Test("Opened from a notification or the deck, a profile shows the interest the requests hold, and no other kind")
    func interestFromTheRequests() {
        let meera = SamplePeople.interest(with: "u101", at: now)
        #expect(meera.id == "rq5", "the interest she was sent a day ago")
        #expect(meera.status == .sent)
        let viewed = SamplePeople.notifications(at: now).first { $0.id == "n5" }
        #expect(viewed?.target == .profile("u101"), "her notification opens her profile, at that interest")
        #expect(SamplePeople.interest(with: "u105", at: now).status == .notSent, "Tanvi asked only to see photos")
    }

    @Test("Accepting her interest shows her photos, family and horoscope, and offers her contact for one of the views")
    func accept() {
        let connection = ProfileConnection(.received, now: now)
        var interest = interest(.received)
        #expect(interest.status == .received)
        #expect(interest.expiresAt == now.addingTimeInterval(5 * Self.day))
        #expect(connection.access(with: interest).photos == .locked)
        #expect(connection.access(with: interest).contact == .afterAcceptance)
        connection.perform(.accept, on: &interest)
        #expect(interest.status == .accepted)
        #expect(interest.expiresAt == nil)
        let access = connection.access(with: interest)
        #expect(access == ProfileAccess(photos: .unlocked, family: .unlocked, horoscope: .unlocked, contact: .viewable))
    }

    @Test("Declining her interest ends the request and lets nothing through")
    func decline() {
        let connection = ProfileConnection(.received, now: now)
        var interest = interest(.received)
        connection.perform(.decline, on: &interest)
        #expect(interest.status == .declined)
        #expect(interest.expiresAt == nil)
        let access = connection.access(with: interest)
        let nothing = ProfileAccess(photos: .locked, family: .locked, horoscope: .locked, contact: .afterAcceptance)
        #expect(access == nothing)
    }

    @Test("Her photos, her family's details and her horoscope are each asked for on their own")
    func requests() {
        let waiting = interest(.notSent)
        var connection = ProfileConnection(now: now)
        connection.ask(for: .photos)
        #expect(connection.access(with: waiting).photos == .requested)
        #expect(connection.access(with: waiting).family == .locked)
        #expect(connection.access(with: waiting).horoscope == .locked)
        connection.ask(for: .family)
        #expect(connection.access(with: waiting).family == .requested)
        #expect(connection.access(with: waiting).horoscope == .locked)
        connection.ask(for: .horoscope)
        #expect(connection.access(with: waiting).horoscope == .requested)
        let sent = ProfileConnection(.sent, now: now)
        #expect(sent.access(with: interest(.sent)).photos == .requested, "the sent state has asked for photos")
    }

    @Test("Viewing her contact spends one of the month's views, once, and none before she's connected")
    func contactViews() {
        let renewal = now.addingTimeInterval(9 * Self.day)
        var waiting = ProfileConnection(now: now)
        waiting.viewContact(with: interest(.notSent))
        #expect(waiting.access(with: interest(.notSent)).contact == .afterAcceptance)
        #expect(waiting.contactViews == .limited(remaining: 18, total: 30, renewalDate: renewal))

        let accepted = interest(.accepted)
        var connected = ProfileConnection(.accepted, now: now)
        #expect(connected.access(with: accepted).contact == .viewable)
        connected.viewContact(with: accepted)
        #expect(connected.access(with: accepted).contact == .shown)
        #expect(connected.contactViews == .limited(remaining: 17, total: 30, renewalDate: renewal))
        connected.viewContact(with: accepted)
        #expect(connected.contactViews == .limited(remaining: 17, total: 30, renewalDate: renewal))

        var spent = ProfileConnection(.noContactViews, now: now)
        #expect(spent.access(with: interest(.noContactViews)).contact == .exhausted)
        spent.viewContact(with: interest(.noContactViews))
        #expect(spent.access(with: interest(.noContactViews)).contact == .exhausted)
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

    @Test("Once she's blocked or hidden, or before her profile loads, nothing goes from it: no interest, block or ask")
    func nothingGoesWithoutTheProfile() {
        var interest = interest(.notSent)
        var blocked = ProfileConnection(now: now)
        blocked.block()
        blocked.perform(.send, on: &interest)
        #expect(interest.status == .notSent, "no interest goes to someone blocked")
        blocked.hide()
        #expect(blocked.removal == .blocked, "a blocked profile isn't hidden as well")
        blocked.ask(for: .photos)
        #expect(blocked.access(with: interest).photos == .locked)
        #expect(!blocked.showsProfile)
        for state in [ProfileDetailState.failed, .loading] {
            var unloaded = ProfileConnection(state, now: now)
            unloaded.block()
            unloaded.hide()
            unloaded.perform(.send, on: &interest)
            #expect(unloaded.removal == nil, "\(state)")
            #expect(interest.status == .notSent, "\(state)")
            #expect(!unloaded.showsProfile, "\(state)")
        }
        #expect(ProfileConnection(now: now).showsProfile)
    }

    @Test("A blocked profile, or one not loaded, draws no request bar: there's no interest to send", arguments: [
        (ProfileDetailState.notSent, 1),
        (.blocked, 0),
        (.failed, 0),
        (.loading, 0)
    ])
    func barOnlyWithTheProfile(state: ProfileDetailState, bars: Int) {
        let applied = AppliedAccessibilityReading.values(
            in: NavigationStack { ProfileDetailPage(state: state, now: now) }
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        #expect(applied.count { $0 == RequestActionBarLook.summaryAccessibility } == bars)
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
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.peopleWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProfileDetailState.allCases
    )
    func draws(state: ProfileDetailState) throws {
        try PhoneScreen.expectDraws(ProfileDetailPage(state: state, now: now))
    }

    @Test("At the largest text size the profile still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            ProfileDetailPage(state: .accepted, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container, with the request's bar and the horoscopes' table")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProfileDetailPage(state: .notSent, now: now)
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(RequestActionBarLook.summaryAccessibility))
        #expect(applied.contains(DataTableLook.accessibility(rows: SamplePeople.featured.compatibilityRows.count)))
    }

    @Test("Once connected, the page says how many of the month's contact views are left")
    func connectedAccessibility() {
        let connection = ProfileConnection(.accepted, now: now)
        let applied = AppliedAccessibilityReading.values(
            in: ProfileDetailPage(state: .accepted, now: now)
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        let meter = QuotaMeterLook.accessibility(connection.contactViews, noun: Text(verbatim: "contact views"))
        #expect(applied.contains(meter))
    }
}
