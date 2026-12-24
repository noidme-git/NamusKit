import NamusKitCore
import NamusKitTrust

/// A source a test scripts: it records every question it's asked, and answers with what it knows, fails, hangs until
/// it's cancelled, or holds its answer back until the test lets it go.
actor ScriptedSource: TrustSource {
    /// How the source answers its next questions.
    enum Behaviour {
        /// It answers with what it knows of the people asked.
        case answer
        /// It throws this error.
        case fail(TrustError)
        /// It never answers: it waits until it's cancelled, then throws `CancellationError`.
        case hang
    }

    /// The people the source was asked about, question by question.
    private(set) var asked: [Set<PersonID>] = []
    /// What the source knows, by person.
    private var known: [PersonID: TrustSignals]
    private var behaviour: Behaviour
    /// The answer the next question waits for, once the test holds it.
    private var hold: (stream: AsyncStream<Never>, continuation: AsyncStream<Never>.Continuation)?

    /// A source that knows `known`, and behaves as `behaviour` says, answering by default.
    init(knowing known: [PersonID: TrustSignals] = [:], _ behaviour: Behaviour = .answer) {
        self.known = known
        self.behaviour = behaviour
    }

    /// Makes the source behave as `behaviour` says from its next question on.
    func set(_ behaviour: Behaviour) {
        self.behaviour = behaviour
    }

    /// Holds back the answer to the next question until ``release()``.
    func holdNextAnswer() {
        hold = AsyncStream<Never>.makeStream()
    }

    /// Lets the held answer go.
    func release() {
        hold?.continuation.finish()
        hold = nil
    }

    func signals(for people: Set<PersonID>) async throws -> [PersonID: TrustSignals] {
        asked.append(people)
        if let held = hold?.stream {
            // Ends when the test releases it, or when the asking task is cancelled.
            for await _ in held {}
        }
        switch behaviour {
        case .answer:
            return known.filter { people.contains($0.key) }
        case .fail(let error):
            throw error
        case .hang:
            let (never, keptOpen) = AsyncStream<Never>.makeStream()
            // A stream nobody finishes: the loop ends only when the asking task is cancelled.
            for await _ in never {}
            keptOpen.finish()
            throw CancellationError()
        }
    }
}
