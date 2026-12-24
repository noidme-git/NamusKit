import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// What the drawn profile shows of a person: what she keeps back, her own details, her height in the reader's units,
/// the watermark and her own match.
extension ProfileDetailPageTests {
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

    @Test("Until she accepts, the gallery is given her photos as kept back, or asked for; accepted, as shown")
    func galleryAccess() {
        func access(_ state: ProfileDetailState) -> [GateState] {
            let connection = ProfileConnection(state, now: now)
            let interest = SampleRequest.interest(state, with: SamplePeople.featured.id, at: now)
            let screen = ProfileScreen(connection, interest: .constant(interest)).body
            return PageChecks.stored(ProfilePhotoGallery.self, in: screen).flatMap {
                PageChecks.stored(GateState.self, in: $0)
            }
        }
        for state in [ProfileDetailState.notSent, .received, .declined, .expired] {
            #expect(access(state) == [.locked], "\(state)")
        }
        #expect(access(.sent) == [.requested], "the sent state has asked for photos")
        #expect(access(.accepted) == [.unlocked])
    }

    /// The header keyed her highlights by their places, so "New here" took over the place of who made the profile
    /// wherever she made it herself, as if it were that highlight.
    @Test("Her highlights are keyed by what they say, so each keeps its key whichever of the others she has")
    func highlightKeys() {
        var person = SamplePeople.featured
        person.isNew = true
        #expect(person.highlights.map(\.id) == [.createdBy, .newHere])
        person.createdBy = nil
        #expect(person.highlights.map(\.id) == [.newHere])
        person.isNew = false
        #expect(person.highlights.isEmpty)
    }

    @Test("Each person's family, horoscope and match are their own: Kabir's profile shows his, never Meera's")
    func ownDetails() {
        let people = SamplePeople.everyone
        #expect(Set(people.map(\.horoscope.birthPlace)).count == people.count)
        #expect(Set(people.map(\.family.homeTown)).count == people.count)
        #expect(Set(people.map(\.matchPoints)).count == people.count)
        #expect(people.allSatisfy { $0.matchPoints.count == SamplePeople.compatibilityAreas.count })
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

    @Test("The page draws the person's own match: each area, then their total out of 40, which it highlights")
    func compatibility() throws {
        let kabir = SamplePeople.person("u102")
        #expect(kabir.compatibilityRows.map(\.id) == [
            "Values", "Lifestyle", "Family plans", "Interests", "Temperament", "Communication", "Finances", "Health",
            "total"
        ])
        // Made-up areas of one weight each, 5 points, so the table never reads as a real scheme's score.
        #expect(SamplePeople.compatibilityAreas.map(\.most) == Array(repeating: 5, count: 8))
        #expect(SamplePeople.compatibilityAreas.map(\.most).reduce(0, +) == 40)
        #expect(SamplePeople.compatibilityTotalRow == 8)
        let areas = SamplePeople.compatibilityAreas
        for person in SamplePeople.everyone {
            let within = zip(person.matchPoints, areas).allSatisfy { points, area in (0...area.most).contains(points) }
            #expect(within, "\(person.id)'s points stay within each area's most")
        }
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
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        #expect(applied.contains(try total(of: kabir)))
        #expect(!applied.contains(try total(of: SamplePeople.featured)), "never Meera's")
    }
}
