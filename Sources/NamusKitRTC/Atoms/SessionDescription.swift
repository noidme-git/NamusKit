/// An offer or answer in the Session Description Protocol: what a peer connection says about its media, codecs and
/// ICE credentials.
///
/// The app's signalling carries descriptions between the two sides. Its description names the kind and the size, never
/// the text, which holds addresses and keys.
public struct SessionDescription: Sendable, Hashable, CustomStringConvertible {
    /// What a description is in the exchange.
    public enum Kind: Sendable, Hashable {
        /// The side that starts a negotiation offers.
        case offer
        /// An answer the other side may still replace: what lets a call connect while it rings.
        case provisionalAnswer
        /// The final answer to an offer.
        case answer
    }

    /// The largest description taken from the other side, in bytes: a call's is a few kilobytes.
    public static let maximumSize = 64 * 1024

    /// What the description is in the exchange.
    public var kind: Kind
    /// The description's text, lines separated by CRLF.
    public var sdp: String

    /// Creates a description.
    public init(kind: Kind, sdp: String) {
        self.kind = kind
        self.sdp = sdp
    }

    /// "SessionDescription(offer, 2140 bytes)": never the text.
    public var description: String {
        "SessionDescription(\(kind.logName), \(sdp.utf8.count) bytes)"
    }

    /// Whether the description is one the kit takes from the other side: not empty, not over ``maximumSize``, and
    /// starting as SDP does, with its version line.
    var isAcceptable: Bool {
        let size = sdp.utf8.count
        return size > 0 && size <= Self.maximumSize && sdp.hasPrefix("v=")
    }
}

extension SessionDescription.Kind {
    /// The kind's name, for logs.
    package var logName: String {
        switch self {
        case .offer: "offer"
        case .provisionalAnswer: "provisional answer"
        case .answer: "answer"
        }
    }
}
