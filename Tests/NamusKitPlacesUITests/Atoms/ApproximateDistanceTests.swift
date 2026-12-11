import Foundation
import NamusKitPlaces
import Testing
@testable import NamusKitPlacesUI

@Suite("A distance shown honestly")
struct DistanceDisplayTests {
    func meters(_ measurement: Measurement<UnitLength>?) -> Double? {
        measurement?.converted(to: .meters).value
    }

    @Test("An exact distance shows rounded, over a floor of 1 km")
    func exact() {
        let shown = DistanceDisplay(.meters(347), precision: .exact)
        #expect(meters(shown.distance) == 350)
        #expect(meters(shown.floor) == 1_000)
        #expect(shown.isBelowFloor)
        #expect(meters(shown.summaryDistance) == 350)
    }

    @Test("A distance under the precision's smallest step shows as none, so the text says only \"Less than\"")
    func underTheStep() {
        let exact = DistanceDisplay(.meters(4), precision: .exact)
        #expect(meters(exact.distance) == 0)
        let neighborhood = DistanceDisplay(.meters(300), precision: .neighborhood)
        #expect(meters(neighborhood.distance) == 0)
        #expect(meters(neighborhood.floor) == 1_000)
        #expect(meters(neighborhood.summaryDistance) == 0)
    }

    @Test("A district's distance floors at 5 km, and a summary shows none under it rather than claim under 1 km")
    func district() {
        let near = DistanceDisplay(.kilometers(3), precision: .district)
        #expect(meters(near.distance) == 0)
        #expect(meters(near.floor) == 5_000)
        #expect(near.isBelowFloor)
        #expect(near.summaryDistance == nil)

        let far = DistanceDisplay(.meters(12_300), precision: .district)
        #expect(meters(far.distance) == 10_000)
        #expect(!far.isBelowFloor)
        #expect(meters(far.summaryDistance) == 10_000)
    }

    @Test("A neighbourhood's distance is never finer than a kilometre")
    func neighborhood() {
        #expect(meters(DistanceDisplay(.meters(2_345), precision: .neighborhood).distance) == 2_000)
        #expect(meters(DistanceDisplay(.meters(2_345), precision: .exact).distance) == 2_300)
    }

    @Test("A distance that isn't a number, or is negative, shows as under the floor")
    func notANumber() {
        #expect(meters(DistanceDisplay(.meters(.nan), precision: .exact).distance) == 0)
        #expect(meters(DistanceDisplay(.meters(-50), precision: .exact).distance) == 0)
    }

    @Test("Between two coordinates is the distance between them")
    func betweenCoordinates() {
        let direct = DistanceDisplay(Spot.home.distance(to: Spot.cafe), precision: .neighborhood)
        #expect(DistanceDisplay(between: Spot.home, and: Spot.cafe, precision: .neighborhood) == direct)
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
}
