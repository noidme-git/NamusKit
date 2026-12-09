import Testing
@testable import NamusKitRTC

struct ICECandidateTests {
    @Test("A host candidate's kind, family and transport are read from its line")
    func readsAHostCandidate() throws {
        let candidate = try ICECandidate(line: Lines.hostIPv6, mediaID: "0", mediaIndex: 0)
        #expect(candidate.kind == .host)
        #expect(candidate.addressFamily == .ipv6)
        #expect(candidate.transport == .udp)
        #expect(candidate.mediaID == "0")
        #expect(candidate.line == Lines.hostIPv6)
    }

    @Test("Each kind of candidate is told apart", arguments: [
        (Lines.hostIPv4, ICECandidate.Kind.host),
        (Lines.serverReflexive, .serverReflexive),
        (Lines.peerReflexive, .peerReflexive),
        (Lines.relay, .relay)
    ])
    func readsEachKind(line: String, kind: ICECandidate.Kind) throws {
        #expect(try ICECandidate(line: line).kind == kind)
    }

    @Test("An mDNS name hides the address's family")
    func hiddenAddressHasNoFamily() throws {
        #expect(try ICECandidate(line: Lines.hidden).addressFamily == nil)
    }

    @Test("Only a real IP address has a family: a host name or a malformed token has none", arguments: [
        ("192.0.2.10", ICECandidate.AddressFamily.ipv4),
        ("2001:db8::1", .ipv6),
        ("fe80::1%en0", .ipv6),
        ("::ffff:192.0.2.10", .ipv6)
    ])
    func familyOfAnIPAddress(address: String, family: ICECandidate.AddressFamily) {
        #expect(ICECandidate.family(of: address) == family)
    }

    @Test("A name or token that isn't an IP address has no family", arguments: [
        "stun.example.com", "garbage", "192.0.2", "192.0.2.300", "1.2.3.4.5", "", "abcd.local", "2001:db8:::1"
    ])
    func noFamilyForANonAddress(address: String) {
        #expect(ICECandidate.family(of: address) == nil)
    }

    @Test("A host name in place of an address is taken, with no family")
    func hostNameHasNoFamily() throws {
        let candidate = try ICECandidate(line: "candidate:1 1 udp 2122262783 host.example.com 50000 typ host")
        #expect(candidate.addressFamily == nil)
    }

    @Test("The ICE generation's username fragment is read from the line, when it names one")
    func readsUsernameFragment() throws {
        #expect(try ICECandidate(line: Lines.hostIPv6 + " ufrag abcd").usernameFragment == "abcd")
        #expect(try ICECandidate(line: Lines.hostIPv6).usernameFragment == nil)
    }

    @Test("A TCP candidate says so")
    func readsTCP() throws {
        #expect(try ICECandidate(line: Lines.tcpHost).transport == .tcp)
    }

    @Test("An a= in front, as in a description, is taken off")
    func takesTheAttributePrefixOff() throws {
        let candidate = try ICECandidate(line: "a=" + Lines.hostIPv4)
        #expect(candidate.line == Lines.hostIPv4)
    }

    @Test("A server-reflexive candidate keeps its base, and a candidate its network")
    func keepsBaseAndNetwork() throws {
        #expect(try ICECandidate(line: Lines.serverReflexive).relatedAddress == "192.0.2.10")
        #expect(try ICECandidate(line: Lines.hostIPv6).networkID == "1")
    }

    @Test("Malformed lines are turned away", arguments: [
        "",
        "candidate:",
        "a=mid:0",
        "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ",
        "candidate:1 1 udp 2122262783 2001:db8::1 50000 type host",
        "candidate:1 1 udp notanumber 2001:db8::1 50000 typ host",
        "candidate:1 1 udp 2122262783 2001:db8::1 99999 typ host",
        "candidate:1 1 sctp 2122262783 2001:db8::1 50000 typ host",
        "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ unknown",
        "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ host\r\na=inject",
        "candidate:1 1 udp 2122262783 2001:db8::1 50000 typ host\na=inject"
    ])
    func turnsAwayMalformedLines(line: String) {
        #expect(throws: RTCError.invalidCandidate) { try ICECandidate(line: line) }
    }

    @Test("A line over the limit is turned away; one at it is taken")
    func enforcesTheLength() throws {
        let padding = ICECandidate.maximumLength - Lines.hostIPv4.utf8.count - 1
        let atLimit = Lines.hostIPv4 + " " + String(repeating: "x", count: padding)
        #expect(atLimit.utf8.count == ICECandidate.maximumLength)
        _ = try ICECandidate(line: atLimit)
        #expect(throws: RTCError.invalidCandidate) { try ICECandidate(line: atLimit + "x") }
    }

    @Test("A media section out of range, or an oversized media identifier, is turned away")
    func checksTheMediaSection() {
        #expect(throws: RTCError.invalidCandidate) { try ICECandidate(line: Lines.hostIPv4, mediaIndex: -1) }
        #expect(throws: RTCError.invalidCandidate) { try ICECandidate(line: Lines.hostIPv4, mediaIndex: 64) }
        let longID = String(repeating: "m", count: 33)
        #expect(throws: RTCError.invalidCandidate) { try ICECandidate(line: Lines.hostIPv4, mediaID: longID) }
    }

    @Test("Its description names the kind, family and transport, never the address or port")
    func describesWithoutTheAddress() throws {
        let description = String(describing: try ICECandidate(line: Lines.serverReflexive))
        #expect(description == "ICECandidate(srflx, IPv4, udp)")
        #expect(!description.contains("198.51.100.7"))
        #expect(!description.contains("40000"))
        #expect(String(describing: try ICECandidate(line: Lines.hidden)) == "ICECandidate(host, hidden, udp)")
    }

    @Test("Two lines of one candidate share a key whatever their extensions")
    func keyIgnoresExtensions() throws {
        let gathered = try ICECandidate(line: Lines.hostIPv6 + " ufrag abcd")
        let described = try ICECandidate(line: Lines.hostIPv6)
        #expect(gathered.key == described.key)
        #expect(try ICECandidate(line: Lines.hostIPv4).key != described.key)
    }
}
