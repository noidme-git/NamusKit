/// Which of this device's candidates a connection offers: those another device can reach it on.
///
/// It leaves out:
/// - link-local addresses (169.254.0.0/16 and fe80::/10), reachable on one link only;
/// - a host address in 192.0.0.0/29, the device's own end of 464XLAT on IPv6-only mobile data, which no other device
///   reaches (its public address, through the carrier's NAT64, is kept);
/// - more than ``ipv6PerNetwork`` IPv6 host addresses on one network: each more prefix is one more set of pairs to
///   check, for no more reach.
///
/// A candidate is decided once, in the order the engine gathers them, and keeps its verdict until
/// ``startDescription()``, so a description and the candidates trickled after it say the same.
struct CandidateFilter {
    /// Why a candidate is offered or left out.
    enum Verdict: Sendable, Hashable {
        case kept
        case linkLocal
        case translatorAddress
        case surplusIPv6
    }

    /// The most IPv6 host addresses offered on one network.
    static let ipv6PerNetwork = 2

    private var verdicts: [String: Verdict] = [:]
    private var ipv6PerKey: [String: Int] = [:]

    /// A new description: candidates are decided afresh.
    mutating func startDescription() {
        verdicts = [:]
        ipv6PerKey = [:]
    }

    /// Whether the connection offers `candidate`, and if not why.
    mutating func verdict(for candidate: ICECandidate) -> Verdict {
        if let known = verdicts[candidate.key] {
            return known
        }
        let verdict = decide(candidate)
        verdicts[candidate.key] = verdict
        return verdict
    }

    private mutating func decide(_ candidate: ICECandidate) -> Verdict {
        guard candidate.kind == .host || candidate.kind == .serverReflexive else { return .kept }
        let isHost = candidate.kind == .host
        let own = isHost ? candidate.address : candidate.relatedAddress
        if let own, Self.isLinkLocal(own) {
            return .linkLocal
        }
        if isHost, Self.isTranslatorAddress(candidate.address) {
            return .translatorAddress
        }
        if isHost, candidate.addressFamily == .ipv6 {
            let key = candidate.networkID.map { "network-" + $0 } ?? "address-" + candidate.address
            let count = ipv6PerKey[key, default: 0] + 1
            ipv6PerKey[key] = count
            if count > Self.ipv6PerNetwork {
                return .surplusIPv6
            }
        }
        return .kept
    }

    /// 169.254.0.0/16 and fe80::/10.
    static func isLinkLocal(_ address: String) -> Bool {
        if address.contains(":") {
            guard let first = address.split(separator: ":", omittingEmptySubsequences: false).first,
                  let value = UInt16(first, radix: 16) else { return false }
            return value & 0xffc0 == 0xfe80
        }
        return address.hasPrefix("169.254.")
    }

    /// 192.0.0.0/29: the IPv4 end of 464XLAT on the device itself (RFC 7335).
    static func isTranslatorAddress(_ address: String) -> Bool {
        let octets = address.split(separator: ".")
        guard octets.count == 4, octets[0] == "192", octets[1] == "0", octets[2] == "0",
              let last = Int(octets[3]) else { return false }
        return (0...7).contains(last)
    }
}

extension CandidateFilter.Verdict {
    /// The verdict's name, for logs.
    var logName: String {
        switch self {
        case .kept: "kept"
        case .linkLocal: "link-local"
        case .translatorAddress: "translator address"
        case .surplusIPv6: "surplus IPv6"
        }
    }
}
