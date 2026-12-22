import Testing
@testable import NamusKitRTC

struct ICEPolicyTests {
    let firstSTUN = ICEServer(urls: ["stun:stun.example.com:3478"])!
    let secondSTUN = ICEServer(urls: ["stun:stun.example.net:3478"])!
    let turn = ICEServer(urls: ["turn:turn.example.com:3478"], username: "user", credential: "secret")!

    @Test("The STUN servers in use keep the order listed, and TURN is off by default")
    func stunInOrderTurnOff() {
        let policy = ICEPolicy(servers: [turn, firstSTUN, secondSTUN])
        #expect(!policy.usesTURN)
        #expect(policy.serversInUse == [firstSTUN, secondSTUN])
    }

    @Test("TURN, once on, comes after every STUN server")
    func turnLast() {
        let policy = ICEPolicy(servers: [turn, firstSTUN, secondSTUN], usesTURN: true)
        #expect(policy.serversInUse == [firstSTUN, secondSTUN, turn])
    }

    @Test("Without STUN, only TURN, if on, is asked; the direct policy asks no server")
    func withoutSTUN() {
        #expect(ICEPolicy(servers: [firstSTUN, turn], usesSTUN: false, usesTURN: true).serversInUse == [turn])
        #expect(ICEPolicy(servers: [firstSTUN, turn], usesSTUN: false).serversInUse.isEmpty)
        #expect(ICEPolicy.direct.serversInUse.isEmpty)
    }

    @Test("Only a contact's call gathers while it rings, and none under the never policy")
    func gatheringWhileRinging() {
        let policy = ICEPolicy()
        #expect(policy.mayGatherWhileRinging(for: .contact))
        #expect(!policy.mayGatherWhileRinging(for: .stranger))
        let never = ICEPolicy(gatheringWhileRinging: .never)
        #expect(!never.mayGatherWhileRinging(for: .contact))
        #expect(!never.mayGatherWhileRinging(for: .stranger))
    }

    @Test("A configuration carries the servers, and gathers ahead only when asked")
    func configuration() {
        let policy = ICEPolicy(servers: [firstSTUN], maximumIPv6Networks: 2)
        let ringing = policy.configuration(gathersAhead: true)
        #expect(ringing.candidatePoolSize == 1)
        #expect(ringing.iceServers == [firstSTUN])
        #expect(ringing.maximumIPv6Networks == 2)
        #expect(ringing.transportPolicy == .all)
        #expect(!ringing.gathersTCPCandidates)
        #expect(ringing.excludesLinkLocalNetworks)
        #expect(policy.configuration(gathersAhead: false).candidatePoolSize == 0)
    }

    @Test("A relay-only policy makes relay-only connections, which hide the device's address; the default uses all")
    func relayOnly() {
        let hidden = ICEPolicy(servers: [turn], usesTURN: true, transportPolicy: .relayOnly)
        #expect(hidden.configuration(gathersAhead: false).transportPolicy == .relayOnly)
        #expect(hidden.configuration(gathersAhead: true).transportPolicy == .relayOnly)
        #expect(ICEPolicy().transportPolicy == .all)
        #expect(ICEPolicy().configuration(gathersAhead: false).transportPolicy == .all)
    }

    @Test("Candidates go own addresses first, IPv6 before IPv4, then STUN's, then relays; UDP before TCP")
    func ordersCandidates() {
        let candidates = [
            Lines.relay, Lines.serverReflexive, Lines.tcpHost, Lines.hostIPv4, Lines.hidden, Lines.peerReflexive,
            Lines.hostIPv6
        ].map(ICECandidate.sample)
        let ordered = ICEPolicy().ordered(candidates).map(\.line)
        #expect(ordered == [
            Lines.hostIPv6, Lines.tcpHost, Lines.hostIPv4, Lines.hidden, Lines.peerReflexive, Lines.serverReflexive,
            Lines.relay
        ])
    }

    @Test("Candidates alike keep their order")
    func orderIsStable() {
        let candidates = [Lines.hostIPv6(2, network: 1), Lines.hostIPv6(1, network: 1)].map(ICECandidate.sample)
        #expect(ICEPolicy().ordered(candidates) == candidates)
    }
}
