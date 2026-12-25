import Foundation
import NamusKitWire

// What a pass book saves, and how it reads and writes it.

extension PushPassBook {
    // MARK: Saving

    /// The book as saved, read from the store the first time.
    func currentState() -> State {
        if let saved { return saved }
        var read = State()
        if let data = store.load(storeKey) {
            if let state = State(data: data) {
                read = state
            } else {
                log.warning("Couldn't read the passes and lines saved before: they're replaced at the next change")
            }
        }
        saved = read
        return read
    }

    /// Keeps `state` as the book's, and saves it; once a data wipe has erased the book, it keeps nothing.
    func save(_ state: State) {
        guard !isErased else { return }
        saved = state
        store.save(state.data, to: storeKey)
    }
}

extension PushPassBook {
    /// What a book saves: the device's tokens, the passes it made, its lines on the relay, and its withdrawal from it.
    struct State: Codable, Equatable {
        /// The device's alert token; nil for none.
        var alertToken: Data?
        /// The device's VoIP token; nil for none.
        var voipToken: Data?
        /// Counts the changes of the tokens, so a pass made before the last one is due.
        var tokenEpoch = 0
        /// The pass made for each audience.
        var given: [PassAudience: Given] = [:]
        /// The line of each revoked or blocked audience, and of each whose block is being lifted.
        var lines: [PassAudience: Line] = [:]
        /// Where the request that no pass made before it counts stands, once the install withdraws from the relay; nil
        /// before.
        var withdrawal: Withdrawal?
        /// The relay's state's generation, as its last answer that carried one gave it.
        var generation: String?
        /// When the relay last answered the book, by its clock, in whole seconds since 1970: its generation is known as
        /// of then. Nil before it ever has.
        var heardAt: Int64?

        /// The time before which no pass the install made counts, once the relay took the withdrawal; nil before.
        var notBefore: Int64? {
            if case .taken(let notBefore)? = withdrawal { notBefore } else { nil }
        }

        /// The audience the public pass carries, while there is one: a random one of its own, never
        /// ``PassAudience/everyone``'s, and a new one for each public pass made after a revoke, which the revoke's line
        /// doesn't name. Passes and lines are kept under the audiences their passes carry.
        var publicAudience: PassAudience? {
            given.first { $0.value.binding != nil }?.key
        }

        private static let format = EnvelopeFormat<StateVersion>()

        init() {}

        /// The book saved as `data`, or nil when it isn't a book in a version this one reads.
        init?(data: Data) {
            guard case .known(.first, let payload)? = try? Self.format.decode(data),
                  let state = try? JSONDecoder().decode(Self.self, from: payload) else { return nil }
            self = state
        }

        /// The book as saved.
        var data: Data {
            // Encoding these values can't fail, and a one-byte version number is always in range.
            let payload = (try? JSONEncoder().encode(self)) ?? Data()
            return (try? Self.format.encode(payload, version: .first)) ?? Data()
        }
    }

    /// A pass the book made.
    struct Given: Codable, Equatable {
        /// The pass, as given.
        var pass: PushPass
        /// When it was made, in whole seconds since 1970.
        var madeAt: Int64
        /// The latest date any pass made for its audience carried, this one or one before it, in whole seconds since
        /// 1970. One made while the device's clock was fast is dated later than the one made again once the relay said
        /// so, and its holder may keep it.
        var latestDate: Int64
        /// The tokens' epoch it was made in.
        var tokenEpoch: Int
        /// What a public pass is bound to; nil for a pass made for one person.
        var binding: PublicBinding?
    }

    /// What the public pass is bound to: the key a push through it proves a write to, and the app the relay takes it
    /// for.
    struct PublicBinding: Codable, Equatable {
        /// The 32 bytes of the key a push through the pass proves a write to.
        var boundKey: Data
        /// The app's ID on the relay that the pass carries, as the client's configuration named it.
        var appID: String
    }

    /// An audience's line on the relay.
    struct Line: Codable, Equatable {
        /// What it asks.
        var kind: LineKind
        /// When the relay drops it unless it's sent again, in whole seconds since 1970; nil until the relay took it.
        var until: Int64?
        /// Whether it waits to be sent.
        var isPending: Bool

        /// Whether it denies its audience's passes, rather than taking the line away.
        var denies: Bool {
            kind != .released
        }

        /// Whether its audience was revoked.
        var isRevoked: Bool {
            if case .revoked = kind { true } else { false }
        }
    }

    /// What a line asks of the relay.
    enum LineKind: Codable, Equatable {
        /// Deny every pass made for the audience, which was revoked at this time by the relay's clock, in whole seconds
        /// since 1970, or at the latest date any pass made for it carried when that's later, as one made by a clock
        /// that was fast: no pass made for the audience is dated after it, and the line matters until a pass dated
        /// then has lapsed.
        case revoked(since: Int64)
        /// Deny every pass made for the audience while the app blocks it.
        case blocked
        /// Take the line away: the audience's block is lifted, or the install withdraws from the relay. It's forgotten
        /// once the relay takes it.
        case released
    }

    /// Where the request that no pass made before it counts stands.
    enum Withdrawal: Codable, Equatable {
        /// It waits to be sent.
        case pending
        /// The relay took it, stamped with this time by the relay's clock, in whole seconds since 1970: no pass dated
        /// before it counts, and one dated at or after it, as by a device clock that was fast, still does.
        case taken(notBefore: Int64)
        /// The relay refused it alone, so it goes no more.
        case refused
    }
}

/// The versions of the format a pass book saves itself in.
private enum StateVersion: UInt8 {
    /// JSON.
    case first = 1
}
