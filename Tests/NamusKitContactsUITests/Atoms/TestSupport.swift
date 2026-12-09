import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitTesting
import Observation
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

/// Mutes kept in memory, as they were set, which can fail on command.
final class RecordingMutes: MuteStore {
    private struct State {
        var ends: [Fingerprint: Date] = [:]
        var error: TestFailure?
    }

    private let state = Mutex(State())

    /// The mutes kept now.
    var ends: [Fingerprint: Date] {
        state.withLock { $0.ends }
    }

    /// Makes every call from now on throw.
    func fail() {
        state.withLock { $0.error = TestFailure() }
    }

    func muteEnd(for person: Fingerprint) async throws -> Date? {
        try state.withLock { current in
            if let error = current.error { throw error }
            return current.ends[person]
        }
    }

    func mute(_ person: Fingerprint, until end: Date) async throws {
        try state.withLock { current in
            if let error = current.error { throw error }
            current.ends[person] = end
        }
    }

    func unmute(_ person: Fingerprint) async throws {
        try state.withLock { current in
            if let error = current.error { throw error }
            current.ends[person] = nil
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

/// Waits until `condition` holds, without sleeping or polling: it reads the condition again each time an observable
/// value it reads changes. A suite's time limit ends a wait that never comes.
@MainActor
func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
    while true {
        let holds = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = Once()
            let holds = withObservationTracking {
                condition()
            } onChange: {
                if once.take() {
                    continuation.resume(returning: false)
                }
            }
            if holds, once.take() {
                continuation.resume(returning: true)
            }
        }
        if holds {
            return
        }
    }
}

/// Lets one of two callers through.
private final class Once: Sendable {
    private let isTaken = Mutex(false)

    func take() -> Bool {
        isTaken.withLock { isTaken in
            defer { isTaken = true }
            return !isTaken
        }
    }
}
