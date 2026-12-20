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
        connection.perform(.withdraw, on: &interest)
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

    /// What the profile of `person` in `state` puts on the page, read off the views it builds: every word, its
    /// contact details' included, and every photo it would load.
    private func shown(
        _ state: ProfileDetailState,
        person: SampleProfile = SamplePeople.featured
    ) -> (words: Set<String>, photos: Set<String>) {
        let connection = ProfileConnection(state, person: person, now: now)
        let interest = SampleRequest.interest(state, with: person.id, at: now)
        let screen = ProfileScreen(connection, interest: .constant(interest)).body
        let contact = ProfileContact(connection: .constant(connection), interest: interest).body
        let words = WebsiteGallery.shownWords(in: screen) + WebsiteGallery.shownWords(in: contact)
        return (Set(words), PageChecks.imageIDs(in: screen))
    }

    @Test("Until she accepts, nothing she keeps back reaches the page, and only the photo she shares; then it all does")
    func privacy() {
        let meera = SamplePeople.featured
        let keptBack = [
            meera.family.siblings, meera.family.homeTown, meera.horoscope.birthTime, meera.horoscope.birthPlace
        ]
        let contact = [meera.phone, meera.email]
        for state in [ProfileDetailState.notSent, .sent, .received, .declined, .expired] {
            let waiting = shown(state)
            #expect(waiting.words.isDisjoint(with: keptBack + contact), "\(state)")
            #expect(waiting.photos == ["u101-1"], "\(state): only the photo she shares")
        }
        let connected = shown(.accepted)
        #expect(connected.words.isSuperset(of: keptBack))
        #expect(connected.photos == ["u101-1", "u101-2", "u101-3", "u101-4"])
        #expect(connected.words.isDisjoint(with: contact), "her contact shows only for one of the month's views")
        #expect(meera.contact(isShown: true).allSatisfy { $0.value != .concealed })
    }

    @Test("Each person's family, horoscope and match are their own: Kabir's profile shows his, never Meera's")
    func ownDetails() {
        let people = SamplePeople.everyone
        #expect(Set(people.map(\.horoscope.birthPlace)).count == people.count)
        #expect(Set(people.map(\.family.homeTown)).count == people.count)
        #expect(Set(people.map(\.horoscope.matchPoints)).count == people.count)
        #expect(people.allSatisfy { $0.horoscope.matchPoints.count == SamplePeople.compatibilityAreas.count })
        let kabir = SamplePeople.person("u102")
        let meera = SamplePeople.featured
        let words = shown(.accepted, person: kabir).words
        func details(of person: SampleProfile) -> [String] {
            [person.family.father, person.family.siblings, person.family.homeTown, person.horoscope.star,
             person.horoscope.birthPlace]
        }
        #expect(words.isSuperset(of: details(of: kabir)))
        #expect(words.isDisjoint(with: details(of: meera)))
    }

    @Test("A height is a length, written in the reader's own units for a person's height")
    func heights() {
        let meera = SamplePeople.featured
        #expect(meera.height == Measurement(value: 163, unit: UnitLength.centimeters))
        let american = SampleProfile.heightStyle.locale(Locale(identifier: "en_US"))
        #expect(american.format(meera.height) == "5 ft, 4 in")
        let german = SampleProfile.heightStyle.locale(Locale(identifier: "de_DE"))
        #expect(german.format(meera.height) == "163 cm")
    }

    @Test("The watermark marks a photo she shares, and never one kept back, whose words and button stay clear")
    func watermark() {
        let meera = SamplePeople.featured
        #expect(meera.isPhotoVisible(at: 0, access: .locked))
        #expect(!meera.isPhotoVisible(at: 1, access: .locked))
        #expect(meera.isPhotoVisible(at: 1, access: .unlocked))
        #expect(!meera.isPhotoVisible(at: 4, access: .unlocked), "no photo there")
        var onKeptBack = ProfileConnection(now: now)
        onKeptBack.photo = 1
        let interest = SampleRequest.interest(.notSent, with: meera.id, at: now)
        let marked = WebsiteGallery.shownWords(in: ProfileScreen(onKeptBack, interest: .constant(interest)).body)
        #expect(!marked.contains(SamplePeople.viewerID))
        #expect(shown(.notSent).words.contains(SamplePeople.viewerID), "the photo she shares is marked")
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
                .frame(width: PageChecks.width, height: PageChecks.wholeHeight)
        )
        #expect(applied.count { $0 == RequestActionBarLook.summaryAccessibility } == bars)
    }

    @Test("The page draws the person's own match: each area, then their total, which it highlights")
    func compatibility() throws {
        let kabir = SamplePeople.person("u102")
        #expect(kabir.compatibilityRows.map(\.id) == [
            "Varna", "Vashya", "Tara", "Yoni", "Graha Maitri", "Gana", "Bhakoot", "Nadi", "total"
        ])
        #expect(SamplePeople.compatibilityTotalRow == 8)
        func total(of person: SampleProfile) throws -> ViewAccessibility {
            DataTableLook.rowAccessibility(
                try #require(person.compatibilityRows.last),
                columns: SamplePeople.compatibilityColumns,
                highlightedColumn: nil,
                isHighlighted: true,
                isTappable: false
            )
        }
        let applied = AppliedAccessibilityReading.values(
            in: ProfileDetailPage(state: .accepted, person: kabir, now: now)
                .frame(width: PageChecks.width, height: PageChecks.wholeHeight)
        )
        #expect(applied.contains(try total(of: kabir)))
        #expect(!applied.contains(try total(of: SamplePeople.featured)), "never Meera's")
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
        #expect(applied.contains(DataTableLook.accessibility(rows: SamplePeople.featured.compatibilityRows.count)))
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
