import Testing
@testable import NamusKitRTC

struct ICEServerTests {
    @Test("STUN and TURN URLs, secure or not, make servers of their kind", arguments: [
        ("stun:stun.example.com:3478", ICEServer.Kind.stun),
        ("stuns:stun.example.com:5349", .stun),
        ("STUN:stun.example.com", .stun),
        ("turn:turn.example.com:3478?transport=udp", .turn),
        ("turns:turn.example.com:5349?transport=tcp", .turn)
    ])
    func readsTheKind(url: String, kind: ICEServer.Kind) throws {
        #expect(try #require(ICEServer(urls: [url])).kind == kind)
    }

    @Test("Servers without URLs, with other schemes, spaces, empty hosts or both kinds are turned away", arguments: [
        [],
        ["https://stun.example.com"],
        ["stun:"],
        ["stun: stun.example.com"],
        ["stun:stun.example.com\n"],
        ["stun.example.com:3478"],
        ["stun:stun.example.com", "turn:turn.example.com"]
    ])
    func turnsAwayBadServers(urls: [String]) {
        #expect(ICEServer(urls: urls) == nil)
    }

    @Test("Its description never shows a URL, a username or a credential")
    func describesWithoutSecrets() throws {
        let server = try #require(ICEServer(
            urls: ["turn:turn.example.com:3478", "turns:turn.example.com:5349"],
            username: "1767225600:zebra",
            credential: "zebra-secret"
        ))
        let description = String(describing: server)
        #expect(description == "ICEServer(turn, 2 URLs, with a credential)")
        #expect(!description.contains("example"))
        #expect(!description.contains("zebra"))
        let stun = try #require(ICEServer(urls: ["stun:stun.example.com"]))
        #expect(String(describing: stun) == "ICEServer(stun, 1 URL)")
    }
}
