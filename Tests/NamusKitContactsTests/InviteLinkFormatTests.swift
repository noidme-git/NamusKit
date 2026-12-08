import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing

/// The start of a link that isn't one of the format's, before the invite.
struct OtherLink: Sendable, CustomTestStringConvertible {
    let prefix: String
    let reason: String

    var testDescription: String { reason }
}

struct InviteLinkFormatTests {
    let identity = Identity()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let web = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")
    let custom = InviteLinkFormat(scheme: "example", host: "invite")

    func invite(lasting lifetime: TimeInterval = 600) throws -> Invite {
        try Invite(signedBy: identity, profile: Profile(name: "Ada"), expirationDate: now.addingTimeInterval(lifetime))
    }

    /// `url` with its text changed by `change`.
    func changed(_ url: URL, _ change: (String) -> String) throws -> URL {
        try #require(URL(string: change(url.absoluteString)))
    }

    @Test("A link puts the invite after the # of the format's scheme, host and path")
    func linkShape() throws {
        let url = web.encode(try invite())
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "example.com")
        #expect(components.path == "/invite")
        #expect(components.query == nil)
        let fragment = try #require(components.fragment)
        #expect(fragment.isEmpty == false)
        #expect(fragment.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        #expect(custom.encode(try invite()).absoluteString.hasPrefix("example://invite#"))
    }

    @Test("A link reads back as the same invite", arguments: [false, true])
    func roundTrip(customScheme: Bool) throws {
        let format = customScheme ? custom : web
        let invite = try invite()
        #expect(try format.decode(format.encode(invite), now: now) == invite)
    }

    @Test("Scheme and host are kept in lowercase and match in any case")
    func caseOfSchemeAndHost() throws {
        let shouting = InviteLinkFormat(scheme: "HTTPS", host: "Example.COM", path: "/invite")
        #expect(shouting.scheme == "https")
        #expect(shouting.host == "example.com")
        let invite = try invite()
        let url = try changed(web.encode(invite)) {
            $0.replacingOccurrences(of: "https://example.com", with: "HTTPS://EXAMPLE.com")
        }
        #expect(try web.decode(url, now: now) == invite)
    }

    @Test("A query added to a link is ignored")
    func queriesAreIgnored() throws {
        let invite = try invite()
        let url = try changed(web.encode(invite)) {
            $0.replacingOccurrences(of: "/invite#", with: "/invite?ref=share#")
        }
        #expect(try web.decode(url, now: now) == invite)
    }

    @Test("An empty path and / are the same path")
    func rootPaths() throws {
        let root = InviteLinkFormat(scheme: "https", host: "example.com")
        let invite = try invite()
        let withSlash = try changed(root.encode(invite)) {
            $0.replacingOccurrences(of: "example.com#", with: "example.com/#")
        }
        #expect(try root.decode(withSlash, now: now) == invite)
    }

    @Test("Links that aren't this format's are refused", arguments: [
        OtherLink(prefix: "http://example.com/invite#", reason: "another scheme"),
        OtherLink(prefix: "https://example.org/invite#", reason: "another host"),
        OtherLink(prefix: "https://example.com/invites#", reason: "another path"),
        OtherLink(prefix: "https://example.com/invite/#", reason: "a path with a slash added"),
        OtherLink(prefix: "https://user@example.com/invite#", reason: "a user"),
        OtherLink(prefix: "https://user:secret@example.com/invite#", reason: "a user and password"),
        OtherLink(prefix: "https://example.com:8443/invite#", reason: "a port")
    ])
    func otherLinksAreRefused(_ link: OtherLink) throws {
        let fragment = try #require(web.encode(try invite()).fragment)
        let url = try #require(URL(string: link.prefix + fragment))
        #expect(throws: ContactsError.notAnInviteLink) {
            try web.decode(url, now: now)
        }
    }

    @Test("A link without an invite after the # is refused")
    func missingFragment() throws {
        let bare = try #require(URL(string: "https://example.com/invite"))
        let empty = try #require(URL(string: "https://example.com/invite#"))
        #expect(throws: ContactsError.notAnInviteLink) {
            try web.decode(bare, now: now)
        }
        #expect(throws: ContactsError.notAnInviteLink) {
            try web.decode(empty, now: now)
        }
    }

    @Test("A fragment that isn't canonical base64url is a malformed invite")
    func damagedFragment() throws {
        for fragment in ["%41%42", "AB=", "a", "A+/B"] {
            let url = try #require(URL(string: "https://example.com/invite#" + fragment))
            #expect(throws: ContactsError.malformedInvite, "\(fragment)") {
                try web.decode(url, now: now)
            }
        }
    }

    @Test("A link longer than any invite needs is refused before it's read")
    func overlongLinks() throws {
        let url = try #require(URL(string: "https://example.com/invite#" + String(repeating: "A", count: 5_000)))
        #expect(throws: ContactsError.notAnInviteLink) {
            try web.decode(url, now: now)
        }
    }

    @Test("An invite works until its expiration date, and not from that moment on")
    func expiration() throws {
        let invite = try invite(lasting: 600)
        let url = web.encode(invite)
        #expect(try web.decode(url, now: now.addingTimeInterval(599)) == invite)
        #expect(throws: ContactsError.expired) {
            try web.decode(url, now: now.addingTimeInterval(600))
        }
        #expect(throws: ContactsError.expired) {
            try web.decode(url, now: now.addingTimeInterval(86_400))
        }
    }

    @Test("A link whose invite was changed is refused")
    func tamperedLinks() throws {
        let url = web.encode(try invite())
        let fragment = try #require(url.fragment)
        // Change one character in the middle of the invite: the signature no longer covers what's there.
        var characters = Array(fragment)
        let middle = characters.count / 2
        characters[middle] = characters[middle] == "A" ? "B" : "A"
        let tampered = try #require(URL(string: "https://example.com/invite#" + String(characters)))
        do {
            _ = try web.decode(tampered, now: now)
            Issue.record("A changed invite read")
        } catch {
            #expect([.authenticationFailed, .malformedInvite].contains(error))
        }
    }
}
