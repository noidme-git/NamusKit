import Foundation
import NamusKitCalls
import NamusKitRTC
@testable import NamusKitCallsRTC

/// Candidate lines on documentation addresses.
enum Lines {
    static let hostIPv6 = "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ host generation 0 network-id 1"
    static let hostIPv4 = "candidate:2 1 udp 2122194687 192.0.2.10 50001 typ host generation 0 network-id 2"
}

extension ICECandidate {
    /// A candidate from a line the test knows is well formed.
    static func sample(_ line: String) -> ICECandidate {
        // swiftlint:disable:next force_try
        try! ICECandidate(line: line)
    }
}

/// A voice call's offer as WebRTC makes it, for a call that has no session.
let voiceOffer = SessionDescription(kind: .offer, sdp: [
    "v=0",
    "o=- 4611731400430051336 2 IN IP4 127.0.0.1",
    "s=-",
    "t=0 0",
    "m=audio 9 UDP/TLS/RTP/SAVPF 111",
    "a=rtpmap:111 opus/48000/2",
    ""
].joined(separator: "\r\n"))

/// A call for the media to start.
func call(_ id: UUID, _ direction: Call.Direction, video: Bool = false, muted: Bool = false) -> Call {
    Call(id: id, direction: direction, handle: CallHandle("handle"), hasVideo: video, isMuted: muted)
}

extension PeerCallMedia.Signal {
    /// The description the signal carries, if it carries one.
    var sessionDescription: SessionDescription? {
        if case .description(let description, _) = self { description } else { nil }
    }
}

extension PeerCallMedia {
    /// The next offer or answer the media signals, skipping candidates; nil once its signals finish.
    nonisolated func nextDescription() async -> SessionDescription? {
        var signals = self.signals.makeAsyncIterator()
        while let signal = await signals.next() {
            if let description = signal.sessionDescription {
                return description
            }
        }
        return nil
    }

    /// The next connection change for which `matches` holds; nil once the changes finish.
    nonisolated func firstChange(where matches: (ConnectionChange) -> Bool) async -> ConnectionChange? {
        var changes = connectionChanges.makeAsyncIterator()
        while let change = await changes.next() {
            if matches(change) {
                return change
            }
        }
        return nil
    }
}

/// Waits, without sleeping, until `condition` holds: other tasks run between checks, up to a bound.
func eventually(isolation: isolated (any Actor)? = #isolation, _ condition: () async -> Bool) async -> Bool {
    for _ in 0..<10_000 {
        if await condition() { return true }
        await Task.yield()
    }
    return await condition()
}
