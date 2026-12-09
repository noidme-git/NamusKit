import Foundation
@testable import NamusKitMesh
import Testing

@Suite struct DatagramTests {
    @Test func aPacketThatFitsGoesWhole() throws {
        let packet = Data.pattern(count: 100)
        let datagrams = try #require(Datagram.split(packet, maximumLength: 102, setID: 1))
        #expect(datagrams.count == 1)
        #expect(Datagram(decoding: datagrams[0]) == .packet(packet))
    }

    @Test(arguments: [20, 23, 100, 185, 512])
    func aLongPacketIsSplitIntoDatagramsTheLinkCarries(maximumLength: Int) throws {
        let packet = Data.pattern(count: 3_000)
        let datagrams = try #require(Datagram.split(packet, maximumLength: maximumLength, setID: 7))
        #expect(datagrams.count > 1)
        #expect(datagrams.allSatisfy { $0.count <= maximumLength })
        var joined = Data()
        for (index, datagram) in datagrams.enumerated() {
            guard case .fragment(let fragment) = Datagram(decoding: datagram) else {
                Issue.record("Not a fragment")
                return
            }
            #expect(fragment.setID == 7)
            #expect(fragment.index == index)
            #expect(fragment.count == datagrams.count)
            joined.append(fragment.piece)
        }
        #expect(joined == packet)
    }

    @Test func aLinkTooShortForAFragmentCarriesNothingLong() {
        #expect(Datagram.split(.pattern(count: 100), maximumLength: Datagram.fragmentHeaderLength, setID: 1) == nil)
    }

    @Test func aPacketNeedingMoreFragmentsThanACountSaysIsRefused() {
        let packet = Data.pattern(count: Int(UInt16.max) + 1)
        #expect(Datagram.split(packet, maximumLength: Datagram.fragmentHeaderLength + 1, setID: 1) == nil)
    }

    @Test func malformedDatagramsDoNotRead() {
        let fragment = Datagram.fragment(.init(setID: 1, index: 0, count: 2, piece: Data([1]))).encoded()
        #expect(Datagram(decoding: fragment) != nil)
        #expect(Datagram(decoding: Data()) == nil)
        var otherVersion = fragment
        otherVersion[0] = 2
        #expect(Datagram(decoding: otherVersion) == nil)
        var unknownType = fragment
        unknownType[1] = 9
        #expect(Datagram(decoding: unknownType) == nil)
        func encoded(index: Int, count: Int, piece: Data) -> Data {
            Datagram.fragment(.init(setID: 1, index: index, count: count, piece: piece)).encoded()
        }
        #expect(Datagram(decoding: encoded(index: 0, count: 1, piece: Data([1]))) == nil, "a set of one")
        #expect(Datagram(decoding: encoded(index: 2, count: 2, piece: Data([1]))) == nil, "an index past the count")
        #expect(Datagram(decoding: encoded(index: 0, count: 2, piece: Data())) == nil, "an empty piece")
        #expect(Datagram(decoding: fragment.prefix(10)) == nil, "a truncated header")
    }
}

@Suite struct ReassemblyTests {
    let link = Mesh.LinkID.random()

    func fragments(of packet: Data, pieceLength: Int, setID: UInt64 = 1) -> [Datagram.Fragment] {
        let maximumLength = pieceLength + Datagram.fragmentHeaderLength
        let datagrams = Datagram.split(packet, maximumLength: maximumLength, setID: setID) ?? []
        return datagrams.compactMap {
            guard case .fragment(let fragment) = Datagram(decoding: $0) else { return nil }
            return fragment
        }
    }

    @Test func fragmentsInAnyOrderMakeThePacket() {
        var reassembly = Reassembly(maximumPacketLength: 10_000, timeout: .seconds(30))
        let packet = Data.pattern(count: 1_000)
        let pieces = fragments(of: packet, pieceLength: 90)
        var result: Data?
        for fragment in pieces.reversed() {
            #expect(result == nil)
            result = reassembly.add(fragment, over: link, at: .zero)
        }
        #expect(result == packet)
        #expect(reassembly.count == 0)
    }

    @Test func aRepeatedFragmentReplacesItsCopyAndDoesNotCountAsProgress() {
        var reassembly = Reassembly(maximumPacketLength: 250, timeout: .seconds(30))
        let packet = Data.pattern(count: 240)
        let pieces = fragments(of: packet, pieceLength: 100)
        #expect(pieces.count == 3)
        let packet1 = reassembly.add(pieces[0], over: link, at: .zero)
        #expect(packet1 == nil)
        // Repeats near the limit don't push the packet over it, nor keep it alive.
        for second in 1 ... 40 {
            let packet2 = reassembly.add(pieces[0], over: link, at: .seconds(second / 2))
            #expect(packet2 == nil)
        }
        let dropped = reassembly.removeExpired(at: .seconds(30))
        #expect(dropped == 1)
    }

    @Test func aPacketWhoseFragmentsStopIsDroppedAfterTheTimeout() {
        var reassembly = Reassembly(maximumPacketLength: 10_000, timeout: .seconds(30))
        let pieces = fragments(of: .pattern(count: 500), pieceLength: 100)
        _ = reassembly.add(pieces[0], over: link, at: .zero)
        _ = reassembly.add(pieces[1], over: link, at: .seconds(20))
        #expect(reassembly.nextDeadline == .seconds(50), "the timeout runs from the last new fragment")
        let dropped1 = reassembly.removeExpired(at: .seconds(49))
        #expect(dropped1 == 0)
        let dropped2 = reassembly.removeExpired(at: .seconds(50))
        #expect(dropped2 == 1)
        #expect(reassembly.nextDeadline == nil)
        let packet = reassembly.add(pieces[2], over: link, at: .seconds(51))
        #expect(packet == nil, "the rest starts again")
    }

    @Test func fragmentsDisagreeingOnTheCountDropThePacket() {
        var reassembly = Reassembly(maximumPacketLength: 10_000, timeout: .seconds(30))
        _ = reassembly.add(.init(setID: 1, index: 0, count: 3, piece: Data([1])), over: link, at: .zero)
        _ = reassembly.add(.init(setID: 1, index: 1, count: 2, piece: Data([2])), over: link, at: .zero)
        #expect(reassembly.count == 0)
    }

    @Test func aPacketGrowingPastTheMaximumIsDropped() {
        var reassembly = Reassembly(maximumPacketLength: 150, timeout: .seconds(30))
        _ = reassembly.add(.init(setID: 1, index: 0, count: 3, piece: .pattern(count: 100)), over: link, at: .zero)
        let secondPiece = Datagram.Fragment(setID: 1, index: 1, count: 3, piece: .pattern(count: 100))
        let packet1 = reassembly.add(secondPiece, over: link, at: .zero)
        #expect(packet1 == nil)
        #expect(reassembly.count == 0)
        let packet2 = reassembly.add(.init(setID: 2, index: 0, count: 151, piece: Data([1])), over: link, at: .zero)
        #expect(packet2 == nil)
        #expect(reassembly.count == 0, "a count above the maximum length can't be honest")
    }

    @Test func setsOnDifferentLinksDoNotMix() {
        var reassembly = Reassembly(maximumPacketLength: 10_000, timeout: .seconds(30))
        let other = Mesh.LinkID.random()
        let first = fragments(of: .pattern(count: 200), pieceLength: 100, setID: 5)
        let second = fragments(of: Data(repeating: 9, count: 200), pieceLength: 100, setID: 5)
        let packet1 = reassembly.add(first[0], over: link, at: .zero)
        #expect(packet1 == nil)
        let packet2 = reassembly.add(second[1], over: other, at: .zero)
        #expect(packet2 == nil)
        let packet3 = reassembly.add(first[1], over: link, at: .zero)
        #expect(packet3 == .pattern(count: 200))
        let packet4 = reassembly.add(second[0], over: other, at: .zero)
        #expect(packet4 == Data(repeating: 9, count: 200))
    }

    @Test func aLinkHoldsAFewPacketsAtOnceDroppingTheStalest() {
        var reassembly = Reassembly(maximumPacketLength: 10_000, timeout: .seconds(30))
        for setID in 0 ..< UInt64(Reassembly.maximumSetsPerLink) {
            let fragment = Datagram.Fragment(setID: setID, index: 0, count: 2, piece: Data([1]))
            _ = reassembly.add(fragment, over: link, at: .seconds(Int64(setID)))
        }
        #expect(reassembly.count == Reassembly.maximumSetsPerLink)
        _ = reassembly.add(.init(setID: 99, index: 0, count: 2, piece: Data([1])), over: link, at: .seconds(10))
        #expect(reassembly.count == Reassembly.maximumSetsPerLink)
        let packet = reassembly.add(.init(setID: 0, index: 1, count: 2, piece: Data([2])), over: link, at: .seconds(11))
        #expect(packet == nil,
                "the stalest set went")
        _ = reassembly.add(.init(setID: 1, index: 0, count: 2, piece: Data([1])), over: .random(), at: .seconds(11))
        reassembly.removeAll(over: link)
        #expect(reassembly.count == 1, "only the other link's set is left")
    }
}
