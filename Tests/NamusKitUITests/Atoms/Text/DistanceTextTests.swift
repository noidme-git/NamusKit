import Foundation
import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// A distance as it may be shown: whole units in the locale's, rounded down, with a floor, and what VoiceOver reads.
struct DistanceTextTests {
    static let india = Locale(identifier: "en_IN")
    static let unitedStates = Locale(identifier: "en_US")
    static let unitedKingdom = Locale(identifier: "en_GB")
    static let kilometre = Measurement(value: 1, unit: UnitLength.kilometers)

    static func shown(_ kilometres: Double, floor: Measurement<UnitLength> = kilometre, in locale: Locale = india)
        -> ShownDistance? {
        ShownDistance(Measurement(value: kilometres, unit: .kilometers), floor: floor, locale: locale)
    }

    @Test("Whole kilometres, rounded down, and less than the floor below it")
    func kilometres() throws {
        let three = try #require(Self.shown(3.8))
        #expect(three.value == 3 && three.unit == .kilometers && !three.isBelowFloor)
        let near = try #require(Self.shown(0.3))
        #expect(near.value == 1 && near.isBelowFloor)
        let exact = try #require(Self.shown(1))
        #expect(exact.value == 1 && !exact.isBelowFloor)
    }

    @Test("Miles where the locale measures roads in them; the floor is a whole one", arguments: [
        unitedStates, unitedKingdom
    ])
    func miles(locale: Locale) throws {
        #expect(ShownDistance.unit(for: locale) == .miles)
        let shown = try #require(Self.shown(3.8, in: locale))
        #expect(shown.value == 2 && shown.unit == .miles && !shown.isBelowFloor)
        let mile = try #require(Self.shown(2, in: locale))
        #expect(mile.value == 1 && !mile.isBelowFloor)
        let close = try #require(Self.shown(0.5, in: locale))
        #expect(close.value == 1 && close.isBelowFloor)
    }

    @Test("A floor the app sets is rounded up to a whole unit, and at least one")
    func floors() throws {
        let five = Measurement(value: 4.2, unit: UnitLength.kilometers)
        #expect(try #require(Self.shown(4.9, floor: five)).isBelowFloor)
        #expect(try #require(Self.shown(4.9, floor: five)).value == 5)
        #expect(try #require(Self.shown(5.2, floor: five)).value == 5)
        let tiny = Measurement(value: 100, unit: UnitLength.meters)
        #expect(try #require(Self.shown(0.5, floor: tiny)).value == 1)
    }

    @Test("A distance that isn't a number, or is less than zero, isn't shown", arguments: [-1, Double.nan, .infinity])
    func unknown(kilometres: Double) {
        #expect(Self.shown(kilometres) == nil)
        #expect(DistanceFormat.accessibility(nil, locale: Self.india) == .hidden)
    }

    @Test("It shows short units and VoiceOver reads them in full")
    func words() throws {
        let three = try #require(Self.shown(3.8))
        let written = DistanceFormat.words(three, width: .abbreviated, locale: Self.india)
        #expect(written.string(in: Self.india) == "3 km away")
        #expect(DistanceFormat.accessibility(three, locale: Self.india).englishLabel == "3 kilometres away")
        let near = try #require(Self.shown(0.3))
        let shown = DistanceFormat.words(near, width: .abbreviated, locale: Self.india).string(in: Self.india)
        #expect(shown == "Less than 1 km away")
        let miles = try #require(Self.shown(3.8, in: Self.unitedStates))
        let american = DistanceFormat.words(miles, width: .abbreviated, locale: Self.unitedStates)
        #expect(american.string(in: Self.unitedStates) == "2 mi away")
    }
}
