import Foundation

// The descriptions and statistics an in-memory connection makes up.
extension InMemoryPeerConnection {
    /// A description of a call's media: Opus behind redundant audio, as WebRTC offers them, and VP8 for video, in
    /// the ICE generation `usernameFragment` names.
    static func sdp(number: Int, version: Int, video: Bool, usernameFragment: String) -> String {
        var lines = [
            "v=0",
            "o=- \(number) \(version) IN IP4 127.0.0.1",
            "s=-",
            "t=0 0",
            "a=group:BUNDLE 0\(video ? " 1" : "")",
            "a=ice-ufrag:\(usernameFragment)",
            "m=audio 9 UDP/TLS/RTP/SAVPF 63 111",
            "c=IN IP4 0.0.0.0",
            "a=mid:0",
            "a=rtpmap:63 red/48000/2",
            "a=fmtp:63 111/111",
            "a=rtpmap:111 opus/48000/2",
            "a=fmtp:111 minptime=10;useinbandfec=1"
        ]
        if video {
            lines += [
                "m=video 9 UDP/TLS/RTP/SAVPF 96",
                "c=IN IP4 0.0.0.0",
                "a=mid:1",
                "a=rtpmap:96 VP8/90000"
            ]
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// The username fragment of connection `number`'s ICE generation `iceGeneration`: a new one with each restart.
    static func usernameFragment(number: Int, iceGeneration: Int) -> String {
        "n\(number)g\(iceGeneration)"
    }

    /// `candidates` as ICE generation `iceGeneration` gathers them: the first on their own ports, each later one on
    /// ports moved along by its number, so every generation's candidates have keys of their own.
    static func candidates(_ candidates: [ICECandidate], inGeneration iceGeneration: Int) -> [ICECandidate] {
        guard iceGeneration > 0 else { return candidates }
        return candidates.compactMap { candidate in
            var fields = candidate.line.split(separator: " ").map(String.init)
            guard let port = Int(fields[5]) else { return nil }
            let ports = 1024..<65_536
            fields[5] = String(ports.lowerBound + (port - ports.lowerBound + iceGeneration * 16) % ports.count)
            return try? ICECandidate(
                line: fields.joined(separator: " "),
                mediaID: candidate.mediaID,
                mediaIndex: candidate.mediaIndex
            )
        }
    }

    /// The connection number in a description's origin line.
    static func number(in sdp: String) -> Int? {
        let origin = SDPLines(sdp).lines.first { $0.hasPrefix("o=") }
        return origin.flatMap { line in line.split(separator: " ").dropFirst().first.flatMap { Int($0) } }
    }

    /// A report whose transport selected `pair`, with a 40 ms round trip.
    static func report(for pair: CandidatePair) -> [StatisticsEntry] {
        let address = pair.addressFamily == .ipv4 ? "192.0.2.10" : "2001:db8::1"
        return [
            StatisticsEntry(id: "T01", type: "transport", strings: ["selectedCandidatePairId": "CP1"]),
            StatisticsEntry(
                id: "CP1",
                type: "candidate-pair",
                strings: ["state": "succeeded", "localCandidateId": "L1", "remoteCandidateId": "R1"],
                numbers: ["currentRoundTripTime": 0.04, "availableOutgoingBitrate": 1_000_000, "nominated": 1]
            ),
            StatisticsEntry(
                id: "L1",
                type: "local-candidate",
                strings: ["candidateType": pair.local.logName, "address": address]
            ),
            StatisticsEntry(
                id: "R1",
                type: "remote-candidate",
                strings: ["candidateType": pair.remote.logName, "address": address]
            )
        ]
    }
}
