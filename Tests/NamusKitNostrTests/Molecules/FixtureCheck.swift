import Foundation
@testable import NamusKitNostr
import NamusKitWire

// How this kit reads other implementations' conformance fixtures (see `Conformance`), for ConformanceInputTests: each
// check returns what this kit refuses, by entry, so the tests of the fixtures expect nothing and the tests of the
// checks expect what a changed entry gives.

/// A way an entry of another implementation's fixture isn't what this kit makes of it, in the words a problem gives.
struct Mismatch: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }

    /// Throws a mismatch saying `what` unless `condition` holds.
    static func unless(_ condition: Bool, _ what: @autoclosure () -> String) throws(Mismatch) {
        guard condition else { throw Mismatch(what()) }
    }
}

/// How this kit checks another implementation's fixtures. Each check returns its problems, one for each entry this kit
/// refuses, naming the entry and then the first thing refused: an error this kit threw reading it, or a ``Mismatch``.
/// So a test of a fixture expects none, and the checks' own tests expect the ones a changed entry gives.
enum FixtureCheck {
    /// The problems of `entries`: for each one `check` throws on, its name from `name`, then what was thrown. A check
    /// may wait, as opening a gift wrap through a signer does.
    static func problems<Entry>(
        in entries: [Entry],
        named name: (Entry) -> String,
        _ check: (Entry) async throws -> Void
    ) async -> [String] {
        var problems: [String] = []
        for entry in entries {
            do {
                try await check(entry)
            } catch {
                problems.append("\(name(entry)): \(error)")
            }
        }
        return problems
    }

    /// The key of the person a fixture calls `name`; a mismatch when the fixtures have no one by that name.
    static func person(_ name: String) throws(Mismatch) -> PrivateKey {
        guard let key = Conformance.people[name] else { throw Mismatch("no one in the fixtures is called \(name)") }
        return key
    }

    /// What this kit refuses in a fixture's keys: a person of the fixtures with no key, someone else, and each form a
    /// key is given in that this kit doesn't read as the key the person's seed gives. Forms left out aren't checked.
    static func keys(_ keys: [String: KeyFixture]) async -> [String] {
        let missing = Conformance.people.keys.sorted().filter { keys[$0] == nil }.map { "\($0): no key" }
        return await missing + problems(in: keys.keys.sorted(), named: \.self) { name in
            guard let key = keys[name] else { return }
            let ours = try person(name)
            let publicKey = try PublicKey(hexEncoded: key.publicKey)
            try Mismatch.unless(publicKey == ours.publicKey, "its public key isn't the seed's")
            if let npub = key.npub {
                try Mismatch.unless(PublicKey(npub: npub) == ours.publicKey, "its npub isn't the seed's key")
            }
            if let secretKey = key.secretKey {
                try Mismatch.unless(secretKey == Hex.encode(ours.rawRepresentation), "its secret key isn't the seed's")
            }
            if let nsec = key.nsec {
                let secret = try PrivateKey(nsec: nsec)
                try Mismatch.unless(secret.rawRepresentation == ours.rawRepresentation, "its nsec isn't the seed's key")
            }
        }
    }

    /// What this kit refuses in signed events, as ``event(_:)`` reads each.
    static func events(_ entries: [EventsFixture.Entry]) async -> [String] {
        await problems(in: entries, named: \.name) { _ = try event($0) }
    }

    /// The event `entry` holds, as this kit reads it. Throws when its JSON isn't an event whose ID and signature this
    /// kit verifies, signed by the person the entry names; when its kind's class isn't the entry's; when this kit
    /// writes it as another JSON value; or, where the entry gives a NIP-19 note, when that isn't the event's ID.
    static func event(_ entry: EventsFixture.Entry) throws -> Event {
        let event = try Event(parsing: Data(entry.json.utf8))
        let signer = try person(entry.signer).publicKey
        try Mismatch.unless(event.author == signer, "another key than \(entry.signer)'s signed it")
        let classes = [event.kind.isReplaceable, event.kind.isEphemeral, event.kind.isAddressable]
        try Mismatch.unless(
            classes == [entry.replaceable, entry.ephemeral, entry.addressable],
            "its kind's class isn't the entry's"
        )
        // Written again by this kit, it's the same JSON value, whatever the order of its keys.
        let written = try JSONValue(parsing: Data(event.jsonText.utf8))
        try Mismatch.unless(written == JSONValue(parsing: Data(entry.json.utf8)), "this kit writes it as another value")
        if let note = entry.note {
            try Mismatch.unless(Event.ID(note: note) == event.id && event.id.note == note, "its note isn't its ID")
        }
        return event
    }

    /// What this kit refuses in conversation keys: a pair of the fixtures' people with no key, and a key that isn't the
    /// one this kit agrees for its pair.
    static func agreements(_ agreements: [NIP44Fixture.Agreement]) async -> [String] {
        let pair: (NIP44Fixture.Agreement) -> String = { "\($0.privateKey) with \($0.publicKey)" }
        let given = Set(agreements.map(pair))
        let missing = Conformance.agreements.map { "\($0.0) with \($0.1)" }.filter { given.contains($0) == false }
        return await missing.map { "\($0): no conversation key" } + problems(in: agreements, named: pair) { agreement in
            let key = try ConversationKey(
                privateKey: person(agreement.privateKey),
                publicKey: person(agreement.publicKey).publicKey
            )
            let agreed = Hex.encode(key.rawRepresentation)
            try Mismatch.unless(agreed == agreement.conversationKey, "this kit agrees another")
        }
    }

    /// What this kit refuses in NIP-44 payloads: one it doesn't open to the entry's text under its default limits, as
    /// an app that doesn't change them opens it, or that sealing the text again with the entry's nonce doesn't give.
    static func payloads(_ payloads: [NIP44Fixture.Payload]) async -> [String] {
        await problems(in: payloads, named: \.name) { payload in
            let sender = try person(payload.sender)
            let recipient = try person(payload.recipient)
            let opened = try ConversationKey(privateKey: recipient, publicKey: sender.publicKey).open(payload.payload)
            try Mismatch.unless(Array(opened.utf8) == Array(payload.plaintext.utf8), "it opens to other text")
            let sealing = try ConversationKey(
                privateKey: sender,
                publicKey: recipient.publicKey,
                limits: Conformance.sealingLimits
            )
            let sealed = try sealing.seal(payload.plaintext, nonce: Hex.decode(payload.nonce))
            try Mismatch.unless(sealed == payload.payload, "its text sealed again with its nonce is another payload")
        }
    }

    /// What this kit refuses in the payloads of text longer than NIP-44's two-byte length carries, sealed with its
    /// six-byte length: one it doesn't open under its default limits, or opens under a limit the two-byte length
    /// carries. Payloads with no such text are refused too.
    static func sixByteLengths(_ payloads: [NIP44Fixture.Payload]) async -> [String] {
        let longestTwoByte = ConversationKey.Limits.longestShortLength
        let long = payloads.filter { $0.plaintext.utf8.count > longestTwoByte }
        guard long.isEmpty == false else { return ["no payload holds text longer than the two-byte length carries"] }
        let twoByteOnly = ConversationKey.Limits(maximumOpenedLength: longestTwoByte)
        return await problems(in: long, named: \.name) { payload in
            let recipient = try person(payload.recipient)
            let sender = try person(payload.sender).publicKey
            let opened = try ConversationKey(privateKey: recipient, publicKey: sender).open(payload.payload)
            try Mismatch.unless(Array(opened.utf8) == Array(payload.plaintext.utf8), "it opens to other text")
            let strict = try ConversationKey(privateKey: recipient, publicKey: sender, limits: twoByteOnly)
            let refusal = Result { () throws(NostrError) in try strict.open(payload.payload) }
            try Mismatch.unless(refusal == .failure(.invalidPlaintextLength), "a two-byte limit doesn't refuse it")
        }
    }

    /// What this kit refuses in gift wraps, as ``seal(of:in:)`` opens each.
    static func wraps(_ fixture: GiftWrapsFixture) async -> [String] {
        await problems(in: fixture.wraps, named: \.name) { _ = try await seal(of: $0, in: fixture) }
    }

    /// The JSON of the seal in `entry`'s gift wrap, as this kit opens it. Throws when the wrap isn't an event this kit
    /// verifies; when this kit doesn't unwrap it through its recipient's signer, under the default limits, to the
    /// entry's rumor from its sender; when it doesn't name its recipient first; or when it or its seal is dated outside
    /// the fixture's spread before its `now`.
    static func seal(of entry: GiftWrapsFixture.Wrap, in fixture: GiftWrapsFixture) async throws -> String {
        let recipient = try person(entry.recipient)
        let sender = try person(entry.sender)
        let wrap = try Event(parsing: Data(entry.wrap.utf8))
        let expected = try UnsignedEvent(parsing: Data(entry.rumor.utf8))
        // The default limits, as an app that doesn't change them unwraps.
        let rumor = try await GiftWrapping().unwrap(wrap, with: LocalSigner(recipient))
        let sameContent = Array(rumor.content.utf8) == Array(expected.content.utf8)
        try Mismatch.unless(rumor == expected && sameContent, "it holds another rumor")
        try Mismatch.unless(rumor.author == sender.publicKey, "its rumor isn't \(entry.sender)'s")
        try Mismatch.unless(wrap.tags.first == .publicKey(recipient.publicKey), "it doesn't name its recipient first")

        let sealJSON = try ConversationKey(privateKey: recipient, publicKey: wrap.author).open(wrap.content)
        let seal = try Event(parsing: Data(sealJSON.utf8))
        try Mismatch.unless(seal.author == sender.publicKey, "its seal isn't \(entry.sender)'s")
        let latest = Date(timeIntervalSince1970: TimeInterval(fixture.now))
        let dates = latest.addingTimeInterval(-TimeInterval(fixture.dateSpread))...latest
        let inSpread = dates.contains(wrap.createdAt) && dates.contains(seal.createdAt)
        try Mismatch.unless(inSpread, "it's dated outside the spread")
        return sealJSON
    }
}
