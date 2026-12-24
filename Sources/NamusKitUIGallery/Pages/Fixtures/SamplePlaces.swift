import Foundation
import NamusKitUI

/// One of the made-up places on the place picker: its name, its address, how far it is from the person, and its
/// symbol.
struct SamplePlace: Sendable, Equatable, Identifiable {
    /// The place's identifier.
    let id: String
    /// What it's called.
    let name: String
    /// Where it is, in a line.
    let address: String
    /// How far it is from the person, in metres.
    let metres: Double
    /// The SF Symbol of its kind.
    let systemImage: String

    /// How far it is from the person.
    var distance: Measurement<UnitLength> {
        Measurement(value: metres, unit: .meters)
    }
}

/// Made-up places around the book fair the messenger's samples meet at: where the person is, the places nearby, and
/// two further off that only a search finds. Every name and address in it is invented.
enum SamplePlaces {
    /// Where the person is now.
    static let here = SamplePlace(
        id: "here", name: "Current location", address: "Fair grounds, east side", metres: 0,
        systemImage: "location.fill"
    )

    /// The places nearby, the nearest first.
    static let nearby = [
        SamplePlace(
            id: "p-hall", name: "Hall 4 entrance", address: "Fair grounds, east side", metres: 180,
            systemImage: "building.columns"
        ),
        SamplePlace(
            id: "p-chai", name: "Chai corner", address: "Lane 3, by the fair", metres: 350,
            systemImage: "cup.and.saucer"
        ),
        SamplePlace(id: "p-bus", name: "Gate Road bus stop", address: "Gate Road", metres: 600, systemImage: "bus"),
        SamplePlace(id: "p-park", name: "Riverside park", address: "Ferry Lane", metres: 1_200, systemImage: "tree")
    ]

    /// Places further off, which only a search finds.
    static let elsewhere = [
        SamplePlace(
            id: "p-library", name: "City library", address: "Market Street", metres: 2_400,
            systemImage: "books.vertical"
        ),
        SamplePlace(
            id: "p-library-cafe", name: "Library café", address: "Station Road", metres: 3_100,
            systemImage: "cup.and.saucer"
        )
    ]
}
