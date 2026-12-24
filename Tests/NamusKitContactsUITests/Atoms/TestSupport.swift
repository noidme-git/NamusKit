import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitContactsUI

/// An error a test makes something throw.
struct TestFailure: Error, Equatable {}

/// The date tests start at: a whole second, so invites, which carry whole seconds, keep it exactly.
let testStartDate = Date(timeIntervalSince1970: 1_767_225_600)

/// The people tests name, each with keys worked out from their name, the same on every run.
enum Cast {
    /// The person using the app.
    static let person = Identity(testSeed: "me")
    static let ada = Identity(testSeed: "ada")
    static let bob = Identity(testSeed: "bob")
    static let cleo = Identity(testSeed: "cleo")
    static let dev = Identity(testSeed: "dev")
    static let eve = Identity(testSeed: "eve")
}

extension Identity {
    /// The fingerprint of the identity's public half.
    var id: Fingerprint {
        fingerprint
    }
}

/// A contact made for a test.
func makeContact(
    _ identity: Identity,
    name: String? = nil,
    nickname: String? = nil,
    isVerified: Bool = false,
    dateAdded: Date = testStartDate
) -> Contact {
    Contact(
        publicIdentity: identity.publicIdentity,
        profile: Profile(name: name),
        nickname: nickname,
        isVerified: isVerified,
        dateAdded: dateAdded
    )
}

/// Takes the requests and acceptances the models hand over, or refuses them on command.
final class RecordingDelivery: ContactMessageDelivery {
    private struct State {
        var messages: [ContactMessage] = []
        var error: TestFailure?
    }

    private let state = Mutex(State())

    /// What was handed over, in order.
    var messages: [ContactMessage] {
        state.withLock { $0.messages }
    }

    /// Makes every delivery from now on throw.
    func fail() {
        state.withLock { $0.error = TestFailure() }
    }

    func deliver(_ message: ContactMessage) async throws {
        try state.withLock { current in
            if let error = current.error { throw error }
            current.messages.append(message)
        }
    }
}

/// A value a test changes while a model reads it, from a closure it was given.
final class Shared<Value: Sendable>: Sendable {
    private let mutex: Mutex<Value>

    init(_ value: Value) {
        mutex = Mutex(value)
    }

    var value: Value {
        get { mutex.withLock { $0 } }
        set { mutex.withLock { $0 = newValue } }
    }
}
