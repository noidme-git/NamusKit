import Foundation
import SwiftUI

/// One of the made-up people on the people's pages: who they are, what they share about themselves, and which of their
/// photos wait until the person viewing may see them.
struct SampleProfile: Sendable, Equatable, Identifiable {
    /// The person's identifier: opaque, so it says nothing about them even before a log redacts it.
    let id: String
    /// Their first name.
    let name: String
    /// Their age in years.
    let age: Int
    /// The city they live in.
    let city: String
    /// What they do.
    let work: String
    /// What they studied.
    let education: String
    /// How tall they are, as the app writes it.
    let height: String
    /// The language they grew up speaking.
    let motherTongue: String
    /// A line about themselves, in their own words.
    let headline: String
    /// What they like doing, in their order.
    let interests: [String]
    /// What's been checked about them.
    var verifications: [VerificationKind] = [.photo]
    /// Whether they're around, as they let others see it.
    var presence = Presence.hidden
    /// How far away they are, in kilometres; nil where they don't share it.
    var kilometres: Double?
    /// Who made the profile, where it isn't the person, in the app's words.
    var createdBy: String?
    /// Whether they joined in the last week.
    var isNew = false
    /// How many photos they have.
    var photoCount = 3
    /// The first of their photos kept back until the person viewing may see them; nil where every photo shows.
    var hiddenFrom: Int?

    /// Their photos as the person viewing may see them: every one once `access` lets them, and otherwise those from
    /// ``hiddenFrom`` on concealed, with no preview, so they never reach the screen.
    func photos(access: GateState) -> [ProfileSummary.Photo] {
        (0..<photoCount).map { index in
            let photoID = "\(id)-\(index + 1)"
            if access != .unlocked, let hiddenFrom, index >= hiddenFrom {
                return .concealed(id: photoID, preview: nil)
            }
            return .visible(id: photoID, image: ImageReference(id: photoID))
        }
    }

    /// Whether any of their photos waits until the person viewing may see it.
    var hasHiddenPhotos: Bool {
        hiddenFrom.map { $0 < photoCount } ?? false
    }

    /// The first photo the person viewing may see, as `access` lets them, for a small picture beside the name; nil
    /// where the first is concealed.
    func firstVisiblePhoto(access: GateState) -> ImageReference? {
        guard case .visible(_, let image)? = photos(access: access).first else { return nil }
        return image
    }

    /// Who made the profile, as a highlight; nil where the person made it themselves.
    var managedBy: Highlight? {
        createdBy.map { Highlight(Text(verbatim: $0), systemImage: "person.2") }
    }

    /// "New here", for a person who joined in the last week; nil otherwise.
    var newHere: Highlight? {
        isNew ? Highlight(Text(verbatim: "New here"), systemImage: "sparkles") : nil
    }

    /// Their highlights: who made the profile, then whether they're new here.
    var highlights: [Highlight] {
        [managedBy, newHere].compactMap(\.self)
    }

    /// Their phone number: made up, in a range the sample keeps to.
    var phone: String {
        "+91 90000 00" + id.suffix(3)
    }

    /// Their email address, at a domain kept for examples.
    var email: String {
        name.lowercased() + "@example.com"
    }

    /// Their contact details: shown once a request is accepted and a contact view spent on them, and until then
    /// concealed, so they never reach the screen before.
    func contact(isShown: Bool) -> [Fact] {
        func fact(_ id: String, _ label: String, _ value: String) -> Fact {
            Fact(id: id, label: Text(verbatim: label), value: isShown ? .shown(Text(verbatim: value)) : .concealed)
        }
        return [fact("phone", "Phone", phone), fact("email", "Email", email)]
    }

    /// The facts their profile's About shows: height, the language they grew up speaking, and where they live.
    var basics: [Fact] {
        [
            Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: height))),
            Fact(
                id: "motherTongue",
                label: Text(verbatim: "Mother tongue"),
                value: .shown(Text(verbatim: motherTongue))
            ),
            Fact(id: "city", label: Text(verbatim: "Lives in"), value: .shown(Text(verbatim: city)))
        ]
    }

    /// What they studied and what they do.
    var career: [Fact] {
        [
            Fact(id: "education", label: Text(verbatim: "Education"), value: .shown(Text(verbatim: education))),
            Fact(id: "work", label: Text(verbatim: "Work"), value: .shown(Text(verbatim: work)))
        ]
    }

    /// The facts a card shows of them: their height, work and city.
    var cardFacts: [Fact] {
        [
            Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: height))),
            Fact(id: "work", label: Text(verbatim: "Work"), value: .shown(Text(verbatim: work))),
            Fact(id: "city", label: Text(verbatim: "Lives in"), value: .shown(Text(verbatim: city)))
        ]
    }

    /// The person as a card, a row or a page's header shows them, their photos as `photoAccess` lets them show.
    func summary(photoAccess: GateState = .locked) -> ProfileSummary {
        ProfileSummary(
            id: id,
            name: name,
            age: age,
            headline: Text(verbatim: headline),
            photos: photos(access: photoAccess),
            verifications: verifications,
            tags: interests.map { Text(verbatim: $0) },
            facts: cardFacts,
            highlights: highlights,
            distance: kilometres.map { Measurement(value: $0, unit: .kilometers) },
            presence: presence
        )
    }
}

/// Made-up people for the people's pages: a deck of ten to swipe through, one of them shown in full, the requests and
/// news between them and the person using the app, and that person's own profile. Plain values; every name in it is
/// invented, given without a surname, and no person, phone number or address in it is anyone's.
enum SamplePeople {
    /// The moment the people's pages are drawn at in tests: the shop's, so every page's dates agree.
    static let moment = SampleShop.moment

    /// The member ID of the person using the app, which marks the photos they're shown.
    static let viewerID = "M-482193"

    /// The photo on the profile of the person using the app: the one their profile's form shows, and their
    /// notifications show where it was liked or checked.
    static let ownPhoto = ImageReference(id: "u100-1")

    /// Everyone in the deck, in the order it deals them.
    static let everyone: [SampleProfile] = [
        SampleProfile(
            id: "u101", name: "Meera", age: 28, city: "Kochi", work: "Architect", education: "B.Arch",
            height: "5′ 4″", motherTongue: "Malayalam",
            headline: "Designs libraries by day, sketches old houses at weekends",
            interests: ["Sketching", "Classical music", "Trekking", "Baking"],
            verifications: [.photo, .identity], presence: .recentlyActive, kilometres: 12,
            createdBy: "Profile created by her brother", photoCount: 4, hiddenFrom: 1
        ),
        SampleProfile(
            id: "u102", name: "Kabir", age: 31, city: "Pune", work: "Physiotherapist", education: "MPT",
            height: "5′ 11″", motherTongue: "Marathi", headline: "Runs before sunrise and cooks after sunset",
            interests: ["Running", "Cooking", "Podcasts"], presence: .online, kilometres: 4, isNew: true
        ),
        SampleProfile(
            id: "u103", name: "Nisha", age: 27, city: "Jaipur", work: "Teacher", education: "B.Ed",
            height: "5′ 3″", motherTongue: "Hindi", headline: "Teaches maths and collects board games",
            interests: ["Board games", "Gardening", "Travel"], verifications: [.photo, .phone],
            presence: .recentlyActive, kilometres: 8
        ),
        SampleProfile(
            id: "u104", name: "Arjun", age: 30, city: "Chennai", work: "Marine engineer", education: "B.E.",
            height: "5′ 9″", motherTongue: "Tamil", headline: "Home six months a year, and makes them count",
            interests: ["Sailing", "Photography", "Football"], verifications: [], kilometres: 18
        ),
        SampleProfile(
            id: "u105", name: "Tanvi", age: 29, city: "Bengaluru", work: "Data analyst", education: "M.Sc",
            height: "5′ 6″", motherTongue: "Kannada", headline: "Weekend potter, weekday spreadsheet person",
            interests: ["Pottery", "Cycling", "Jazz"], presence: .online, kilometres: 7, photoCount: 4, hiddenFrom: 2
        ),
        SampleProfile(
            id: "u106", name: "Imran", age: 32, city: "Hyderabad", work: "Chef", education: "Culinary arts",
            height: "5′ 10″", motherTongue: "Urdu", headline: "Will judge your chai, kindly",
            interests: ["Food", "Cricket", "Old films"], verifications: [.photo, .identity],
            presence: .recentlyActive, kilometres: 9
        ),
        SampleProfile(
            id: "u107", name: "Leela", age: 26, city: "Kolkata", work: "Illustrator", education: "BFA",
            height: "5′ 2″", motherTongue: "Bengali", headline: "Draws picture books and climbs things",
            interests: ["Drawing", "Bouldering", "Poetry"], kilometres: 25, isNew: true
        ),
        SampleProfile(
            id: "u108", name: "Dhruv", age: 33, city: "Ahmedabad", work: "Doctor", education: "MBBS",
            height: "6′ 0″", motherTongue: "Gujarati", headline: "Long shifts, longer walks",
            interests: ["Walking", "Chess", "History"], verifications: [.identity], kilometres: 30
        ),
        SampleProfile(
            id: "u109", name: "Sana", age: 28, city: "Lucknow", work: "Lawyer", education: "LLB",
            height: "5′ 5″", motherTongue: "Hindi", headline: "Argues for a living, agrees over dessert",
            interests: ["Debating", "Desserts", "Swimming"], presence: .online, kilometres: 14
        ),
        SampleProfile(
            id: "u110", name: "Rohan", age: 29, city: "Panaji", work: "Marine biologist", education: "M.Sc",
            height: "5′ 8″", motherTongue: "Konkani", headline: "Counts sea turtles for work",
            interests: ["Diving", "Guitar", "Surfing"], presence: .recentlyActive, kilometres: 40
        )
    ]

    /// The person with the identifier `id`.
    static func person(_ id: String) -> SampleProfile {
        everyone.first { $0.id == id } ?? everyone[0]
    }

    /// The person whose whole profile the profile page shows by default: one whose brother made her profile, with
    /// photos she shares on request.
    static var featured: SampleProfile {
        person("u101")
    }

    // MARK: A whole profile

    /// The family part of a profile: some facts shown, the rest kept back until the person viewing asks and is let.
    static func family(access: GateState) -> [Fact] {
        [
            Fact(id: "father", label: Text(verbatim: "Father"), value: .shown(Text(verbatim: "Retired teacher"))),
            Fact(id: "mother", label: Text(verbatim: "Mother"), value: .shown(Text(verbatim: "Runs a bakery"))),
            Fact(
                id: "siblings",
                label: Text(verbatim: "Siblings"),
                value: access == .unlocked ? .shown(Text(verbatim: "One elder brother")) : .concealed
            ),
            Fact(
                id: "hometown",
                label: Text(verbatim: "Family's home town"),
                value: access == .unlocked ? .shown(Text(verbatim: "Thrissur")) : .concealed
            )
        ]
    }

    /// The horoscope part of a profile: the signs shown, the time and place of birth kept back until asked for.
    static func horoscope(access: GateState) -> [Fact] {
        [
            Fact(id: "moonSign", label: Text(verbatim: "Moon sign"), value: .shown(Text(verbatim: "Taurus"))),
            Fact(id: "star", label: Text(verbatim: "Birth star"), value: .shown(Text(verbatim: "Rohini"))),
            Fact(
                id: "birthTime",
                label: Text(verbatim: "Time of birth"),
                value: access == .unlocked ? .shown(Text(verbatim: "6:40 in the morning")) : .concealed
            ),
            Fact(
                id: "birthPlace",
                label: Text(verbatim: "Place of birth"),
                value: access == .unlocked ? .shown(Text(verbatim: "Kochi")) : .concealed
            )
        ]
    }

    /// The columns of the table of how two horoscopes match: each area, the points it gives, and the most it can.
    static let compatibilityColumns = [
        DataTable.Column(id: "area", title: Text(verbatim: "Area")),
        DataTable.Column(id: "points", title: Text(verbatim: "Points")),
        DataTable.Column(id: "most", title: Text(verbatim: "Out of"))
    ]

    /// One area two horoscopes are matched in: its name, the points it gives, and the most it can.
    struct CompatibilityArea {
        let name: String
        let points: Double
        let most: Double
    }

    /// The areas two horoscopes are matched in, as an app's own rules worked them out; the kit only shows them.
    static let compatibilityAreas = [
        CompatibilityArea(name: "Varna", points: 1, most: 1),
        CompatibilityArea(name: "Vashya", points: 2, most: 2),
        CompatibilityArea(name: "Tara", points: 1.5, most: 3),
        CompatibilityArea(name: "Yoni", points: 3, most: 4),
        CompatibilityArea(name: "Graha Maitri", points: 5, most: 5),
        CompatibilityArea(name: "Gana", points: 6, most: 6),
        CompatibilityArea(name: "Bhakoot", points: 7, most: 7),
        CompatibilityArea(name: "Nadi", points: 0, most: 8)
    ]

    /// The table's rows: each area, then the total, which the table highlights.
    static var compatibilityRows: [DataTable.Row] {
        let total = compatibilityAreas.reduce(0) { $0 + $1.points }
        let most = compatibilityAreas.reduce(0) { $0 + $1.most }
        let areas = compatibilityAreas.map { area in
            DataTable.Row(
                id: area.name,
                header: Text(verbatim: area.name),
                cells: [Text(area.points, format: .number), Text(area.most, format: .number)]
            )
        }
        return areas + [
            DataTable.Row(
                id: "total",
                header: Text(verbatim: "Total"),
                cells: [Text(total, format: .number), Text(most, format: .number)]
            )
        ]
    }

    /// The total's row in the table, which the table highlights: the last.
    static var compatibilityTotalRow: Int {
        compatibilityAreas.count
    }

    /// How many contacts the person using the app may view each month.
    static let contactViewsPerMonth = 30

    /// The reasons a report offers.
    static let reportReasons = [
        ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile")),
        ReportForm.Reason(id: "photos", title: Text(verbatim: "Inappropriate photos")),
        ReportForm.Reason(id: "money", title: Text(verbatim: "Asking for money")),
        ReportForm.Reason(id: "harassment", title: Text(verbatim: "Harassment")),
        ReportForm.Reason(id: "other", title: Text(verbatim: "Something else"))
    ]
}
