import Foundation
@testable import NamusKitMesh
import Testing

@Suite struct RadioLinkTableTests {
    @Test func aDeviceLinkedInBothRolesHasTwoLinks() throws {
        var table = RadioLinkTable<Int>()
        let asCentralOpened = table.open(.central, to: 7)
        let asCentral = try #require(asCentralOpened)
        let asPeripheralOpened = table.open(.peripheral, to: 7)
        let asPeripheral = try #require(asPeripheralOpened)
        #expect(asCentral != asPeripheral)
        #expect(table.count == 2)
        #expect(table.endpoint(of: asCentral) == .init(role: .central, device: 7))
        #expect(table.endpoint(of: asPeripheral) == .init(role: .peripheral, device: 7))
        #expect(table.link(.central, to: 7) == asCentral)
        #expect(table.link(.peripheral, to: 7) == asPeripheral)
    }

    @Test func closingOneRoleLeavesTheOtherOpen() throws {
        var table = RadioLinkTable<Int>()
        let asCentralOpened = table.open(.central, to: 7)
        let asCentral = try #require(asCentralOpened)
        let asPeripheralOpened = table.open(.peripheral, to: 7)
        let asPeripheral = try #require(asPeripheralOpened)
        let closed = table.close(.peripheral, to: 7)
        #expect(closed == asPeripheral)
        #expect(table.endpoint(of: asPeripheral) == nil)
        #expect(table.link(.central, to: 7) == asCentral)
        let closedAgain = table.close(.peripheral, to: 7)
        #expect(closedAgain == nil, "closed already")
    }

    @Test func aLinkOpenAlreadyIsNotOpenedTwice() {
        var table = RadioLinkTable<Int>()
        _ = table.open(.central, to: 1)
        let openedAgain = table.open(.central, to: 1)
        #expect(openedAgain == nil)
        #expect(table.count(in: .central) == 1)
        #expect(table.count(in: .peripheral) == 0)
    }

    @Test func aLinkOpenedAgainGetsANewID() throws {
        var table = RadioLinkTable<Int>()
        let firstOpened = table.open(.central, to: 1)
        let first = try #require(firstOpened)
        _ = table.close(.central, to: 1)
        let secondOpened = table.open(.central, to: 1)
        let second = try #require(secondOpened)
        #expect(first != second)
    }

    @Test func removingAllClosesEveryLink() throws {
        var table = RadioLinkTable<Int>()
        let oneOpened = table.open(.central, to: 1)
        let one = try #require(oneOpened)
        let otherOpened = table.open(.peripheral, to: 2)
        let other = try #require(otherOpened)
        let removed = table.removeAll()
        #expect(Set(removed) == [one, other])
        #expect(table.count == 0)
        #expect(table.endpoint(of: one) == nil)
    }
}
