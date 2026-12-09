import Testing
@testable import NamusKitRTC

struct CallQualityTests {
    func candidate(_ id: String, _ type: String, _ kind: String, _ address: String) -> StatisticsEntry {
        StatisticsEntry(id: id, type: type, strings: ["candidateType": kind, "address": address])
    }

    func audio(_ id: String, _ type: String, _ numbers: [String: Double]) -> StatisticsEntry {
        StatisticsEntry(id: id, type: type, strings: ["kind": "audio"], numbers: numbers)
    }

    var report: [StatisticsEntry] {
        [
            StatisticsEntry(id: "T", type: "transport", strings: ["selectedCandidatePairId": "P2"]),
            StatisticsEntry(id: "P1", type: "candidate-pair",
                            strings: ["state": "succeeded", "localCandidateId": "L1", "remoteCandidateId": "R1"],
                            numbers: ["nominated": 1, "bytesReceived": 9_000]),
            StatisticsEntry(id: "P2", type: "candidate-pair",
                            strings: ["state": "succeeded", "localCandidateId": "L2", "remoteCandidateId": "R2"],
                            numbers: ["currentRoundTripTime": 0.083, "availableOutgoingBitrate": 450_000,
                                      "bytesSent": 1_200, "bytesReceived": 3_400]),
            candidate("L1", "local-candidate", "host", "192.0.2.1"),
            candidate("R1", "remote-candidate", "host", "192.0.2.2"),
            candidate("L2", "local-candidate", "srflx", "2001:db8::1"),
            candidate("R2", "remote-candidate", "host", "2001:db8::2"),
            StatisticsEntry(id: "IA", type: "inbound-rtp", strings: ["kind": "audio"],
                            numbers: ["packetsLost": 5, "packetsReceived": 95, "jitter": 0.012]),
            StatisticsEntry(id: "IV", type: "inbound-rtp", strings: ["kind": "video"],
                            numbers: ["packetsLost": 50, "packetsReceived": 50]),
            audio("RA", "remote-inbound-rtp", ["fractionLost": 0.25])
        ]
    }

    @Test("The transport's selected pair wins, and its values are read")
    func readsTheSelectedPair() {
        let quality = CallQuality(statistics: report)
        #expect(quality.pair == CandidatePair(local: .serverReflexive, remote: .host, addressFamily: .ipv6))
        #expect(quality.pair?.path == .serverReflexive)
        #expect(quality.roundTrip == .milliseconds(83))
        #expect(quality.availableOutgoingBitrate == 450_000)
        #expect(quality.bytesSent == 1_200)
        #expect(quality.bytesReceived == 3_400)
    }

    @Test("Audio loss is read each way, from the audio streams only")
    func readsLoss() {
        let quality = CallQuality(statistics: report)
        #expect(quality.incomingAudioLoss == 5)
        #expect(quality.outgoingAudioLoss == 25)
        #expect(quality.incomingAudioJitter == .milliseconds(12))
    }

    @Test("Without a selected pair, the nominated succeeded one is used, then the busiest")
    func fallsBack() {
        let withoutTransport = report.filter { $0.type != "transport" }
        let hostPair = CandidatePair(local: .host, remote: .host, addressFamily: .ipv4)
        #expect(CallQuality(statistics: withoutTransport).pair == hostPair)
        let withoutNomination = withoutTransport.map { entry in
            var entry = entry
            entry.numbers["nominated"] = nil
            return entry
        }
        #expect(CallQuality(statistics: withoutNomination).pair?.addressFamily == .ipv4)
    }

    @Test("An empty report, or values out of range, read as missing")
    func missingValues() {
        let empty = CallQuality(statistics: [])
        #expect(empty == CallQuality())
        let odd = [
            StatisticsEntry(id: "P", type: "candidate-pair", strings: ["state": "succeeded"],
                            numbers: ["currentRoundTripTime": -1, "availableOutgoingBitrate": .infinity,
                                      "bytesSent": -5]),
            audio("RA", "remote-inbound-rtp", ["fractionLost": 3]),
            audio("IA", "inbound-rtp", ["packetsLost": 0, "packetsReceived": 0])
        ]
        let quality = CallQuality(statistics: odd)
        #expect(quality.roundTrip == nil)
        #expect(quality.availableOutgoingBitrate == nil)
        #expect(quality.bytesSent == 0)
        #expect(quality.outgoingAudioLoss == nil)
        #expect(quality.incomingAudioLoss == nil)
        #expect(quality.pair == nil)
    }

    @Test("A path is only as direct as its least direct end")
    func pathOfAPair() {
        #expect(CandidatePair(local: .host, remote: .peerReflexive, addressFamily: .ipv6).path == .direct)
        #expect(CandidatePair(local: .host, remote: .serverReflexive, addressFamily: .ipv4).path == .serverReflexive)
        #expect(CandidatePair(local: .serverReflexive, remote: .relay, addressFamily: .ipv4).path == .relay)
    }
}
