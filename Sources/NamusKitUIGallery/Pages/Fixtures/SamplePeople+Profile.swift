import Foundation
import NamusKitUI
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

/// A person's horoscope, as their profile tells it: their moon sign and birth star, shown to everyone; and their time
/// and place of birth, kept back until asked for.
struct SampleHoroscope: Sendable, Equatable {
    /// Their moon sign.
    let moonSign: String
    /// Their birth star.
    let star: String
    /// When they were born, in words.
    let birthTime: String
    /// Where they were born.
    let birthPlace: String
}

/// One of a person's highlights, keyed by what it says, so it keeps its identity on their profile whichever of the
/// others they have.
struct SampleHighlight: Identifiable {
    /// What a highlight says.
    enum Kind: Hashable {
        /// Who made the profile, where it isn't the person.
        case createdBy
        /// That they joined in the last week.
        case newHere
    }

    /// What it says: its identity.
    let id: Kind
    /// The highlight, as a card and the profile's header show it.
    let highlight: Highlight
}

/// What a whole profile shows besides the person's own words: the table of how two people match, the contact
/// views a month allows, and the reasons a report offers.
extension SamplePeople {
    /// The columns of the table of how two people match: each area, the points it gives, and the most it can.
    static let compatibilityColumns = [
        DataTable.Column(id: "area", title: Text(verbatim: "Area")),
        DataTable.Column(id: "points", title: Text(verbatim: "Points")),
        DataTable.Column(id: "most", title: Text(verbatim: "Out of"))
    ]

    /// One area two people are matched in: its name, and the most points it gives.
    struct CompatibilityArea {
        /// The area's name.
        let name: String
        /// The most points it gives.
        let most: Double
    }

    /// The areas two people are matched in, in the table's order: made up for the samples, 36 points in all.
    static let compatibilityAreas = [
        CompatibilityArea(name: "Values", most: 1),
        CompatibilityArea(name: "Lifestyle", most: 2),
        CompatibilityArea(name: "Family plans", most: 3),
        CompatibilityArea(name: "Interests", most: 4),
        CompatibilityArea(name: "Temperament", most: 5),
        CompatibilityArea(name: "Communication", most: 6),
        CompatibilityArea(name: "Finances", most: 7),
        CompatibilityArea(name: "Health", most: 8)
    ]

    /// The total's row in the table, which the table highlights: the last.
    static var compatibilityTotalRow: Int {
        compatibilityAreas.count
    }

    /// How many contacts the person using the app may view each month.
    static let contactViewsPerMonth = 30

    /// The reasons a report offers; "Something else" asks for details.
    static let reportReasons = [
        ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile")),
        ReportForm.Reason(id: "photos", title: Text(verbatim: "Inappropriate photos")),
        ReportForm.Reason(id: "money", title: Text(verbatim: "Asking for money")),
        ReportForm.Reason(id: "harassment", title: Text(verbatim: "Harassment")),
        ReportForm.Reason(id: "other", title: Text(verbatim: "Something else"), requiresDetails: true)
    ]
}
