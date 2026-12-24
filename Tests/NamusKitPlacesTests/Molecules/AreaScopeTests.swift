import Foundation
import Testing
@testable import NamusKitPlaces

/// Where a post is filed: a cell and its parents, made from a place or a cell, or read from what someone else sent and
/// checked, and kept as cells alone.
@Suite("Area scopes: a cell and its parents, coarsest first")
struct AreaScopeTests {
    /// The well-known example's cells, by their names.
    static func cells(_ names: String...) -> [Geohash] {
        names.map { Geohash(trusted: $0) }
    }

    @Test("A scope from a place is the chain of the cell it's in, coarsest first, and the same from that cell")
    func chainFromCoordinate() throws {
        let scope = AreaScope(Places.jutland, lengths: 3...6)
        #expect(scope.cells.map(\.rawValue) == ["u4p", "u4pr", "u4pru", "u4pruy"])
        #expect(scope.cell.rawValue == "u4pruy")
        #expect(scope.center == Geohash(trusted: "u4pruy").center)
        let finer = try #require(Geohash(rawValue: "u4pruydqqvj"))
        #expect(AreaScope(finer, lengths: 3...6) == scope)
        #expect(AreaScope(Geohash(trusted: "u4pru"), lengths: 3...6).cells.map(\.rawValue) == ["u4p", "u4pr", "u4pru"])
    }

    @Test("A scope keeps no more of a place than its cells: two places in one cell give equal scopes")
    func keepsOnlyCells() {
        let cell = Geohash(Places.jutland, length: 6)
        let bounds = cell.bounds
        let southWest = coordinate(bounds.south + bounds.height * 0.1, bounds.west + bounds.width * 0.1)
        let northEast = coordinate(bounds.north - bounds.height * 0.1, bounds.east - bounds.width * 0.1)
        #expect(AreaScope(southWest, lengths: 3...6) == AreaScope(northEast, lengths: 3...6))
    }

    @Test("A received chain with two cells of one length is refused")
    func refusesTwoCellsOfOneLength() {
        #expect(AreaScope(cells: Self.cells("u4p", "u4pr", "u4ps")) == nil)
        #expect(AreaScope(cells: Self.cells("u4p", "u4pr", "u4pr", "u4pru")) == nil)
    }

    @Test("A received chain with a cell that isn't a prefix of the finest is refused")
    func refusesNonPrefix() {
        #expect(AreaScope(cells: Self.cells("u4x", "u4pr", "u4pru")) == nil)
        #expect(AreaScope(cells: Self.cells("v", "u4pru")) == nil)
    }

    @Test("A received chain with a cell longer than the maximum is refused")
    func refusesTooLong() {
        let chain = Self.cells("u4p", "u4pr", "u4pru", "u4pruy", "u4pruyd")
        #expect(AreaScope(cells: chain, maximumLength: 6) == nil)
        #expect(AreaScope(cells: chain.dropLast(), maximumLength: 6)?.cell.rawValue == "u4pruy")
        #expect(AreaScope(cells: chain)?.cell.rawValue == "u4pruyd")
    }

    @Test("A received chain with no cells is refused")
    func refusesEmpty() {
        #expect(AreaScope(cells: []) == nil)
    }

    @Test("A single cell is a valid chain, and a received chain is kept coarsest first, gaps and all")
    func singleCellIsAValidChain() throws {
        let single = try #require(AreaScope(cells: Self.cells("u4pru")))
        #expect(single.cells.map(\.rawValue) == ["u4pru"])
        #expect(single.cell.rawValue == "u4pru")
        let shuffled = try #require(AreaScope(cells: Self.cells("u4pruy", "u4p", "u4pru")))
        #expect(shuffled.cells.map(\.rawValue) == ["u4p", "u4pru", "u4pruy"])
    }

    @Test("A scope is encoded as its cells, coarsest first, and a decoded chain is checked")
    func codableAsCells() throws {
        let scope = AreaScope(Places.jutland, lengths: 3...5)
        let encoded = try JSONEncoder().encode(scope)
        #expect(String(decoding: encoded, as: UTF8.self) == #"["u4p","u4pr","u4pru"]"#)
        #expect(try JSONDecoder().decode(AreaScope.self, from: encoded) == scope)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(AreaScope.self, from: Data(#"["u4x","u4pr","u4pru"]"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(AreaScope.self, from: Data("[]".utf8))
        }
    }
}
