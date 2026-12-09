import Testing
@testable import NamusKitRTC

struct CandidateFilterTests {
    @Test("Link-local and translator addresses are left out; reachable ones are kept", arguments: [
        (Lines.hostIPv6, CandidateFilter.Verdict.kept),
        (Lines.hostIPv4, .kept),
        (Lines.hidden, .kept),
        (Lines.serverReflexive, .kept),
        (Lines.relay, .kept),
        (Lines.linkLocalIPv6, .linkLocal),
        (Lines.linkLocalIPv4, .linkLocal),
        (Lines.serverReflexiveFromLinkLocal, .linkLocal),
        (Lines.translator, .translatorAddress)
    ])
    func decides(line: String, verdict: CandidateFilter.Verdict) {
        var filter = CandidateFilter()
        #expect(filter.verdict(for: .sample(line)) == verdict)
    }

    @Test("Only the translator range is left out: 192.0.0.0/29")
    func translatorRange() {
        #expect(CandidateFilter.isTranslatorAddress("192.0.0.0"))
        #expect(CandidateFilter.isTranslatorAddress("192.0.0.7"))
        #expect(!CandidateFilter.isTranslatorAddress("192.0.0.8"))
        #expect(!CandidateFilter.isTranslatorAddress("192.0.2.1"))
    }

    @Test("Only fe80::/10 and 169.254/16 are link-local")
    func linkLocalRange() {
        #expect(CandidateFilter.isLinkLocal("fe80::1"))
        #expect(CandidateFilter.isLinkLocal("febf::1"))
        #expect(!CandidateFilter.isLinkLocal("fec0::1"))
        #expect(!CandidateFilter.isLinkLocal("2001:db8::1"))
        #expect(CandidateFilter.isLinkLocal("169.254.0.1"))
        #expect(!CandidateFilter.isLinkLocal("169.25.0.1"))
    }

    @Test("Past two IPv6 host addresses on one network are left out; another network has its own two")
    func surplusIPv6() {
        var filter = CandidateFilter()
        let verdicts = [
            Lines.hostIPv6(1, network: 1), Lines.hostIPv6(2, network: 1), Lines.hostIPv6(3, network: 1),
            Lines.hostIPv6(4, network: 2)
        ].map { filter.verdict(for: .sample($0)) }
        #expect(verdicts == [.kept, .kept, .surplusIPv6, .kept])
    }

    @Test("A candidate keeps its verdict until the next description, when it's decided afresh")
    func verdictsHoldUntilTheNextDescription() {
        var filter = CandidateFilter()
        let third = ICECandidate.sample(Lines.hostIPv6(3, network: 1))
        _ = filter.verdict(for: .sample(Lines.hostIPv6(1, network: 1)))
        _ = filter.verdict(for: .sample(Lines.hostIPv6(2, network: 1)))
        #expect(filter.verdict(for: third) == .surplusIPv6)
        #expect(filter.verdict(for: third) == .surplusIPv6)
        filter.startDescription()
        #expect(filter.verdict(for: third) == .kept)
    }
}
