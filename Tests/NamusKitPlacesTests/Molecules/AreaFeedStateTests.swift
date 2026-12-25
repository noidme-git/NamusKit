import Foundation
import NamusKitCore
import NamusKitPlaces
import Testing

/// The posts a feed shows, as Core's shared reducer keeps them: each post's latest version, newest first. These tests
/// check how a post, a deletion and the policy reach that reducer; Core's own tests, its arrival-order property test
/// among them, check the rules themselves.
@Suite("Area feed state: the latest version of each post, on Core's shared reducer")
struct AreaFeedStateTests {
    /// A feed of text posts.
    typealias Post = AreaPost<String>

    /// The moment every update here arrives at, unless a test says otherwise.
    static let now = testStartDate

    // MARK: Versions

    @Test("Posts run newest first, and equal dates by the lower ID")
    func postsNewestFirstEqualDatesByID() {
        var state = AreaFeedState<String>()
        let changes = [post("b", at: -20), post("c", at: -10), post("a", at: -20)].map {
            state.apply(.post($0), at: Self.now)
        }
        #expect(changes == [true, true, true])
        #expect(state.posts.map(\.id) == [id("c"), id("a"), id("b")])
    }

    @Test("A newer version at an address replaces the one there")
    func newerVersionReplaces() {
        var state = AreaFeedState<String>()
        let first = post("1", at: -20, address: "bicycle")
        let second = post("2", at: -10, address: "bicycle")
        _ = state.apply(.post(first), at: Self.now)
        let changed = state.apply(.post(second), at: Self.now)
        #expect(changed)
        #expect(state.posts == [second])
    }

    @Test("An older version at an address that arrives later changes nothing, and nor does a replay of it")
    func olderVersionIgnored() {
        var state = AreaFeedState<String>()
        let newer = post("2", at: -10, address: "bicycle")
        let older = post("1", at: -20, address: "bicycle")
        _ = state.apply(.post(newer), at: Self.now)
        let changes = [state.apply(.post(older), at: Self.now), state.apply(.post(older), at: Self.now)]
        #expect(changes == [false, false])
        #expect(state.posts == [newer])
    }

    @Test("Of two versions at an address with one date, the one with the lower ID stays, whichever arrives first")
    func equalDatesKeepLowerID() {
        let lower = post("a", at: -10, address: "bicycle")
        let higher = post("b", at: -10, address: "bicycle")

        var higherFirst = AreaFeedState<String>()
        _ = higherFirst.apply(.post(higher), at: Self.now)
        let lowerReplaces = higherFirst.apply(.post(lower), at: Self.now)
        #expect(lowerReplaces)

        var lowerFirst = AreaFeedState<String>()
        _ = lowerFirst.apply(.post(lower), at: Self.now)
        let higherReplaces = lowerFirst.apply(.post(higher), at: Self.now)
        #expect(higherReplaces == false)

        #expect(higherFirst.posts == [lower])
        #expect(lowerFirst.posts == [lower])
    }

    @Test("A post that's already there is ignored")
    func duplicateIgnored() {
        var state = AreaFeedState<String>()
        let notice = post("1", at: -10)
        _ = state.apply(.post(notice), at: Self.now)
        let changed = state.apply(.post(notice), at: Self.now)
        #expect(changed == false)
        #expect(state.posts == [notice])
    }

    @Test("Another author's version at the same address is a post of their own, which replaces nothing")
    func anotherAuthorsAddressIsTheirOwn() {
        var state = AreaFeedState<String>()
        let own = post("1", at: -20, address: "bicycle")
        let other = post("2", by: "someone else", at: -10, address: "bicycle")
        _ = state.apply(.post(own), at: Self.now)
        let changed = state.apply(.post(other), at: Self.now)
        #expect(changed)
        #expect(state.posts == [other, own])
    }

    @Test("A post that has expired when it arrives is ignored")
    func expiredOnArrivalIgnored() {
        var state = AreaFeedState<String>()
        let changed = state.apply(.post(post("1", at: -20, expiringAt: 0)), at: Self.now)
        #expect(changed == false)
        #expect(state.posts.isEmpty)
    }

    @Test("The end of stored posts and the end of the stream change no posts")
    func streamMarkersChangeNothing() {
        var state = AreaFeedState<String>()
        _ = state.apply(.post(post("1", at: -10)), at: Self.now)
        let markers: [Post.Update] = [
            .endOfStoredPosts(isComplete: true), .endOfStoredPosts(isComplete: false), .ended(nil), .ended(.unavailable)
        ]
        let changes = markers.map { state.apply($0, at: Self.now) }
        #expect(changes == [false, false, false, false])
        #expect(state.posts.map(\.id) == [id("1")])
    }

    // MARK: Deletions

    @Test("A deletion by ID removes that post, and a replay of it stays out")
    func idDeletionKeepsThePostOut() {
        var state = AreaFeedState<String>()
        let notice = post("1", at: -20)
        _ = state.apply(.post(notice), at: Self.now)
        let removed = state.apply(.deletion(deletion(of: [.post(id("1"))], at: -10)), at: Self.now)
        let replayed = state.apply(.post(notice), at: Self.now)
        #expect([removed, replayed] == [true, false])
        #expect(state.posts.isEmpty)
    }

    @Test("A deletion at an address removes the versions dated up to it, and keeps out those that arrive later")
    func addressDeletionRemovesUpToItsDate() {
        var state = AreaFeedState<String>()
        _ = state.apply(.post(post("1", at: -30, address: "bicycle")), at: Self.now)
        let removed = state.apply(.deletion(deletion(of: [.address(address("bicycle"))], at: -10)), at: Self.now)
        let late = [post("2", at: -20, address: "bicycle"), post("3", at: -10, address: "bicycle")].map {
            state.apply(.post($0), at: Self.now)
        }
        #expect(removed)
        #expect(late == [false, false])
        #expect(state.posts.isEmpty)
    }

    @Test("A version published at an address after its deletion comes back")
    func republishAfterDeletionComesBack() {
        var state = AreaFeedState<String>()
        _ = state.apply(.post(post("1", at: -30, address: "bicycle")), at: Self.now)
        _ = state.apply(.deletion(deletion(of: [.address(address("bicycle"))], at: -20)), at: Self.now)
        let republished = post("2", at: -10, address: "bicycle")
        let changed = state.apply(.post(republished), at: Self.now)
        #expect(changed)
        #expect(state.posts == [republished])
    }

    @Test("A deletion by someone other than a post's author changes nothing, by ID or at its address")
    func deletionByAnotherAuthorIgnored() {
        var state = AreaFeedState<String>()
        let listing = post("1", at: -20, address: "bicycle")
        _ = state.apply(.post(listing), at: Self.now)
        let targets: Set<Post.Target> = [.post(id("1")), .address(address("bicycle"))]
        let changed = state.apply(.deletion(deletion(by: "someone else", of: targets, at: -10)), at: Self.now)
        #expect(changed == false)
        #expect(state.posts == [listing])
    }

    // MARK: Expiry

    @Test("Advancing time removes the posts that expired by then, and only those")
    func advanceRemovesAtExpiry() {
        var state = AreaFeedState<String>()
        let expiring = post("1", at: -20, expiringAt: 60)
        let lasting = post("2", at: -10)
        _ = state.apply(.post(expiring), at: Self.now)
        _ = state.apply(.post(lasting), at: Self.now)
        let early = state.advance(to: Self.now.addingTimeInterval(59))
        let atExpiry = state.advance(to: Self.now.addingTimeInterval(60))
        #expect([early, atExpiry] == [false, true])
        #expect(state.posts == [lasting])
    }

    @Test("A replay of a post that expired stays out, even when it arrives before its expiry")
    func replayOfExpiredIgnored() {
        var state = AreaFeedState<String>()
        let notice = post("1", at: -20, expiringAt: 60)
        _ = state.apply(.post(notice), at: Self.now)
        _ = state.advance(to: Self.now.addingTimeInterval(60))
        let replayed = state.apply(.post(notice), at: Self.now)
        #expect(replayed == false)
        #expect(state.posts.isEmpty)
    }

    @Test("The next expiry is the earliest of the posts there, and there's none while no post expires")
    func nextExpirationIsEarliest() {
        var state = AreaFeedState<String>()
        _ = state.apply(.post(post("1", at: -30)), at: Self.now)
        #expect(state.nextExpirationDate == nil)
        for post in [post("2", at: -20, expiringAt: 120), post("3", at: -10, expiringAt: 60)] {
            _ = state.apply(.post(post), at: Self.now)
        }
        #expect(state.nextExpirationDate == Self.now.addingTimeInterval(60))
    }

    // MARK: The policy

    @Test("A post dated past its arrival and the allowed skew, 15 minutes by default, is ignored; one at it counts")
    func beyondSkewIgnored() {
        var standard = AreaFeedState<String>()
        let beyond = standard.apply(.post(post("1", at: 901)), at: Self.now)
        let atTheLimit = standard.apply(.post(post("2", at: 900)), at: Self.now)
        var strict = AreaFeedState<String>(policy: .init(allowedClockSkew: .seconds(60)))
        let beyondStrict = strict.apply(.post(post("3", at: 61)), at: Self.now)
        #expect([beyond, atTheLimit, beyondStrict] == [false, true, false])
        #expect(standard.posts.map(\.id) == [id("2")])
    }

    @Test("Past the capacity, 1,000 by default, the oldest post goes, and a policy without one keeps every post")
    func capacityKeepsNewest() {
        let posts = (1...1_001).map { post("\($0)", at: TimeInterval($0 - 2_000)) }
        var standard = AreaFeedState<String>()
        var unbounded = AreaFeedState<String>(policy: .init(capacity: nil))
        for post in posts {
            _ = standard.apply(.post(post), at: Self.now)
            _ = unbounded.apply(.post(post), at: Self.now)
        }
        let olderThanEvery = standard.apply(.post(post("0", at: -2_000)), at: Self.now)
        #expect(olderThanEvery == false)
        #expect(standard.posts == posts.dropFirst().reversed())
        #expect(unbounded.posts.count == 1_001)
    }

    @Test("A capacity below zero is kept as zero, so two policies that keep the same compare equal")
    func capacityBelowZeroIsZero() {
        let belowZero = AreaFeedState<String>.Policy(capacity: -1, tombstoneCapacity: -1)
        #expect(belowZero.capacity == 0)
        #expect(belowZero.tombstoneCapacity == 0)
        #expect(belowZero == AreaFeedState<String>.Policy(capacity: 0, tombstoneCapacity: 0))
    }

    @Test("Past the tombstone capacity, the oldest deletion is forgotten first, so a replay of its post comes back")
    func tombstonesBounded() {
        var state = AreaFeedState<String>(policy: .init(tombstoneCapacity: 2))
        let posts = [post("1", at: -30), post("2", at: -20), post("3", at: -10)]
        for post in posts {
            _ = state.apply(.post(post), at: Self.now)
            _ = state.apply(.deletion(deletion(of: [.post(post.id)], at: -5)), at: Self.now)
        }
        let replays = posts.map { state.apply(.post($0), at: Self.now) }
        #expect(replays == [true, false, false])
        #expect(state.posts == [posts[0]])
    }
}

// MARK: Posts made in one line

/// A post's ID from text the test knows is admitted.
private func id(_ text: String) -> AreaPost<String>.ID {
    guard let id = AreaPost<String>.ID(rawValue: text) else { preconditionFailure("A test ID is refused: \(text)") }
    return id
}

/// A person from text the test knows is admitted.
private func person(_ text: String) -> PersonID {
    guard let person = PersonID(rawValue: text) else { preconditionFailure("A test person is refused: \(text)") }
    return person
}

/// An address from text the test knows is admitted.
private func address(_ text: String) -> AreaPost<String>.Address {
    guard let address = AreaPost<String>.Address(rawValue: text) else {
        preconditionFailure("A test address is refused: \(text)")
    }
    return address
}

/// A deletion by `author` of `targets`, dated `seconds` from the tests' moment of arrival.
private func deletion(
    by author: String = "author",
    of targets: Set<AreaPost<String>.Target>,
    at seconds: TimeInterval
) -> AreaPost<String>.Deletion {
    AreaPost.Deletion(
        author: person(author), targets: targets, date: AreaFeedStateTests.now.addingTimeInterval(seconds)
    )
}

/// A post by `author`, made `seconds` from the tests' moment of arrival, at `address` if it's replaceable, and
/// expiring `expiringAt` seconds from that moment if it expires.
private func post(
    _ text: String,
    by author: String = "author",
    at seconds: TimeInterval,
    address: String? = nil,
    expiringAt expiration: TimeInterval? = nil
) -> AreaPost<String> {
    AreaPost(
        id: id(text),
        author: person(author),
        address: address.map(NamusKitPlacesTests.address),
        scope: AreaScope(Places.jutland, lengths: 3...6),
        creationDate: AreaFeedStateTests.now.addingTimeInterval(seconds),
        expirationDate: expiration.map { AreaFeedStateTests.now.addingTimeInterval($0) },
        body: "Post \(text)"
    )
}
