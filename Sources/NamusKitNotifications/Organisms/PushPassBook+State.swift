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

    /// Keeps `state` as the book's, and saves it.
    func save(_ state: State) {
        saved = state
        store.save(state.data, to: storeKey)
    }
}

extension PushPassBook {
    /// What a book saves: the device's tokens, the passes it made, and its lines on the relay.
    struct State: Codable, Equatable {
        /// The device's alert token; nil for none.
        var alertToken: Data?
        /// The device's VoIP token; nil for none.
        var voipToken: Data?
        /// Counts the changes of the tokens, so a pass made before the last one is due.
        var tokenEpoch = 0
        /// The pass made for each audience.
        var given: [PassAudience: Given] = [:]
        /// The line of each revoked audience.
        var lines: [PassAudience: Line] = [:]
        /// The relay's state's generation, as its last answer that carried one gave it.
        var generation: String?
        /// When the relay last answered the book, by its clock, in whole seconds since 1970: its generation is known as
        /// of then. Nil before it ever has.
        var heardAt: Int64?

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
        /// The tokens' epoch it was made in.
        var tokenEpoch: Int
    }

    /// A revoked audience's line on the relay.
    struct Line: Codable, Equatable {
        /// When the relay drops it unless it's sent again, in whole seconds since 1970; nil until the relay took it.
        var until: Int64?
        /// Whether it waits to be sent.
        var isPending: Bool
        /// When its audience was revoked, by the relay's clock, in whole seconds since 1970, or the date its last pass
        /// carried when that's later, as one made by a clock that was fast: no pass made for the audience is dated
        /// after it, and the line matters until a pass dated then has lapsed.
        var revokedAt: Int64
    }
}

/// The versions of the format a pass book saves itself in.
private enum StateVersion: UInt8 {
    /// JSON.
    case first = 1
}
