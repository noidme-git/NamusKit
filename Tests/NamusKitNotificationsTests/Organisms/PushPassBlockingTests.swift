import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// Blocking the people a device's passes were made for, on a scripted push relay: the lines the book sends for the
/// audiences the app blocks, the ones it lifts, and the revoked audiences a block never touches.
@Suite("Push pass blocking", .timeLimit(.minutes(1)))
struct PushPassBlockingTests {
    static let calls = PushClasses(rawValue: 1 << 0)
    /// How long the relay is asked to keep a line, by default.
    static let lineLife: Int64 = 399 * 86_400

    /// `count` audiences, each given a pass on `fixture`, which then has its install key.
    func audiences(_ count: Int, on fixture: PushPassBookFixture) async throws -> [PassAudience] {
        await fixture.giveTokens()
        var audiences: [PassAudience] = []
        for _ in 0..<count {
            let audience = PassAudience()
            _ = try await fixture.book.pass(for: audience, classes: Self.calls)
            audiences.append(audience)
        }
        return audiences
    }

    /// The entries of `request`, by the audience each names, worked out from the install key.
    func entries(
        of request: ScriptedPushRelay.Received,
        on fixture: PushPassBookFixture,
        for audiences: [PassAudience]
    ) async throws -> [PassAudience: [String: JSONValue]] {
        let installKey = try await fixture.installKey()
        var byKey: [String: PassAudience] = [:]
        for audience in audiences {
            byKey[PushPassBookFixture.entryKey(installKey: installKey, audience: audience)] = audience
        }
        var found: [PassAudience: [String: JSONValue]] = [:]
        for entry in PushPassBookFixture.entries(of: request) {
            guard case .string(let key)? = entry["k"], let audience = byKey[key] else {
                Issue.record("An entry names no audience the test knows")
                continue
            }
            found[audience] = entry
        }
        return found
    }

    /// An entry that denies until `until`.
    static func denying(until: Int64) -> [String: JSONValue] {
        ["deny": true, "quiet_until": 0, "until": .number(Double(until))]
    }

    /// An entry that takes its line away.
    static let lifting: [String: JSONValue] = ["deny": false, "quiet_until": 0, "until": 0]

    /// `entry` without its key.
    static func withoutKey(_ entry: [String: JSONValue]?) -> [String: JSONValue]? {
        entry?.filter { $0.key != "k" }
    }

    // MARK: Blocking

    @Test func blockingSendsOneSignedLineDenyingEveryPassMadeForEachAudience() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(2, on: fixture)

        await fixture.book.setBlocked(blocked)

        let request = try #require(fixture.lineRequests.only)
        let entries = try await entries(of: request, on: fixture, for: blocked)
        let until = try #require(request.timestamp) + Self.lineLife
        #expect(entries.count == 2)
        for audience in blocked {
            #expect(Self.withoutKey(entries[audience]) == Self.denying(until: until))
        }
        #expect(request.fields["not_before"] == nil)
        let installKey = try await fixture.installKey()
        #expect(try PushPassBookFixture.isSignedAsTheFormatSays(request, by: installKey, under: fixture.labels.lines))
    }

    @Test func theSameBlocksInAnotherOrderSendNothingMore() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(2, on: fixture)

        await fixture.book.setBlocked(blocked)
        await fixture.book.setBlocked(blocked.reversed())

        #expect(fixture.lineRequests.count == 1)
    }

    @Test func onlyTheFirst64OfALongerListAreBlocked() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(65, on: fixture)

        await fixture.book.setBlocked(blocked)

        let request = try #require(fixture.lineRequests.only)
        let entries = try await entries(of: request, on: fixture, for: blocked)
        #expect(entries.count == 64)
        #expect(entries[blocked[64]] == nil)
    }

    @Test func the65thBlockDropsTheOldest() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(65, on: fixture)
        let earlier = Array(blocked.dropFirst())
        await fixture.book.setBlocked(earlier)
        fixture.clock.advance(by: .seconds(5))

        await fixture.book.setBlocked(blocked)

        #expect(fixture.lineRequests.count == 2)
        let request = try #require(fixture.lineRequests.last)
        let entries = try await entries(of: request, on: fixture, for: blocked)
        let until = try #require(request.timestamp) + Self.lineLife
        #expect(entries.count == 2)
        #expect(Self.withoutKey(entries[blocked[0]]) == Self.denying(until: until))
        #expect(Self.withoutKey(entries[blocked[64]]) == Self.lifting)
    }

    // MARK: Lifting

    @Test func anEmptyListLiftsEveryBlock() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(2, on: fixture)
        await fixture.book.setBlocked(blocked)
        fixture.clock.advance(by: .seconds(5))

        await fixture.book.setBlocked([])

        #expect(fixture.lineRequests.count == 2)
        let request = try #require(fixture.lineRequests.last)
        let entries = try await entries(of: request, on: fixture, for: blocked)
        #expect(entries.count == 2)
        for audience in blocked {
            #expect(Self.withoutKey(entries[audience]) == Self.lifting)
        }
        let installKey = try await fixture.installKey()
        #expect(try PushPassBookFixture.isSignedAsTheFormatSays(request, by: installKey, under: fixture.labels.lines))
    }

    @Test func aLiftedBlockTheRelayTookIsntSentAgain() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(1, on: fixture)
        await fixture.book.setBlocked(blocked)
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.setBlocked([])

        fixture.advance(days: 340)
        _ = await fixture.book.renewDue()

        #expect(fixture.lineRequests.count == 2)
    }

    @Test func anEmptyListLeavesRevokedAudiencesDenied() async throws {
        let fixture = PushPassBookFixture()
        let people = try await audiences(2, on: fixture)
        let (revoked, blocked) = (people[0], people[1])
        await fixture.book.revoke(revoked)
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.setBlocked([blocked])
        fixture.clock.advance(by: .seconds(5))

        await fixture.book.setBlocked([])

        #expect(fixture.lineRequests.count == 3)
        let request = try #require(fixture.lineRequests.last)
        let entries = try await entries(of: request, on: fixture, for: people)
        #expect(entries.keys.sorted { $0.bytes.lexicographicallyPrecedes($1.bytes) } == [blocked])
        #expect(Self.withoutKey(entries[blocked]) == Self.lifting)
    }

    @Test func blockingARevokedAudienceSendsNoLine() async throws {
        let fixture = PushPassBookFixture()
        let revoked = try await audiences(1, on: fixture)
        await fixture.book.revoke(revoked[0])
        fixture.clock.advance(by: .seconds(5))

        await fixture.book.setBlocked(revoked)
        await fixture.book.setBlocked([])

        #expect(fixture.lineRequests.count == 1)
    }

    @Test func aBlockedAudienceRevokedAfterStaysDeniedWhenTheBlockIsLifted() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(1, on: fixture)
        await fixture.book.setBlocked(blocked)
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.revoke(blocked[0])
        fixture.clock.advance(by: .seconds(5))
        let sent = fixture.lineRequests.count

        await fixture.book.setBlocked([])

        #expect(fixture.lineRequests.count == sent)
        await #expect(throws: NotificationError.audienceRevoked) {
            try await fixture.book.pass(for: blocked[0], classes: Self.calls)
        }
    }

    @Test func aBlockedAudienceIsntRevoked() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(1, on: fixture)

        await fixture.book.setBlocked(blocked)

        _ = try await fixture.book.pass(for: blocked[0], classes: Self.calls)
    }

    // MARK: Keeping blocks

    @Test func aBlockGoesAgainBeforeTheRelayWouldDropItAsLongAsItLasts() async throws {
        let fixture = PushPassBookFixture()
        let blocked = try await audiences(1, on: fixture)
        await fixture.book.setBlocked(blocked)

        fixture.advance(days: 340)
        _ = await fixture.book.renewDue()
        fixture.advance(days: 340)
        _ = await fixture.book.renewDue()

        let requests = fixture.lineRequests
        #expect(requests.count == 3)
        let last = try #require(requests.last)
        let entries = try await entries(of: last, on: fixture, for: blocked)
        let until = try #require(last.timestamp) + Self.lineLife
        #expect(Self.withoutKey(entries[blocked[0]]) == Self.denying(until: until))
    }

    // MARK: The vector

    @Test(arguments: ["set-deny", "set-deny-several", "set-most-entries"])
    func theBlocksRequestIsTheRelayVectorsByteForByte(_ name: String) async throws {
        let sample = try #require(PushPassVectorTests.setSamples.first { $0.name == name })
        let vector = try PushPassVectorTests.made(sample)
        let fixture = PushPassBookFixture()
        try await KeyRing<SigningKey>(secrets: fixture.secrets, namespace: "push-install")
            .save(try sample.installKey(), named: "install")

        await fixture.book.setBlocked(sample.audiences.reversed())

        // The request's ID is the book's own, and its signature differs on every run: both are left out, and the
        // book's ID put in place of the vector's in what's signed.
        let request = try #require(fixture.lineRequests.only)
        let id = try #require(request.id)
        let isCompared = { (field: (key: String, value: JSONValue)) in field.key != "id" && field.key != "sig" }
        #expect(request.fields.filter(isCompared) == vector.request.filter(isCompared))
        var message = vector.message
        message.replaceSubrange(sample.label.count..<(sample.label.count + id.count), with: id)
        #expect(try PushPassBookFixture.signedBytes(of: request, under: sample.label) == message)
        let installKey = try sample.installKey().verifyingKey
        #expect(try PushPassBookFixture.isSignedAsTheFormatSays(request, by: installKey, under: sample.label))
    }
}

extension PushPassBookFixture {
    /// The labels the fixture's relay and book are bound to.
    var labels: PushRelayConfiguration.Labels {
        relay.server.labels
    }

    /// Whether `request`'s signature is `installKey`'s over what the relay's format says it covers, worked out from
    /// the request's own fields: the label, the ID, the time, its not-before (0 for none), the count, and each entry's
    /// key, deny, quiet-until and until.
    static func isSignedAsTheFormatSays(
        _ request: ScriptedPushRelay.Received,
        by installKey: VerifyingKey,
        under label: Data
    ) throws -> Bool {
        guard case .string(let text)? = request.fields["sig"] else { return false }
        let signature = try Signature(base64URLEncoded: text)
        return installKey.isValidSignature(signature, for: try signedBytes(of: request, under: label))
    }

    /// What the relay's format says `request`'s signature covers, under `label`.
    static func signedBytes(of request: ScriptedPushRelay.Received, under label: Data) throws -> Data {
        var notBefore: Int64 = 0
        if let value = request.fields["not_before"] {
            guard case .number(let number) = value else { throw FormatMismatch() }
            notBefore = try #require(Int64(exactly: number))
        }
        let entries = PushPassBookFixture.entries(of: request)
        var signed = label + (try #require(request.id))
        signed += bigEndian(try #require(request.timestamp)) + bigEndian(notBefore) + [UInt8(entries.count)]
        for entry in entries {
            guard case .string(let key)? = entry["k"], case .bool(let deny)? = entry["deny"],
                  case .number(let quiet)? = entry["quiet_until"], case .number(let until)? = entry["until"] else {
                throw FormatMismatch()
            }
            signed += try Base64URL.decode(key) + [deny ? 1 : 0]
            signed += bigEndian(try #require(Int64(exactly: quiet))) + bigEndian(try #require(Int64(exactly: until)))
        }
        return signed
    }

    /// A request whose fields aren't in the relay's format.
    struct FormatMismatch: Error {}
}

extension Collection {
    /// The one element, or nil when there are none or several.
    fileprivate var only: Element? {
        count == 1 ? first : nil
    }
}
