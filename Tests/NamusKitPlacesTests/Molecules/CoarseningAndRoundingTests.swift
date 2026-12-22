import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Coarse locations and rounded distances")
struct CoarseningAndRoundingTests {
    // MARK: Coarsening

    @Test("An exact location stays as it is")
    func exactStays() {
        let measured = location(Places.station, accuracy: 7, at: testStartDate)
        #expect(measured.coarsened(to: .exact) == measured)
        #expect(LocationPrecision.exact.coarsen(measured, after: nil) == measured)
    }

    @Test("A coarse location is its cell's centre, with an accuracy that covers the cell", arguments: [
        LocationPrecision.neighborhood, .district
    ])
    func coarseSnapsToTheCell(precision: LocationPrecision) throws {
        let length = try #require(precision.geohashLength)
        let measured = location(Places.square, accuracy: 5, at: testStartDate)
        let coarse = measured.coarsened(to: precision)
        let cell = Geohash(Places.square, length: length)
        #expect(coarse.coordinate == cell.center)
        #expect(coarse.date == measured.date)
        let bounds = cell.bounds
        for corner in [
            coordinate(bounds.north, bounds.east), coordinate(bounds.north, bounds.west),
            coordinate(bounds.south, bounds.east), coordinate(bounds.south, bounds.west)
        ] {
            #expect(coarse.coordinate.distance(to: corner) <= coarse.accuracy)
        }
    }

    @Test("Every location in a cell coarsens to the same coordinate, so none tells where in the cell it was")
    func coarseHidesThePositionInTheCell() {
        var random = SeededRandomNumberGenerator(seed: 31)
        let cell = Geohash(Places.square, length: 6)
        let bounds = cell.bounds
        let coordinates = Set((0..<200).map { _ in
            let point = coordinate(
                .random(in: bounds.south..<bounds.north, using: &random),
                .random(in: bounds.west..<bounds.east, using: &random)
            )
            return location(point, at: testStartDate).coarsened(to: .neighborhood).coordinate
        })
        #expect(coordinates == [cell.center])
    }

    @Test("A rough location's accuracy is rounded up to the cell's, doubled, never kept as measured")
    func roughAccuracyIsRoundedUp() {
        let cellAccuracy = location(Places.square, accuracy: 1, at: testStartDate).coarsened(to: .neighborhood).accuracy
        let rough = location(Places.square, accuracy: 6_123.4, at: testStartDate).coarsened(to: .neighborhood)
        let rougher = location(Places.square, accuracy: 7_000, at: testStartDate).coarsened(to: .neighborhood)
        #expect(rough.accuracy == rougher.accuracy)
        #expect(rough.accuracy >= .meters(7_000))
        #expect(rough.accuracy != .meters(6_123.4))
        let steps = (0..<12).map { cellAccuracy * Double(1 << $0) }
        #expect(steps.contains(rough.accuracy))
    }

    @Test("A coarse accuracy is the step doubled until it covers the measured one", arguments: [
        (0.0, 100.0), (100, 100), (100.5, 200), (399, 400), (401, 800)
    ])
    func accuracySteps(measured: Double, expected: Double) {
        #expect(Location.accuracy(covering: .meters(measured), inStepsOf: .meters(100)) == .meters(expected))
    }

    @Test("A location as rough as the Earth is wide coarsens to an accuracy no wider than the Earth", arguments: [
        LocationPrecision.neighborhood, .district
    ])
    func roughestAccuracyStaysOnTheEarth(precision: LocationPrecision) {
        // Half the Earth's circumference is about 20,015 km: a circle that wide covers it all.
        let roughest = location(Places.square, accuracy: 20_000_000, at: testStartDate)
        for coarse in [roughest.coarsened(to: precision), precision.coarsen(roughest, after: nil)] {
            #expect(coarse.accuracy >= .kilometers(20_000))
            #expect(coarse.accuracy <= .kilometers(20_016))
        }
    }

    @Test("Near the edge of the cell shared last, a share stays in that cell; well past it, it moves on")
    func shareStaysInItsCellNearTheEdge() throws {
        let precision = LocationPrecision.neighborhood
        let cell = Geohash(Places.square, length: 6)
        let bounds = cell.bounds
        let first = precision.coarsen(location(cell.center, at: testStartDate), after: nil)
        #expect(first.coordinate == cell.center)

        // Just over the eastern edge, by a tenth of the cell: still the first cell.
        let justOver = coordinate(cell.center.latitude, bounds.east + bounds.width * 0.1)
        #expect(cell.contains(justOver) == false)
        let near = precision.coarsen(location(justOver, at: testStartDate), after: first)
        #expect(near.coordinate == cell.center)

        // Past the margin, by half a cell: the next cell east.
        let wellOver = coordinate(cell.center.latitude, bounds.east + bounds.width * 0.5)
        let far = precision.coarsen(location(wellOver, at: testStartDate), after: first)
        #expect(far.coordinate == Geohash(wellOver, length: 6).center)
        #expect(far.coordinate == cell.neighbor(.east)?.center)
    }

    @Test("A share's coarse locations all have the same accuracy, inside the cell or just past its edge")
    func shareAccuracyDoesNotTellTheEdge() {
        let precision = LocationPrecision.district
        let cell = Geohash(Places.square, length: 5)
        let bounds = cell.bounds
        let first = precision.coarsen(location(cell.center, accuracy: 5, at: testStartDate), after: nil)
        let nearby = location(cell.center.moved(north: 100), accuracy: 5, at: testStartDate)
        let inside = precision.coarsen(nearby, after: first)
        let pastEdge = coordinate(bounds.north + bounds.height * 0.2, cell.center.longitude)
        let beyond = precision.coarsen(location(pastEdge, accuracy: 5, at: testStartDate), after: first)
        #expect(inside.coordinate == first.coordinate)
        #expect(beyond.coordinate == first.coordinate)
        #expect(inside.accuracy == first.accuracy)
        #expect(beyond.accuracy == first.accuracy)
        #expect(beyond.coordinate.distance(to: pastEdge) <= beyond.accuracy)
    }

    @Test("Each precision snaps to its own cell length")
    func precisionLengths() {
        #expect(LocationPrecision.exact.geohashLength == nil)
        #expect(LocationPrecision.neighborhood.geohashLength == 6)
        #expect(LocationPrecision.district.geohashLength == 5)
    }

    // MARK: Rounding

    @Test("A distance below the precision's smallest step is shown as less than it", arguments: [
        (0.0, LocationPrecision.exact, 10.0),
        (9.9, .exact, 10),
        (0, .neighborhood, 1_000),
        (999, .neighborhood, 1_000),
        (4_999, .district, 5_000),
        (-20, .district, 5_000),
        (.nan, .exact, 10)
    ])
    func lessThan(meters: Double, precision: LocationPrecision, bound: Double) {
        #expect(Distance.meters(meters).rounded(for: precision) == .lessThan(.meters(bound)))
    }

    @Test("A longer distance is rounded to a step that grows with it, and never finer than the precision", arguments: [
        (10.0, LocationPrecision.exact, 10.0),
        (123, .exact, 120),
        (987, .exact, 990),
        (1_234, .exact, 1_200),
        (12_345, .exact, 12_000),
        (123_456, .exact, 120_000),
        (1_000, .neighborhood, 1_000),
        (1_499, .neighborhood, 1_000),
        (1_500, .neighborhood, 2_000),
        (12_345, .neighborhood, 12_000),
        (5_000, .district, 5_000),
        (7_400, .district, 5_000),
        (7_600, .district, 10_000),
        (23_000, .district, 25_000),
        (123_456, .district, 120_000)
    ])
    func about(meters: Double, precision: LocationPrecision, shown: Double) {
        #expect(Distance.meters(meters).rounded(for: precision) == .about(.meters(shown)))
    }

    @Test("A rounded distance is never shown finer than the precision, and never as zero")
    func roundingProperties() {
        var random = SeededRandomNumberGenerator(seed: 41)
        for _ in 0..<2_000 {
            let meters = Double.random(in: 0...500_000, using: &random)
            for precision in LocationPrecision.allCases {
                let shown = Distance.meters(meters).rounded(for: precision)
                let step = Distance.smallestStep(for: precision).meters
                #expect(shown.distance.meters >= step)
                let multiple = shown.distance.meters / step
                #expect(abs(multiple - multiple.rounded()) < 1e-9)
                if case .about(let distance) = shown {
                    let tolerance = max(step, Distance.step(forMeters: meters)) / 2
                    #expect(abs(distance.meters - meters) <= tolerance + 1e-9)
                }
            }
        }
    }

    @Test("The value shown is the bound or the rounded distance")
    func shownDistance() {
        #expect(RoundedDistance.lessThan(.kilometers(1)).distance == .kilometers(1))
        #expect(RoundedDistance.about(.meters(120)).distance == .meters(120))
    }
}
