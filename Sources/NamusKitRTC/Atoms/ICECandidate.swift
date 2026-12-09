import Foundation

/// One ICE candidate: an address and port the other side may reach this device on, as a candidate line and the media
/// section it belongs to.
///
/// A candidate is checked as it's made, as one that came from the other side over the network must be: a
/// `candidate:` line (an `a=` in front is taken off) of at most ``maximumLength`` bytes, on one line, with the fields
/// ICE needs. Its ``kind``, ``addressFamily`` and ``transport`` are read from the line.
///
/// Its description names those three, never the address or port: a candidate is personal data, as it locates the
/// device.
public struct ICECandidate: Sendable, Hashable, CustomStringConvertible {
    /// How a candidate's address was found.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// One of the device's own addresses: a direct path.
        case host
        /// The device's public address, as a STUN server saw it.
        case serverReflexive
        /// An address found while checking pairs, such as a NAT's.
        case peerReflexive
        /// An address on a TURN server, which relays the media.
        case relay
    }

    /// An IP address's family.
    public enum AddressFamily: Sendable, Hashable {
        /// An IPv4 address.
        case ipv4
        /// An IPv6 address.
        case ipv6
    }

    /// The transport a candidate takes.
    public enum Transport: Sendable, Hashable {
        /// UDP: what media prefers.
        case udp
        /// TCP.
        case tcp
    }

    /// The longest candidate line taken, in bytes.
    public static let maximumLength = 512
    /// The longest media identifier taken, in bytes.
    static let maximumMediaIDLength = 32
    /// The media section indexes taken.
    static let mediaIndexes = 0..<64

    /// The candidate line, starting with `candidate:`.
    public let line: String
    /// The identifier of the media section it belongs to (`a=mid`), when the sender gave one.
    public let mediaID: String?
    /// The index of the media section it belongs to.
    public let mediaIndex: Int
    /// How its address was found.
    public let kind: Kind
    /// Its address's family, or nil when the address is hidden behind an mDNS name or isn't an IP address.
    public let addressFamily: AddressFamily?
    /// The transport it takes.
    public let transport: Transport

    /// The address, lower-cased: an IP address or an mDNS name. Never logged.
    let address: String
    /// A server-reflexive or relay candidate's base address (`raddr`), when it has one. Never logged.
    let relatedAddress: String?
    /// The engine's identifier for the network it was gathered on (`network-id`), when it gave one.
    let networkID: String?
    /// The username fragment of the ICE generation it belongs to (`ufrag`), when the line names one.
    let usernameFragment: String?

    /// Creates a candidate from its line.
    ///
    /// - Parameters:
    ///   - line: The candidate line, with or without `a=` in front.
    ///   - mediaID: The identifier of the media section it belongs to.
    ///   - mediaIndex: The index of the media section it belongs to.
    /// - Throws: ``RTCError/invalidCandidate`` when the line isn't a single, well-formed candidate line, or the media
    ///   section is out of range.
    public init(line: String, mediaID: String? = nil, mediaIndex: Int = 0) throws(RTCError) {
        let text = line.hasPrefix("a=") ? String(line.dropFirst(2)) : line
        guard text.hasPrefix("candidate:"), text.utf8.count <= Self.maximumLength,
              !text.contains(where: \.isNewline), (mediaID?.utf8.count ?? 0) <= Self.maximumMediaIDLength,
              Self.mediaIndexes.contains(mediaIndex) else { throw .invalidCandidate }
        let words = text.split(separator: " ")
        guard words.count >= 8, words[6] == "typ", UInt32(words[3]) != nil, UInt16(words[5]) != nil else {
            throw .invalidCandidate
        }
        guard let kind = Kind(lineName: words[7]), let transport = Transport(lineName: words[2]) else {
            throw .invalidCandidate
        }
        func value(after key: String) -> String? {
            guard let index = words.firstIndex(of: Substring(key)), index + 1 < words.count else { return nil }
            return String(words[index + 1])
        }
        self.line = text
        self.mediaID = mediaID
        self.mediaIndex = mediaIndex
        self.kind = kind
        self.transport = transport
        address = words[4].lowercased()
        addressFamily = Self.family(of: address)
        relatedAddress = value(after: "raddr")?.lowercased()
        networkID = value(after: "network-id")
        usernameFragment = value(after: "ufrag")
    }

    /// "ICECandidate(host, IPv6, udp)": never the address or port.
    public var description: String {
        let family = switch addressFamily {
        case .ipv4: "IPv4"
        case .ipv6: "IPv6"
        case nil: "hidden"
        }
        return "ICECandidate(\(kind.logName), \(family), \(transport == .udp ? "udp" : "tcp"))"
    }

    /// What tells two lines of one candidate apart from other candidates: its first eight fields (foundation,
    /// component, transport, priority, address, port, `typ` and type). The engine's line for a gathered candidate
    /// carries extensions, such as its ufrag, that the same candidate in a description doesn't.
    var key: String {
        line.split(separator: " ").prefix(8).joined(separator: " ")
    }

    /// The family of an address: IPv4 for a dotted quad, IPv6 for an IPv6 address (with or without a zone), and nil
    /// for anything else, such as an mDNS name, a host name or a malformed token.
    static func family(of address: String) -> AddressFamily? {
        var ipv4 = in_addr()
        if inet_pton(AF_INET, address, &ipv4) == 1 {
            return .ipv4
        }
        let host = address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, String(host), &ipv6) == 1 {
            return .ipv6
        }
        return nil
    }
}

extension ICECandidate.Kind {
    /// The kind a candidate line names: host, srflx, prflx or relay.
    init?(lineName: Substring) {
        guard let kind = Self.allCases.first(where: { $0.logName == lineName }) else { return nil }
        self = kind
    }

    /// The kind's name in logs and descriptions: host, srflx, prflx or relay, as in a candidate line.
    var logName: String {
        switch self {
        case .host: "host"
        case .serverReflexive: "srflx"
        case .peerReflexive: "prflx"
        case .relay: "relay"
        }
    }
}

extension ICECandidate.Transport {
    /// The transport a candidate line names, in any case: udp or tcp.
    init?(lineName: Substring) {
        switch lineName.lowercased() {
        case "udp": self = .udp
        case "tcp": self = .tcp
        default: return nil
        }
    }
}

extension ICECandidate.AddressFamily {
    /// "IPv4" or "IPv6", for logs.
    var logName: String {
        self == .ipv4 ? "IPv4" : "IPv6"
    }
}
