import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitMesh
import NamusKitTesting

/// Two nodes joined by hand, Alice's and Bob's, so a test can hold back, reorder, forge or replay single datagrams.
protocol TwoNodeTesting {
    var alice: Identity { get }
    var bob: Identity { get }
    var aliceLink: Mesh.LinkID { get }
    var bobLink: Mesh.LinkID { get }
}

extension TwoNodeTesting {
    func moment(_ elapsed: Duration = .zero) -> Moment {
        Moment(elapsed: elapsed, date: testStartDate.addingTimeInterval(elapsed / .seconds(1)))
    }

    func makeNode(
        _ identity: Identity,
        announcement: Data = Data(),
        policy: Mesh.Policy = .immediateRelays,
        seed: UInt64,
        log: Log = .disabled
    ) -> Node {
        var node = Node(
            identity: identity,
            announcement: announcement,
            policy: policy,
            random: SeededRandomNumberGenerator(seed: seed),
            log: log
        )
        node.start(at: moment())
        return node
    }

    func drain(_ node: inout Node, _ link: Mesh.LinkID) -> [Data] {
        var datagrams: [Data] = []
        while let datagram = node.nextDatagram(for: link) {
            datagrams.append(datagram)
        }
        return datagrams
    }

    /// Hands `datagrams` to `node` as if they came over `link`.
    func deliver(_ datagrams: [Data], to node: inout Node, over link: Mesh.LinkID, at moment: Moment) {
        for datagram in datagrams {
            node.receive(datagram, over: link, at: moment)
        }
    }

    /// Alice and Bob, linked, each knowing the other and proved to be at the other end of the link.
    func linkedPair(policy: Mesh.Policy = .immediateRelays, log: Log = .disabled) -> (Node, Node) {
        var aliceNode = makeNode(alice, announcement: Data("Alice".utf8), policy: policy, seed: 1, log: log)
        var bobNode = makeNode(bob, policy: policy, seed: 2, log: log)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        exchange(&aliceNode, aliceLink, &bobNode, bobLink, at: moment())
        return (aliceNode, bobNode)
    }

    /// Passes datagrams both ways over one link until neither end has any left.
    func exchange(
        _ one: inout Node,
        _ oneLink: Mesh.LinkID,
        _ other: inout Node,
        _ otherLink: Mesh.LinkID,
        at moment: Moment
    ) {
        while true {
            let forth = drain(&one, oneLink)
            deliver(forth, to: &other, over: otherLink, at: moment)
            let back = drain(&other, otherLink)
            deliver(back, to: &one, over: oneLink, at: moment)
            if forth.isEmpty && back.isEmpty { return }
        }
    }

    /// A signed announce from `identity` that claims `peerID`, with a fresh timestamp unless one is given.
    func forgedAnnounce(
        by identity: Identity,
        claiming peerID: PeerID,
        nonce: Data = Data(repeating: 7, count: PeerID.nonceLength),
        id: UInt64 = 999,
        hopCount: UInt8 = 0,
        at moment: Moment
    ) throws -> Data {
        var packet = Packet(
            kind: .announce,
            id: id,
            timestamp: moment.timestamp,
            sender: peerID,
            recipient: nil,
            hopLimit: 7
        )
        packet.hopCount = hopCount
        let content = AnnounceContent(identity: identity.publicIdentity, nonce: nonce, announcement: Data())
        return try signedDatagram(packet, content: content.encoded(), by: identity)
    }
}
