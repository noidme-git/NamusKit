import Foundation
import NamusKitPlaces
import Testing
@testable import NamusKitPlacesUI

@Suite("A distance shown honestly")
struct ApproximateDistanceTests {
    func meters(_ measurement: Measurement<UnitLength>?) -> Double? {
        measurement?.converted(to: .meters).value
    }

    @Test("An exact distance shows rounded, over a floor of 1 km")
    func exact() {
        let shown = ApproximateDistance(.meters(347), precision: .exact)
        #expect(meters(shown.distance) == 350)
        #expect(meters(shown.floor) == 1_000)
        #expect(shown.isBelowFloor)
        #expect(meters(shown.summaryDistance) == 350)
    }

    @Test("A distance under the precision's smallest step shows as none, so the text says only \"Less than\"")
    func underTheStep() {
        let exact = ApproximateDistance(.meters(4), precision: .exact)
        #expect(meters(exact.distance) == 0)
        let neighborhood = ApproximateDistance(.meters(300), precision: .neighborhood)
        #expect(meters(neighborhood.distance) == 0)
        #expect(meters(neighborhood.floor) == 1_000)
        #expect(meters(neighborhood.summaryDistance) == 0)
    }

    @Test("A district's distance floors at 5 km, and a summary shows none under it rather than claim under 1 km")
    func district() {
        let near = ApproximateDistance(.kilometers(3), precision: .district)
        #expect(meters(near.distance) == 0)
        #expect(meters(near.floor) == 5_000)
        #expect(near.isBelowFloor)
        #expect(near.summaryDistance == nil)

        let far = ApproximateDistance(.meters(12_300), precision: .district)
        #expect(meters(far.distance) == 10_000)
        #expect(!far.isBelowFloor)
        #expect(meters(far.summaryDistance) == 10_000)
    }

    @Test("A neighbourhood's distance is never finer than a kilometre")
    func neighborhood() {
        #expect(meters(ApproximateDistance(.meters(2_345), precision: .neighborhood).distance) == 2_000)
        #expect(meters(ApproximateDistance(.meters(2_345), precision: .exact).distance) == 2_300)
    }

    @Test("A distance that isn't a number, or is negative, shows as under the floor")
    func notANumber() {
        #expect(meters(ApproximateDistance(.meters(.nan), precision: .exact).distance) == 0)
        #expect(meters(ApproximateDistance(.meters(-50), precision: .exact).distance) == 0)
    }

    @Test("Between two coordinates is the distance between them")
    func betweenCoordinates() {
        let direct = ApproximateDistance(Spot.home.distance(to: Spot.cafe), precision: .neighborhood)
        #expect(ApproximateDistance(between: Spot.home, and: Spot.cafe, precision: .neighborhood) == direct)
    }

    @Test("Precisions order from exact to a district", arguments: [
        (LocationPrecision.district, LocationPrecision.neighborhood, true),
        (.district, .exact, true),
        (.neighborhood, .exact, true),
        (.exact, .district, false),
        (.neighborhood, .neighborhood, false)
    ])
    func coarser(_ precision: LocationPrecision, _ other: LocationPrecision, _ isCoarser: Bool) {
        #expect(precision.isCoarser(than: other) == isCoarser)
    }

    @Test("A location measured roughly rounds as coarsely as its accuracy, whatever precision was asked for")
    func roughLocation() {
        let date = Date(timeIntervalSince1970: 1_767_225_600)
        let rough = location(Spot.home, accuracy: .kilometers(3), at: date)
        let district = ApproximateDistance(between: Spot.home, and: Spot.farAway, precision: .district)
        #expect(ApproximateDistance(from: rough, to: Spot.farAway, precision: .exact) == district)
        let fine = location(Spot.home, accuracy: .meters(10), at: date)
        let exact = ApproximateDistance(between: Spot.home, and: Spot.farAway, precision: .exact)
        #expect(ApproximateDistance(from: fine, to: Spot.farAway, precision: .exact) == exact)
        #expect(ApproximateDistance(from: fine, to: Spot.farAway, precision: .district) == district)
    }

    @Test("The precision an accuracy supports, and a coarsened location supports its own", arguments: [
        (Distance.meters(10), LocationPrecision.exact),
        (.meters(100), .exact),
        (.meters(400), .neighborhood),
        (.kilometers(1), .neighborhood),
        (.kilometers(3), .district),
        (.meters(.nan), .district)
    ])
    func supported(_ accuracy: Distance, _ expected: LocationPrecision) {
        #expect(LocationPrecision(supportedBy: accuracy) == expected)
    }

    @Test("A coarsened location supports its own precision", arguments: [
        LocationPrecision.exact, .neighborhood, .district
    ])
    func coarsenedSupportsItsOwn(_ precision: LocationPrecision) {
        let measured = location(Spot.home, at: Date(timeIntervalSince1970: 1_767_225_600))
        #expect(LocationPrecision(supportedBy: measured.coarsened(to: precision).accuracy) == precision)
    }
}
