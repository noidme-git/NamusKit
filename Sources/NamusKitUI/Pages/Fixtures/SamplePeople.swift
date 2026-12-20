import Foundation
import SwiftUI

/// A person's family, as their profile tells it: their parents' work, shown to everyone, then their siblings and the
/// family's home town, kept back until the person viewing asks and is let.
struct SampleFamily: Sendable, Equatable {
    /// What their father does, or did.
    let father: String
    /// What their mother does, or did.
    let mother: String
    /// Their brothers and sisters.
    let siblings: String
    /// The town the family comes from.
    let homeTown: String
}

/// A person's horoscope, as their profile tells it: their moon sign and birth star, shown to everyone; their time and
/// place of birth, kept back until asked for; and the points their horoscope and the viewer's match in.
struct SampleHoroscope: Sendable, Equatable {
    /// Their moon sign.
    let moonSign: String
    /// Their birth star.
    let star: String
    /// When they were born, in words.
    let birthTime: String
    /// Where they were born.
    let birthPlace: String
    /// The points the two horoscopes match in, in each of ``SamplePeople/compatibilityAreas``, as an app's own rules
    /// worked them out; the kit only shows them.
    let matchPoints: [Double]
}

/// One of the made-up people on the people's pages: who they are, what they share about themselves, and which of their
/// photos wait until the person viewing may see them.
struct SampleProfile: Sendable, Equatable, Identifiable {
    /// How a height is written: in the reader's own units for a person's height, such as feet and inches or
    /// centimetres, to the whole unit as people say a height.
    static let heightStyle = Measurement<UnitLength>.FormatStyle(
        width: .abbreviated, usage: .personHeight, numberFormatStyle: .number.precision(.fractionLength(0))
    )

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
    /// How tall they are.
    let height: Measurement<UnitLength>
    /// The language they grew up speaking.
    let motherTongue: String
    /// A line about themselves, in their own words.
    let headline: String
    /// What they like doing, in their order.
    let interests: [String]
    /// Their family, as they tell it.
    let family: SampleFamily
    /// Their horoscope.
    let horoscope: SampleHoroscope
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

    /// Whether the photo at `index` shows as `access` lets it: false for one kept back, and where there's no photo.
    func isPhotoVisible(at index: Int, access: GateState) -> Bool {
        let photos = photos(access: access)
        guard photos.indices.contains(index), case .visible = photos[index] else { return false }
        return true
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
        [Self.fact("phone", "Phone", phone, isShown: isShown), Self.fact("email", "Email", email, isShown: isShown)]
    }

    /// A fact labelled `label`, holding `value` where `isShown`, and otherwise concealed, so a value kept back never
    /// reaches the screen.
    private static func fact(_ id: String, _ label: String, _ value: String, isShown: Bool = true) -> Fact {
        Fact(id: id, label: Text(verbatim: label), value: isShown ? .shown(Text(verbatim: value)) : .concealed)
    }

    /// The facts their profile's About shows: height, the language they grew up speaking, and where they live.
    var basics: [Fact] {
        [
            Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(height, format: Self.heightStyle))),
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
            Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(height, format: Self.heightStyle))),
            Fact(id: "work", label: Text(verbatim: "Work"), value: .shown(Text(verbatim: work))),
            Fact(id: "city", label: Text(verbatim: "Lives in"), value: .shown(Text(verbatim: city)))
        ]
    }

    /// The family part of their profile: their parents' work shown, and their siblings and the family's home town
    /// concealed until `access` lets them, so they never reach the screen before.
    func familyFacts(access: GateState) -> [Fact] {
        let isLet = access == .unlocked
        return [
            Self.fact("father", "Father", family.father),
            Self.fact("mother", "Mother", family.mother),
            Self.fact("siblings", "Siblings", family.siblings, isShown: isLet),
            Self.fact("hometown", "Family's home town", family.homeTown, isShown: isLet)
        ]
    }

    /// The horoscope part of their profile: the signs shown, and the time and place of birth concealed until `access`
    /// lets them.
    func horoscopeFacts(access: GateState) -> [Fact] {
        let isLet = access == .unlocked
        return [
            Self.fact("moonSign", "Moon sign", horoscope.moonSign),
            Self.fact("star", "Birth star", horoscope.star),
            Self.fact("birthTime", "Time of birth", horoscope.birthTime, isShown: isLet),
            Self.fact("birthPlace", "Place of birth", horoscope.birthPlace, isShown: isLet)
        ]
    }

    /// The rows of the table of how their horoscope and the viewer's match: each area with its points and the most it
    /// gives, then the total, which the table highlights.
    var compatibilityRows: [DataTable.Row] {
        let areas = SamplePeople.compatibilityAreas
        let points = areas.indices.map { horoscope.matchPoints.indices.contains($0) ? horoscope.matchPoints[$0] : 0 }
        let rows = zip(areas, points).map { area, points in
            DataTable.Row(
                id: area.name,
                header: Text(verbatim: area.name),
                cells: [Text(points, format: .number), Text(area.most, format: .number)]
            )
        }
        let total = DataTable.Row(
            id: "total",
            header: Text(verbatim: "Total"),
            cells: [Text(points.reduce(0, +), format: .number), Text(areas.reduce(0) { $0 + $1.most }, format: .number)]
        )
        return rows + [total]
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
            height: centimetres(163), motherTongue: "Malayalam",
            headline: "Designs libraries by day, sketches old houses at weekends",
            interests: ["Sketching", "Classical music", "Trekking", "Baking"],
            family: SampleFamily(
                father: "Retired teacher", mother: "Runs a bakery", siblings: "One elder brother", homeTown: "Thrissur"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Taurus", star: "Rohini", birthTime: "6:40 in the morning", birthPlace: "Alappuzha",
                matchPoints: [1, 2, 1.5, 3, 5, 6, 7, 0]
            ),
            verifications: [.photo, .identity], presence: .recentlyActive, kilometres: 12,
            createdBy: "Profile created by her brother", photoCount: 4, hiddenFrom: 1
        ),
        SampleProfile(
            id: "u102", name: "Kabir", age: 31, city: "Pune", work: "Physiotherapist", education: "MPT",
            height: centimetres(180), motherTongue: "Marathi", headline: "Runs before sunrise and cooks after sunset",
            interests: ["Running", "Cooking", "Podcasts"],
            family: SampleFamily(
                father: "Bank manager", mother: "School principal", siblings: "One younger sister", homeTown: "Nashik"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Aries", star: "Ashwini", birthTime: "11:15 at night", birthPlace: "Nashik",
                matchPoints: [1, 1, 3, 2, 4, 6, 0, 8]
            ),
            presence: .online, kilometres: 4, isNew: true
        ),
        SampleProfile(
            id: "u103", name: "Nisha", age: 27, city: "Jaipur", work: "Teacher", education: "B.Ed",
            height: centimetres(160), motherTongue: "Hindi", headline: "Teaches maths and collects board games",
            interests: ["Board games", "Gardening", "Travel"],
            family: SampleFamily(
                father: "Runs a textile shop", mother: "Homemaker", siblings: "Two elder sisters", homeTown: "Ajmer"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Cancer", star: "Pushya", birthTime: "5:20 in the evening", birthPlace: "Ajmer",
                matchPoints: [0, 2, 3, 4, 5, 1, 7, 8]
            ),
            verifications: [.photo, .phone], presence: .recentlyActive, kilometres: 8
        ),
        SampleProfile(
            id: "u104", name: "Arjun", age: 30, city: "Chennai", work: "Marine engineer", education: "B.E.",
            height: centimetres(175), motherTongue: "Tamil", headline: "Home six months a year, and makes them count",
            interests: ["Sailing", "Photography", "Football"],
            family: SampleFamily(
                father: "Retired ship's captain", mother: "Music teacher", siblings: "No siblings", homeTown: "Madurai"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Leo", star: "Magha", birthTime: "4:05 in the morning", birthPlace: "Madurai",
                matchPoints: [1, 2, 1.5, 4, 0.5, 6, 0, 8]
            ),
            verifications: [], kilometres: 18
        ),
        SampleProfile(
            id: "u105", name: "Tanvi", age: 29, city: "Bengaluru", work: "Data analyst", education: "M.Sc",
            height: centimetres(168), motherTongue: "Kannada", headline: "Weekend potter, weekday spreadsheet person",
            interests: ["Pottery", "Cycling", "Jazz"],
            family: SampleFamily(
                father: "Civil engineer", mother: "Doctor", siblings: "One younger brother", homeTown: "Mysuru"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Virgo", star: "Hasta", birthTime: "9:30 in the morning", birthPlace: "Mysuru",
                matchPoints: [1, 0, 3, 3, 5, 6, 7, 0]
            ),
            presence: .online, kilometres: 7, photoCount: 4, hiddenFrom: 2
        ),
        SampleProfile(
            id: "u106", name: "Imran", age: 32, city: "Hyderabad", work: "Chef", education: "Culinary arts",
            height: centimetres(178), motherTongue: "Urdu", headline: "Will judge your chai, kindly",
            interests: ["Food", "Cricket", "Old films"],
            family: SampleFamily(
                father: "Runs a restaurant", mother: "Teaches Urdu", siblings: "Two brothers and a sister",
                homeTown: "Warangal"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Libra", star: "Swati", birthTime: "1:50 in the afternoon", birthPlace: "Warangal",
                matchPoints: [1, 2, 1.5, 2, 4, 0, 7, 8]
            ),
            verifications: [.photo, .identity], presence: .recentlyActive, kilometres: 9
        ),
        SampleProfile(
            id: "u107", name: "Leela", age: 26, city: "Kolkata", work: "Illustrator", education: "BFA",
            height: centimetres(157), motherTongue: "Bengali", headline: "Draws picture books and climbs things",
            interests: ["Drawing", "Bouldering", "Poetry"],
            family: SampleFamily(
                father: "Professor of history", mother: "Translator", siblings: "One elder sister", homeTown: "Siliguri"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Scorpio", star: "Anuradha", birthTime: "7:10 in the evening", birthPlace: "Siliguri",
                matchPoints: [0, 2, 3, 1, 5, 6, 0, 8]
            ),
            kilometres: 25, isNew: true
        ),
        SampleProfile(
            id: "u108", name: "Dhruv", age: 33, city: "Ahmedabad", work: "Doctor", education: "MBBS",
            height: centimetres(183), motherTongue: "Gujarati", headline: "Long shifts, longer walks",
            interests: ["Walking", "Chess", "History"],
            family: SampleFamily(
                father: "Pharmacist", mother: "Runs a tailoring shop", siblings: "One younger brother",
                homeTown: "Vadodara"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Sagittarius", star: "Mula", birthTime: "3:25 in the afternoon", birthPlace: "Vadodara",
                matchPoints: [1, 1, 1.5, 4, 5, 6, 7, 0]
            ),
            verifications: [.identity], kilometres: 30
        ),
        SampleProfile(
            id: "u109", name: "Sana", age: 28, city: "Lucknow", work: "Lawyer", education: "LLB",
            height: centimetres(165), motherTongue: "Hindi", headline: "Argues for a living, agrees over dessert",
            interests: ["Debating", "Desserts", "Swimming"],
            family: SampleFamily(
                father: "Retired judge", mother: "Poet", siblings: "Two younger brothers", homeTown: "Kanpur"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Capricorn", star: "Shravana", birthTime: "8:45 at night", birthPlace: "Kanpur",
                matchPoints: [1, 2, 3, 3, 1, 6, 7, 8]
            ),
            presence: .online, kilometres: 14
        ),
        SampleProfile(
            id: "u110", name: "Rohan", age: 29, city: "Panaji", work: "Marine biologist", education: "M.Sc",
            height: centimetres(173), motherTongue: "Konkani", headline: "Counts sea turtles for work",
            interests: ["Diving", "Guitar", "Surfing"],
            family: SampleFamily(
                father: "Fisheries officer", mother: "Runs a guesthouse", siblings: "One elder brother and a sister",
                homeTown: "Margao"
            ),
            horoscope: SampleHoroscope(
                moonSign: "Pisces", star: "Revati", birthTime: "12:30 in the afternoon", birthPlace: "Margao",
                matchPoints: [1, 2, 0, 4, 5, 6, 0, 8]
            ),
            presence: .recentlyActive, kilometres: 40
        )
    ]

    /// `value` centimetres, as a height is kept.
    private static func centimetres(_ value: Double) -> Measurement<UnitLength> {
        Measurement(value: value, unit: .centimeters)
    }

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

    /// The columns of the table of how two horoscopes match: each area, the points it gives, and the most it can.
    static let compatibilityColumns = [
        DataTable.Column(id: "area", title: Text(verbatim: "Area")),
        DataTable.Column(id: "points", title: Text(verbatim: "Points")),
        DataTable.Column(id: "most", title: Text(verbatim: "Out of"))
    ]

    /// One area two horoscopes are matched in: its name, and the most points it gives.
    struct CompatibilityArea {
        let name: String
        let most: Double
    }

    /// The areas two horoscopes are matched in, in the table's order.
    static let compatibilityAreas = [
        CompatibilityArea(name: "Varna", most: 1),
        CompatibilityArea(name: "Vashya", most: 2),
        CompatibilityArea(name: "Tara", most: 3),
        CompatibilityArea(name: "Yoni", most: 4),
        CompatibilityArea(name: "Graha Maitri", most: 5),
        CompatibilityArea(name: "Gana", most: 6),
        CompatibilityArea(name: "Bhakoot", most: 7),
        CompatibilityArea(name: "Nadi", most: 8)
    ]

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
