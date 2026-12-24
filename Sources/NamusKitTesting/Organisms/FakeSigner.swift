import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitNostr
import Synchronization

/// A signer for tests: it answers as its key does, after a delay on the test's clock, or refuses, times out, or answers
/// wrongly, as the test says, and records every request.
///
/// It stands in for a signer kept elsewhere, such as a signer app that waits for the person, so a test can drive the
/// code that signs through one: what it does while the signer waits, when the signer says no, and when its answer
/// can't be trusted.
///
/// ```swift
/// let clock = ManualClock()
/// let alice = PrivateKey(testSeed: "alice")
/// let signer = FakeSigner(alice, answers: [.correct, .refusal], delay: .seconds(3), clock: clock)
///
/// let message = UnsignedEvent.directMessage("Hi", from: alice.publicKey, to: [bob], createdAt: .now)
/// let wrapping = Task { try await GiftWrapping().wrap(message, for: bob, sealedBy: signer, at: .now) }
/// await clock.waitForSleepers(count: 1)        // the signer is asked to seal
/// clock.advance(by: .seconds(3))
/// await clock.waitForSleepers(count: 1)        // then to sign the seal, which it refuses
/// clock.advance(by: .seconds(3))
/// await #expect(throws: SignerError.refused) { try await wrapping.value }
/// ```
///
/// It answers the requests in the order they come with the ``Answer``s it's given, then every later one with its
/// `fallback`. A request cancelled while it waits ends with ``SignerError/cancelled``.
///
/// Its signatures are the same on every run: a key signs an event with one signature, made with the fixed auxiliary
/// randomness BIP-340 allows, so a file that holds one, such as a relay vector, doesn't change from run to run. Like
/// any BIP-340 signature, it's checked, never compared, by code that reads it. What it seals still differs each time.
public final class FakeSigner: NostrSigner, Sendable {
    /// How the signer answers one request.
    public enum Answer: Sendable, Hashable {
        /// As its key does: signed, sealed or opened.
        case correct

        /// It refuses, as a person who says no: ``SignerError/refused``.
        case refusal

        /// It gives up waiting for an answer of its own: ``SignerError/timedOut``.
        case timeout

        /// To a request to sign, an event signed by its key, but not the one asked: the one asked, dated a second
        /// later. Its signature is valid, but of another event's ID. Other requests it answers correctly.
        case wrongSignature

        /// As another key does: it signs with that key, so the event's author isn't the one asked, and seals and opens
        /// with it, so the peer can't open what it seals and it can't open what the peer sealed.
        case wrongKey
    }

    /// What the signer was asked.
    public enum Request: Sendable, Hashable {
        /// To sign the event.
        case sign(UnsignedEvent)

        /// To seal the text for the owner of the public key.
        case seal(String, for: PublicKey)

        /// To open the payload, sealed by the owner of the public key.
        case open(String, from: PublicKey)
    }

    private struct State {
        var answers: [Answer]
        var requests: [Request] = []
    }

    /// The public key of the key the signer answers as.
    public let publicKey: PublicKey

    private let key: LocalSigner
    private let otherKey: LocalSigner
    private let fallback: Answer
    private let delay: Duration
    private let state: Mutex<State>
    /// The signer's clock, which times ``delay``.
    private let stopwatch: Stopwatch

    /// Creates a signer for `key`.
    ///
    /// - Parameters:
    ///   - key: The key it signs, seals and opens with when it answers correctly. Use a test key, such as
    ///     `PrivateKey(testSeed: "alice")`.
    ///   - answers: The answers to the first requests, in order; none by default.
    ///   - fallback: The answer to every request after them; ``Answer/correct`` by default.
    ///   - delay: How long it takes to answer each request, on `clock`; none by default.
    ///   - clock: The clock that times the delay: a `ManualClock` lets the test decide when an answer comes. By default
    ///     an `ImmediateClock`, so nothing really waits.
    public init(
        _ key: PrivateKey,
        answers: [Answer] = [],
        fallback: Answer = .correct,
        delay: Duration = .zero,
        clock: some Clock<Duration> = ImmediateClock()
    ) {
        publicKey = key.publicKey
        self.key = LocalSigner(key)
        otherKey = LocalSigner(PrivateKey())
        self.fallback = fallback
        self.delay = delay
        state = Mutex(State(answers: answers))
        stopwatch = Stopwatch(clock)
    }

    /// The requests the signer has received, in the order they came.
    public var requests: [Request] {
        state.withLock { $0.requests }
    }

    /// `event` signed as the request's answer says.
    ///
    /// - Throws: The ``SignerError`` the answer gives, and ``SignerError/cancelled`` when the task is cancelled while
    ///   the signer waits.
    public func sign(_ event: UnsignedEvent) async throws(SignerError) -> Event {
        switch try await respond(to: .sign(event)) {
        case .asKey:
            return try Self.signed(event, by: key)
        case .withAnotherEvent:
            var other = event
            other.createdAt = event.createdAt.addingTimeInterval(1)
            return try Self.signed(other, by: key)
        case .asOtherKey:
            var other = event
            other.author = otherKey.publicKey
            return try Self.signed(other, by: otherKey)
        }
    }

    /// `event` signed by `signer` reproducibly, its protocol errors given as a signer's.
    private static func signed(_ event: UnsignedEvent, by signer: LocalSigner) throws(SignerError) -> Event {
        do throws(NostrError) {
            return try signer.signedReproducibly(event)
        } catch {
            throw .malformed(error)
        }
    }

    /// `text` sealed for the owner of `publicKey` as the request's answer says.
    ///
    /// - Throws: The ``SignerError`` the answer gives, and ``SignerError/cancelled`` when the task is cancelled while
    ///   the signer waits.
    public func seal(_ text: String, for publicKey: PublicKey) async throws(SignerError) -> String {
        let response = try await respond(to: .seal(text, for: publicKey))
        return try await (response == .asOtherKey ? otherKey : key).seal(text, for: publicKey)
    }

    /// The text in `payload` opened as the request's answer says.
    ///
    /// - Throws: The ``SignerError`` the answer gives, and ``SignerError/cancelled`` when the task is cancelled while
    ///   the signer waits.
    public func open(_ payload: String, from publicKey: PublicKey) async throws(SignerError) -> String {
        let response = try await respond(to: .open(payload, from: publicKey))
        return try await (response == .asOtherKey ? otherKey : key).open(payload, from: publicKey)
    }

    /// How the signer answers a request it doesn't fail.
    private enum Response {
        /// As its key does.
        case asKey
        /// With its key, but for another event.
        case withAnotherEvent
        /// As the other key does.
        case asOtherKey
    }

    /// Records `request`, waits the delay, and gives how to answer it, having thrown for an answer that fails it.
    private func respond(to request: Request) async throws(SignerError) -> Response {
        let answer = state.withLock { state in
            state.requests.append(request)
            return state.answers.isEmpty ? fallback : state.answers.removeFirst()
        }
        do {
            try await stopwatch.sleep(for: delay)
        } catch {
            throw .cancelled
        }
        switch answer {
        case .correct: return .asKey
        case .refusal: throw .refused
        case .timeout: throw .timedOut
        case .wrongSignature: return .withAnotherEvent
        case .wrongKey: return .asOtherKey
        }
    }
}
