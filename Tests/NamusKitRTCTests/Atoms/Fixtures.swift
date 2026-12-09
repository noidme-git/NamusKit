import Foundation
import Testing
@testable import NamusKitRTC

/// Candidate lines on documentation addresses, for every test.
enum Lines {
    static let hostIPv6 = "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ host generation 0 network-id 1"
    static let hostIPv4 = "candidate:2 1 udp 2122194687 192.0.2.10 50001 typ host generation 0 network-id 2"
    static let hidden = "candidate:3 1 udp 2122194687 3f2a9c1e-77b0-4f0e-9a51-1d2c3b4a5f60.local 50002 typ host"
    static let serverReflexive =
        "candidate:4 1 udp 1686052607 198.51.100.7 40000 typ srflx raddr 192.0.2.10 rport 50001 generation 0"
    static let relay = "candidate:5 1 udp 41885439 203.0.113.9 3478 typ relay raddr 198.51.100.7 rport 40000"
    static let tcpHost = "candidate:6 1 tcp 1518283007 2001:db8::1 9 typ host tcptype active"
    static let peerReflexive = "candidate:7 1 udp 1845501695 198.51.100.8 40001 typ prflx raddr 192.0.2.10 rport 50001"
    static let linkLocalIPv6 = "candidate:8 1 udp 2122262783 fe80::1 50003 typ host network-id 3"
    static let linkLocalIPv4 = "candidate:9 1 udp 2122194687 169.254.1.2 50004 typ host network-id 4"
    static let translator = "candidate:10 1 udp 2122194687 192.0.0.2 50005 typ host network-id 5"
    static let serverReflexiveFromLinkLocal =
        "candidate:11 1 udp 1686052607 198.51.100.9 40002 typ srflx raddr 169.254.1.2 rport 50004"

    /// A host IPv6 candidate on network `network`, numbered `number`.
    static func hostIPv6(_ number: Int, network: Int) -> String {
        let address = "2001:db8::\(number + 10)"
        return "candidate:\(100 + number) 1 udp 2122262783 \(address) \(51_000 + number) typ host network-id \(network)"
    }
}

extension ICECandidate {
    /// A candidate from a line the test knows is well formed.
    static func sample(_ line: String) -> ICECandidate {
        // swiftlint:disable:next force_try
        try! ICECandidate(line: line)
    }
}

/// Session descriptions for the tuner's tests.
enum SDP {
    /// WebRTC's offer for a voice call: RED listed before Opus, Opus with WebRTC's own parameters.
    static let voiceOffer = [
        "v=0",
        "o=- 4611731400430051336 2 IN IP4 127.0.0.1",
        "s=-",
        "t=0 0",
        "a=group:BUNDLE 0",
        "m=audio 9 UDP/TLS/RTP/SAVPF 63 111 9 0 8",
        "c=IN IP4 0.0.0.0",
        "a=mid:0",
        "a=rtpmap:63 red/48000/2",
        "a=fmtp:63 111/111",
        "a=rtpmap:111 opus/48000/2",
        "a=fmtp:111 minptime=10;useinbandfec=1",
        "a=rtpmap:9 G722/8000",
        "a=rtpmap:0 PCMU/8000",
        "a=rtpmap:8 PCMA/8000",
        ""
    ].joined(separator: "\r\n")

    /// A video call's offer: audio as above, then VP8.
    static let videoOffer = voiceOffer + [
        "m=video 9 UDP/TLS/RTP/SAVPF 96",
        "c=IN IP4 0.0.0.0",
        "a=mid:1",
        "a=rtpmap:96 VP8/90000",
        ""
    ].joined(separator: "\r\n")

    static func lines(_ sdp: String) -> [String] {
        sdp.components(separatedBy: "\r\n")
    }

    static func line(startingWith prefix: String, in sdp: String) -> String? {
        lines(sdp).first { $0.hasPrefix(prefix) }
    }
}

extension PeerSession {
    /// The next offer or answer this session signals, skipping candidates; nil once its signals finish.
    nonisolated func nextDescription() async -> SessionDescription? {
        var signals = self.signals.makeAsyncIterator()
        while let signal = await signals.next() {
            if case .description(let description) = signal {
                return description
            }
        }
        return nil
    }

    /// Makes an offer and reads it from the signals.
    nonisolated func offer(restartsICE: Bool = false) async throws -> SessionDescription {
        try await makeOffer(restartsICE: restartsICE)
        return try #require(await nextDescription())
    }

    /// Takes `offer` and reads the answer it signals.
    nonisolated func answer(_ offer: SessionDescription) async throws -> SessionDescription {
        try await receive(offer)
        return try #require(await nextDescription())
    }

    /// Everything the session signals until it closes, as it closes now.
    nonisolated func signalsUntilClosed() async -> [Signal] {
        await close()
        var all: [Signal] = []
        for await signal in signals {
            all.append(signal)
        }
        return all
    }
}

/// Reads the next element of a stream, or nil once it finished.
func next<Element>(
    isolation: isolated (any Actor)? = #isolation,
    _ iterator: inout AsyncStream<Element>.Iterator
) async -> Element? {
    await iterator.next(isolation: isolation)
}

/// Reads a stream until an element matches, and returns it; nil if the stream finished first.
func first<Element>(
    isolation: isolated (any Actor)? = #isolation,
    in iterator: inout AsyncStream<Element>.Iterator,
    where matches: (Element) -> Bool
) async -> Element? {
    while let element = await iterator.next(isolation: isolation) {
        if matches(element) {
            return element
        }
    }
    return nil
}

/// Waits, without sleeping, until `condition` holds: other tasks run between checks, up to a bound.
func eventually(isolation: isolated (any Actor)? = #isolation, _ condition: () async -> Bool) async -> Bool {
    for _ in 0..<10_000 {
        if await condition() { return true }
        await Task.yield()
    }
    return await condition()
}
